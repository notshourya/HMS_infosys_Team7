//
//  PrescriptionUploadView.swift
//  HMS
//
//  Hospital Management System — Prescription Upload + OCR Parsing (Section 4.5)
//
//  Doctor scans or manually enters prescription data. Vision OCR extracts
//  medication names, dosages, frequencies, durations, lab tests, and
//  special instructions. Doctor reviews/corrects, then encrypted data
//  is saved. Only patient + writing doctor can decrypt.
//

import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import VisionKit

// MARK: - Prescription Draft (held in memory until appointment is completed)

struct PrescriptionDraft {
    var appointmentId: UUID?
    var doctorId: UUID
    var patientId: UUID
    var diagnosis: String?
    var doctorNotes: String?
    var validUntil: Date
    var version: Int
    var parentPrescriptionId: UUID?
    var medications: [PrescriptionMedication]
    var labTests: [PrescriptionLabTest]
    var scanPath: String?
    var scanKey: String?
}

// MARK: - Prescription Upload View

struct PrescriptionUploadView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var visionService: VisionService
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    let patient: HMSPatient
    var appointment: HMSAppointment? = nil
    var initialMethod: UploadMethod? = nil

    /// Optional parent prescription when creating an amendment (versioning)
    var parentPrescription: HMSPrescription? = nil

    /// When set, the view does NOT save to DB — it calls this callback with the draft
    /// and dismisses. ConsultationCompletionView is responsible for saving on "Complete Appointment".
    var onDraftReady: ((PrescriptionDraft) -> Void)? = nil

    @State private var currentStep: UploadStep = .capture
    @State private var uploadMethod: UploadMethod? = .scan

    // OCR / scan state
    @State private var showImagePicker = false
    @State private var showCamera = false
    @State private var scannedImage: UIImage?
    @State private var ocrResult: OCRResult?
    @State private var extractedData: ExtractedMedicalData?

    // Digital form state
    @State private var medications: [MedicationEntry] = []
    @State private var labTests: [LabTestEntry] = []
    @State private var validityDays: Int = 30
    @State private var specialNotes: String = ""
    @State private var diagnosisText: String = ""

    // Medication catalog
    @State private var catalogMedications: [CatalogMedication] = []

    // Scan upload state
    @State private var uploadedScanPath: String? = nil
    @State private var uploadedScanKey: String? = nil
    @State private var importedDocumentData: Data? = nil
    @State private var importedDocumentExtension: String? = nil

    // OCR + file import state
    @State private var isOCRProcessing = false
    @State private var showDocumentPicker = false
    @State private var showDocumentScanner = false
    @State private var showFullImagePreview = false
    @State private var showPencilCanvas = false
    @State private var showUploadOptions = false
    @State private var inferTask: Task<Void, Never>? = nil
    @State private var processingTask: Task<Void, Never>? = nil

    // Saving
    @State private var isSaving = false
    @State private var savedSuccessfully = false
    @State private var saveError: String? = nil

    private let accentColor: Color = .teal

    enum UploadStep: Int, CaseIterable {
        case chooseMethod = 1
        case capture = 2
        case review = 3
        case confirm = 4
        case saved = 5
    }

    enum UploadMethod {
        case scan
        case digital
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Progress bar
                progressBar
                    .padding(.horizontal, 20)
                    .padding(.top, 12)

                ScrollView {
                    VStack(spacing: 24) {
                        switch currentStep {
                        case .chooseMethod:
                            chooseMethodView
                        case .capture:
                            scanCaptureView
                        case .review, .confirm:
                            reviewAndEditView
                        case .saved:
                            savedView
                        }
                    }
                    .padding(.top, 20)
                }
            }
            .background {
                RadialGradient(
                    colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                    center: .top,
                    startRadius: 10,
                    endRadius: 1000
                )
                .ignoresSafeArea()
            }
            .navigationTitle(parentPrescription != nil ? "Amend Prescription" : "Upload Prescription")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if currentStep.rawValue > 2 && currentStep != .saved {
                        Button {
                            withAnimation(.spring(response: 0.3)) {
                                goBack()
                            }
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.body.bold())
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if currentStep == .review {
                        Button {
                            savePrescription()
                        } label: {
                            Image(systemName: "checkmark")
                                .font(.body.bold())
                                .foregroundStyle(accentColor)
                        }
                        .disabled(isSaving || (medications.allSatisfy { $0.name.isEmpty } && labTests.allSatisfy { $0.name.isEmpty }))
                    } else if currentStep != .saved {
                        Button("Cancel") { dismiss() }
                    }
                }
            }
            .sheet(isPresented: $showImagePicker) {
                ImagePickerView(image: $scannedImage, sourceType: .photoLibrary)
            }
            .fullScreenCover(isPresented: $showCamera) {
                ImagePickerView(image: $scannedImage, sourceType: .camera)
            }
            .fullScreenCover(isPresented: $showDocumentScanner) {
                DocumentScannerView(scannedImage: $scannedImage)
            }
            .fullScreenCover(isPresented: $showPencilCanvas) {
                PrescriptionPencilView { image in
                    scannedImage = image
                    // processScannedImage is triggered by onChange(of: scannedImage)
                }
            }
            .fileImporter(
                isPresented: $showDocumentPicker,
                allowedContentTypes: [.pdf, .image],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    processPDFImport(url: url)
                }
            }
            .onChange(of: scannedImage) { _, newImage in
                if newImage != nil { processScannedImage() }
            }
            .alert("Save Failed", isPresented: Binding(
                get: { saveError != nil },
                set: { if !$0 { saveError = nil } }
            )) {
                Button("OK") { saveError = nil }
            } message: {
                Text(saveError ?? "")
            }
            .onAppear {
                if let method = initialMethod {
                    uploadMethod = method
                    currentStep = .capture
                }
                if let token = auth.currentAccessToken {
                    Task {
                        let meds = await MedicationCatalogService.shared.catalog(accessToken: token)
                        await MainActor.run { catalogMedications = meds }
                    }
                }
            }
            .onDisappear {
                inferTask?.cancel(); inferTask = nil
                processingTask?.cancel(); processingTask = nil
            }
        }
    }

    // MARK: - Progress Bar

    private var progressBar: some View {
        let totalSteps = 3
        let visibleStep = min(currentStep.rawValue - 1, totalSteps)
        let progress = Double(visibleStep) / Double(totalSteps)
        return VStack(spacing: 6) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.quaternary)
                        .frame(height: 4)
                    Capsule()
                        .fill(accentColor.gradient)
                        .frame(width: geo.size.width * progress, height: 4)
                        .animation(.spring(response: 0.4), value: progress)
                }
            }
            .frame(height: 4)

            Text("Step \(visibleStep) of \(totalSteps)")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Step 1: Choose Method

    private var chooseMethodView: some View {
        VStack(spacing: 24) {
            // Patient banner
            HStack(spacing: 14) {
                ProfileAvatarView(initials: patient.initials, size: 48, color: .blue)
                VStack(alignment: .leading, spacing: 2) {
                    Text(patient.fullName)
                        .font(.headline)
                    Text("\(patient.age)y • \(patient.gender)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(16)
            .glassCard()
            .padding(.horizontal, 20)
            .animateOnAppear(delay: 0)

            if let parent = parentPrescription {
                HStack(spacing: 10) {
                    Image(systemName: "doc.badge.arrow.up")
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Amending Prescription v\(parent.version)")
                            .font(.subheadline.bold())
                        Text("Changes will be tracked as v\(parent.version + 1)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(14)
                .glassCard()
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0.05)
            }

            // MARK: Three method options
            VStack(spacing: 12) {
                // Scan
                Button {
                    withAnimation(.spring(response: 0.3)) {
                        uploadMethod = .scan
                        currentStep = .capture
                        showDocumentScanner = true
                    }
                } label: {
                    HStack(spacing: 16) {
                        ZStack {
                            Circle()
                                .fill(Color.teal.opacity(0.15))
                                .frame(width: 48, height: 48)
                            Image(systemName: "doc.viewfinder")
                                .font(.title3)
                                .foregroundStyle(Color.teal.gradient)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Scan Prescription")
                                .font(.headline)
                                .foregroundStyle(.primary)
                            Text("Use camera to scan a physical prescription")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.bold())
                            .foregroundStyle(.tertiary)
                    }
                    .padding(16)
                    .glassCard()
                }
                .buttonStyle(.plain)

                // Write Digitally
                Button {
                    withAnimation(.spring(response: 0.3)) {
                        uploadMethod = .digital
                        currentStep = .review
                    }
                } label: {
                    HStack(spacing: 16) {
                        ZStack {
                            Circle()
                                .fill(Color.blue.opacity(0.15))
                                .frame(width: 48, height: 48)
                            Image(systemName: "rectangle.and.pencil.and.ellipsis")
                                .font(.title3)
                                .foregroundStyle(Color.blue.gradient)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Write Digitally")
                                .font(.headline)
                                .foregroundStyle(.primary)
                            Text("Fill in medications and tests manually")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.bold())
                            .foregroundStyle(.tertiary)
                    }
                    .padding(16)
                    .glassCard()
                }
                .buttonStyle(.plain)

                // Upload from Library
                Button {
                    withAnimation(.spring(response: 0.3)) {
                        uploadMethod = .scan
                        currentStep = .capture
                        showImagePicker = true
                    }
                } label: {
                    HStack(spacing: 16) {
                        ZStack {
                            Circle()
                                .fill(Color.purple.opacity(0.15))
                                .frame(width: 48, height: 48)
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.title3)
                                .foregroundStyle(Color.purple.gradient)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Upload from Library")
                                .font(.headline)
                                .foregroundStyle(.primary)
                            Text("Choose an existing photo or PDF")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.bold())
                            .foregroundStyle(.tertiary)
                    }
                    .padding(16)
                    .glassCard()
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .animateOnAppear(delay: 0.1)

            // Privacy note
            HStack(spacing: 8) {
                Image(systemName: "lock.shield.fill")
                    .foregroundStyle(.green)
                Text("Prescription data is encrypted on-device. Only you and the patient can read it.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 30)
            .animateOnAppear(delay: 0.2)

            Spacer(minLength: 40)
        }
    }

    // MARK: - Step 2a: Scan + Capture

    private var scanCaptureView: some View {
        VStack(spacing: 24) {
            if isOCRProcessing {
                // Show scanned image + spinner immediately
                VStack(spacing: 20) {
                    if let image = scannedImage {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 220)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
                            .padding(.horizontal, 30)
                    }
                    VStack(spacing: 10) {
                        ProgressView()
                            .scaleEffect(1.4)
                        Text("Analysing prescription with AI…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text("Gemini Vision AI extraction — may take a few seconds")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(.top, 40)
            } else {
                VStack(spacing: 12) {
                    captureMethodCard(
                        icon: "doc.viewfinder.fill",
                        color: .teal,
                        title: "Scan Prescription",
                        subtitle: "Point camera at a physical prescription"
                    ) {
                        if VNDocumentCameraViewController.isSupported {
                            showDocumentScanner = true
                        } else {
                            showCamera = true
                        }
                    }

                    captureMethodCard(
                        icon: "pencil.and.scribble",
                        color: .indigo,
                        title: "Write Prescription",
                        subtitle: "Handwrite with Apple Pencil or finger"
                    ) {
                        showPencilCanvas = true
                    }

                    captureMethodCard(
                        icon: "photo.badge.plus.fill",
                        color: .orange,
                        title: "Upload Image or PDF",
                        subtitle: "Choose from Photos or import a file"
                    ) {
                        showUploadOptions = true
                    }

                    HStack(spacing: 6) {
                        Image(systemName: "pencil.and.list.clipboard")
                            .font(.caption2)
                            .foregroundStyle(accentColor)
                        Text("Gemini Vision AI extracts medications, dosages & lab tests automatically")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 4)
                    .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .confirmationDialog("Upload from", isPresented: $showUploadOptions, titleVisibility: .visible) {
                    Button("Photo Library") { showImagePicker = true }
                    Button("Import PDF or File") { showDocumentPicker = true }
                }
            }

            Spacer(minLength: 40)
        }
    }

    // MARK: - Step 3: Review & Edit

    private var reviewAndEditView: some View {
        ZStack {
          reviewFormContent
          if isSaving {
            Color(.systemBackground).opacity(0.6).ignoresSafeArea()
            VStack(spacing: 12) {
                ProgressView().scaleEffect(1.4)
                Text(onDraftReady != nil ? "Preparing…" : "Saving prescription…")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            .padding(28)
            .glassCard()
          }
        }
    }

    private var reviewFormContent: some View {
        VStack(spacing: 20) {

            // Scanned image preview (scan mode only)
            if let image = scannedImage, uploadMethod == .scan {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        SectionHeader(title: "Original Document", icon: "doc.viewfinder.fill")
                        Spacer()
                        if let ocr = ocrResult {
                            confidenceBanner(ocr)
                        }
                    }
                    .padding(.horizontal, 20)

                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 180)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
                        .padding(.horizontal, 20)
                        .onTapGesture { showFullImagePreview = true }

                    Text("Tap image to preview. Edit fields below as needed.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 24)
                }
                .animateOnAppear(delay: 0)
            }

            // Editable form (same fields as digital form)
            editableFormContent

            Spacer(minLength: 40)
        }
        .fullScreenCover(isPresented: $showFullImagePreview) {
            if let image = scannedImage {
                NavigationStack {
                    ZStack {
                        Color.black.ignoresSafeArea()
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                    }
                    .navigationTitle("Original Document")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbarBackground(.regularMaterial, for: .navigationBar)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Done") { showFullImagePreview = false }
                                .fontWeight(.semibold)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Shared editable form content (used by both digital and review+edit steps)

    private var editableFormContent: some View {
        VStack(spacing: 20) {
            // Diagnosis
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SectionHeader(title: "Diagnosis / Chief Complaint", icon: "stethoscope")
                    Spacer()
                    if diagnosisText.isEmpty && uploadMethod == .scan {
                        Label("Not detected", systemImage: "exclamationmark.circle")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                }
                .padding(.horizontal, 20)
                TextField("e.g. Acute pharyngitis, Fever, Type 2 diabetes", text: $diagnosisText, axis: .vertical)
                    .glassField()
                    .lineLimit(1...4)
                    .padding(.horizontal, 20)
                if diagnosisText.isEmpty {
                    Text("Tip: Look for \"Diagnosis:\", \"Dx:\", \"C/O:\" on the prescription")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 24)
                }
            }
            .animateOnAppear(delay: 0)

            // Medications
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionHeader(title: "Medications (\(medications.filter { !$0.name.isEmpty }.count))", icon: "pills.fill")
                    Spacer()
                    Button {
                        withAnimation(.spring(response: 0.3)) {
                            medications.append(MedicationEntry())
                        }
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(accentColor.gradient)
                    }
                }
                .padding(.horizontal, 20)

                ForEach($medications) { $med in
                    MedicationFormCard(
                        entry: $med,
                        catalog: catalogMedications,
                        canRemove: medications.count > 1,
                        onRemove: {
                            withAnimation(.spring(response: 0.3)) {
                                medications.removeAll { $0.id == med.id }
                            }
                        }
                    )
                    .padding(.horizontal, 20)
                }
            }
            .animateOnAppear(delay: 0.05)

            // Lab Tests
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionHeader(title: "Lab Tests (\(labTests.filter { !$0.name.isEmpty }.count))", icon: "testtube.2")
                    Spacer()
                    Button {
                        withAnimation(.spring(response: 0.3)) {
                            labTests.append(LabTestEntry())
                        }
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(.blue.gradient)
                    }
                }
                .padding(.horizontal, 20)

                ForEach($labTests) { $test in
                    LabTestFormCard(
                        entry: $test,
                        canRemove: true,
                        onRemove: {
                            withAnimation(.spring(response: 0.3)) {
                                labTests.removeAll { $0.id == test.id }
                            }
                        }
                    )
                    .padding(.horizontal, 20)
                }
            }
            .animateOnAppear(delay: 0.1)

            // Validity & Notes
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Validity & Notes", icon: "calendar.badge.clock")
                    .padding(.horizontal, 20)

                HStack {
                    Text("Valid for")
                        .font(.subheadline)
                    Spacer()
                    Picker("", selection: $validityDays) {
                        Text("7 days").tag(7)
                        Text("14 days").tag(14)
                        Text("30 days").tag(30)
                        Text("60 days").tag(60)
                        Text("90 days").tag(90)
                    }
                    .pickerStyle(.menu)
                }
                .padding(14)
                .glassCard()
                .padding(.horizontal, 20)

                TextField("Special notes or instructions", text: $specialNotes, axis: .vertical)
                    .glassField()
                    .lineLimit(3...6)
                    .padding(.horizontal, 20)
            }
            .animateOnAppear(delay: 0.15)

        }
    }

    // MARK: - Step 4 (Success)

    private var savedView: some View {
        VStack(spacing: 16) {
            Spacer(minLength: 60)

            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 72))
                .foregroundStyle(.green.gradient)
                .symbolEffect(.bounce)

            Text("Prescription Saved!")
                .font(.title2.bold())

            Text("Sent to \(patient.fullName) — encrypted end-to-end.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)

            Spacer(minLength: 60)
        }
        .frame(maxWidth: .infinity)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                dismiss()
            }
        }
    }

    // MARK: - Confidence Banner

    @ViewBuilder
    private func confidenceBanner(_ ocr: OCRResult) -> some View {
        let (icon, color, text): (String, Color, String) = {
            if ocr.isHighConfidence {
                return ("checkmark.circle.fill", .green, "High confidence (\(Int(ocr.overallConfidence * 100))%)")
            } else if ocr.isMediumConfidence {
                return ("exclamationmark.triangle.fill", .orange, "Medium confidence (\(Int(ocr.overallConfidence * 100))%) — verify fields")
            } else {
                return ("xmark.circle.fill", .red, "Low confidence (\(Int(ocr.overallConfidence * 100))%) — verify all fields carefully")
            }
        }()

        HStack(spacing: 10) {
            Image(systemName: icon).foregroundStyle(color)
            Text(text).font(.caption).foregroundStyle(.secondary)
        }
        .padding(14)
        .glassCard()
    }

    // MARK: - Effective Data (OCR or manual)

    private var effectiveMedications: [MedicationEntry] {
        medications.filter { !$0.name.isEmpty }
    }

    private var effectiveLabTests: [LabTestEntry] {
        labTests.filter { !$0.name.isEmpty }
    }

    // MARK: - Navigation

    private func goBack() {
        switch currentStep {
        case .chooseMethod: break
        case .capture: currentStep = .chooseMethod
        case .review:
            // Cancel any running tasks before going back
            inferTask?.cancel(); inferTask = nil
            processingTask?.cancel(); processingTask = nil
            isOCRProcessing = false
            // Clear scannedImage so onChange fires if user picks the same image again
            scannedImage = nil
            ocrResult = nil
            extractedData = nil
            currentStep = .capture
        case .confirm: currentStep = .review
        case .saved: break
        }
    }

    // MARK: - Process Scanned Image

    private func processScannedImage() {
        guard let image = scannedImage else { return }
        // Cancel any previous in-flight processing before starting a new one
        processingTask?.cancel()
        inferTask?.cancel(); inferTask = nil

        isOCRProcessing = true
        uploadMethod = .scan
        if currentStep != .capture { currentStep = .capture }

        processingTask = Task {
            // Run Gemini extraction and scan upload concurrently.
            // Gemini reads the image directly — no intermediate OCR step.
            async let geminiTask: AIExtractedData? = GeminiExtractionService.shared.extract(from: image)
            let capturedToken = auth.currentAccessToken
            let capturedUserId = auth.currentUserId
            let capturedDocumentData = importedDocumentData
            let capturedDocumentExtension = importedDocumentExtension
            async let uploadTask: (String, String)? = {
                guard let token = capturedToken,
                      let userId = capturedUserId else { return nil }
                let tempId = UUID()
                if let documentData = capturedDocumentData,
                   let documentExtension = capturedDocumentExtension {
                    return try? await PrescriptionScanService.shared.uploadDocument(
                        data: documentData,
                        fileExtension: documentExtension,
                        uploaderId: userId,
                        prescriptionId: tempId,
                        accessToken: token
                    )
                }
                return try? await PrescriptionScanService.shared.uploadScan(
                    image: image,
                    uploaderId: userId,
                    prescriptionId: tempId,
                    accessToken: token
                )
            }()

            let (geminiData, uploadResult) = (try? await geminiTask, await uploadTask)

            // Fallback: Vision OCR + rule-based if Gemini is unavailable/failed
            var fallbackExtraction: ExtractedMedicalData? = nil
            if geminiData == nil {
                print("[PrescriptionUpload] Gemini unavailable — falling back to Vision OCR")
                if let ocrResult = await visionService.performOCR(on: image) {
                    fallbackExtraction = visionService.extractMedicalData(from: ocrResult)
                    await MainActor.run { self.ocrResult = ocrResult }
                }
            }

            guard !Task.isCancelled else { return }

            await MainActor.run {
                isOCRProcessing = false

                if let ai = geminiData {
                    // ── Gemini succeeded: structured data from image ───────────
                    if !ai.medications.isEmpty {
                        medications = ai.medications.map { med in
                            MedicationEntry(
                                name: med.name,
                                dosage: med.dosage ?? "",
                                frequency: med.frequency ?? "",
                                duration: med.duration ?? "",
                                instructions: med.instructions ?? ""
                            )
                        }
                    } else if medications.isEmpty {
                        medications.append(MedicationEntry())
                    }
                    if !ai.labTests.isEmpty {
                        labTests = ai.labTests.map {
                            LabTestEntry(name: $0.name, instructions: $0.instructions ?? "")
                        }
                    }
                    if let diag = ai.diagnosis, !diag.isEmpty {
                        diagnosisText = diag
                    }

                    // Background pass: infer any still-missing dosage/frequency/duration
                    let hasMissingFields = ai.medications.contains {
                        $0.dosage == nil || $0.frequency == nil || $0.duration == nil
                    }
                    if hasMissingFields {
                        inferTask?.cancel()
                        inferTask = Task {
                            let filled = await GeminiExtractionService.shared.inferMissingFields(for: ai.medications)
                            guard !Task.isCancelled else { return }
                            await MainActor.run {
                                for (idx, f) in filled.enumerated() {
                                    guard idx < self.medications.count else { break }
                                    if self.medications[idx].dosage.isEmpty    { self.medications[idx].dosage    = f.dosage    ?? "" }
                                    if self.medications[idx].frequency.isEmpty { self.medications[idx].frequency = f.frequency ?? "" }
                                    if self.medications[idx].duration.isEmpty  { self.medications[idx].duration  = f.duration  ?? "" }
                                    if self.medications[idx].instructions.isEmpty { self.medications[idx].instructions = f.instructions ?? "" }
                                }
                            }
                        }
                    }

                } else if let extracted = fallbackExtraction {
                    // ── Fallback: rule-based Vision extraction ─────────────────
                    self.extractedData = extracted

                    if !extracted.medications.isEmpty {
                        medications = extracted.medications.map { med in
                            MedicationEntry(
                                name: med.name,
                                dosage: med.dosage ?? "",
                                frequency: med.frequency ?? "",
                                duration: med.duration ?? "",
                                instructions: med.instructions ?? "",
                                needsReview: med.needsReview
                            )
                        }
                    } else if medications.isEmpty {
                        medications.append(MedicationEntry())
                    }
                    if !extracted.labValues.isEmpty {
                        labTests = extracted.labValues.map { LabTestEntry(name: $0.testName) }
                    }
                    if let diag = extracted.diagnosis, !diag.isEmpty {
                        diagnosisText = diag
                    }

                } else if medications.isEmpty {
                    medications.append(MedicationEntry())
                }

                if let (path, key) = uploadResult {
                    uploadedScanPath = path
                    uploadedScanKey = key
                }
                withAnimation(.spring(response: 0.3)) {
                    currentStep = .review
                }
            }
        }
    }

    // MARK: - Process Imported PDF / File

    private func processPDFImport(url: URL) {
        guard url.startAccessingSecurityScopedResource() else {
            saveError = "Could not access the selected file."
            return
        }
        defer { url.stopAccessingSecurityScopedResource() }

        guard let data = try? Data(contentsOf: url), !data.isEmpty else {
            saveError = "Could not read the selected file. Please try again."
            return
        }

        importedDocumentData = data
        importedDocumentExtension = url.pathExtension.isEmpty ? "pdf" : url.pathExtension.lowercased()

        // Render first page of PDF to UIImage and run OCR
        isOCRProcessing = true
        uploadMethod = .scan
        currentStep = .capture

        Task {
            let image: UIImage? = await Task.detached(priority: .userInitiated) {
                guard let provider = CGDataProvider(data: data as CFData),
                      let pdf = CGPDFDocument(provider),
                      let page = pdf.page(at: 1) else { return nil }
                let rect = page.getBoxRect(.mediaBox)
                let renderer = UIGraphicsImageRenderer(size: rect.size)
                return renderer.image { ctx in
                    UIColor.white.setFill()
                    ctx.fill(rect)
                    ctx.cgContext.translateBy(x: 0, y: rect.size.height)
                    ctx.cgContext.scaleBy(x: 1, y: -1)
                    ctx.cgContext.drawPDFPage(page)
                }
            }.value

            await MainActor.run {
                if let img = image {
                    scannedImage = img
                    // processScannedImage will be triggered by onChange(of: scannedImage)
                } else {
                    isOCRProcessing = false
                    saveError = "Could not read the PDF. Please try a different file or use the camera to scan."
                }
            }
        }
    }

    // MARK: - Save Prescription

    private func savePrescription() {
        // Stop any background inference — we snapshot medications right now
        inferTask?.cancel()
        inferTask = nil

        isSaving = true
        saveError = nil

        guard let doctorId = appointment?.doctorId ?? auth.currentUserId else {
            isSaving = false
            saveError = "Session expired — please log out and back in."
            return
        }
        let version    = (parentPrescription?.version ?? 0) + 1
        let validUntil = Calendar.current.date(byAdding: .day, value: validityDays, to: Date()) ?? Date()

        let meds = effectiveMedications.map { med -> PrescriptionMedication in
            let freqPerDay = parseFrequencyPerDay(med.frequency)
            let durDays    = parseDurationDays(med.duration)
            return PrescriptionMedication(
                prescriptionId: UUID(),
                medicationName: med.name,
                dosage:         med.dosage,
                frequency:      med.frequency,
                frequencyPerDay: freqPerDay,
                durationDays:    durDays,
                totalQuantity:  freqPerDay.flatMap { f in durDays.map { f * $0 } },
                instructions:   med.instructions.isEmpty ? nil : med.instructions
            )
        }

        let labs = effectiveLabTests.map { test in
            PrescriptionLabTest(
                prescriptionId: UUID(),
                testName: test.name,
                instructions: test.instructions.isEmpty ? nil : test.instructions
            )
        }

        let trimmedDiagnosis = diagnosisText.trimmingCharacters(in: .whitespaces)
        let diagnosisFinal: String? = trimmedDiagnosis.isEmpty ? nil : trimmedDiagnosis

        // Draft mode: hand data back to ConsultationCompletionView and dismiss immediately
        if let onDraftReady {
            let draft = PrescriptionDraft(
                appointmentId:        appointment?.id,
                doctorId:             doctorId,
                patientId:            patient.id,
                diagnosis:            diagnosisFinal,
                doctorNotes:          specialNotes.isEmpty ? nil : specialNotes,
                validUntil:           validUntil,
                version:              version,
                parentPrescriptionId: parentPrescription?.id,
                medications:          meds,
                labTests:             labs,
                scanPath:             uploadedScanPath,
                scanKey:              uploadedScanKey
            )
            isSaving = false
            onDraftReady(draft)
            dismiss()
            return
        }

        // Standalone mode: save to DB immediately
        guard let accessToken = auth.currentAccessToken else {
            isSaving = false
            saveError = "Session expired — please log out and back in."
            return
        }

        Task {
            do {
                let saved = try await PrescriptionService.shared.savePrescription(
                    appointmentId:         appointment?.id,
                    doctorId:              doctorId,
                    patientId:             patient.id,
                    diagnosis:             diagnosisFinal,
                    doctorNotes:           specialNotes.isEmpty ? nil : specialNotes,
                    validUntil:            validUntil,
                    version:               version,
                    parentPrescriptionId:  parentPrescription?.id,
                    medications:           meds,
                    labTests:              labs,
                    scanPath:              uploadedScanPath,
                    scanKey:               uploadedScanKey,
                    accessToken:           accessToken
                )

                await MainActor.run {
                    if let parentId = parentPrescription?.id,
                       let idx = dataStore.prescriptions.firstIndex(where: { $0.id == parentId }) {
                        dataStore.prescriptions[idx].status = .superseded
                    }
                    dataStore.prescriptions.insert(saved, at: 0)
                    isSaving = false
                    withAnimation(.spring(response: 0.4)) {
                        savedSuccessfully = true
                        currentStep = .saved
                    }
                }
            } catch {
                print("[PrescriptionUpload] Save failed: \(error)")
                await MainActor.run {
                    isSaving = false
                    saveError = error.localizedDescription
                }
            }
        }
    }

    // MARK: - Parsing Helpers

    // MARK: - Capture Method Card

    @ViewBuilder
    private func captureMethodCard(icon: String, color: Color, title: String, subtitle: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14)
                        .fill(color.opacity(0.13))
                        .frame(width: 52, height: 52)
                    Image(systemName: icon)
                        .font(.title2)
                        .foregroundStyle(color.gradient)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(.tertiary)
            }
            .glassCard()
        }
        .buttonStyle(.plain)
    }

    private func parseFrequencyPerDay(_ freq: String) -> Int? {
        let lower = freq.lowercased()
        if lower.contains("once") || lower.contains("1x") || lower.contains("od") { return 1 }
        // Gemini outputs "morning · afternoon · night" for TDS — check 3-time patterns first
        if lower.contains("afternoon") || lower.contains("three") || lower.contains("3x") ||
           lower.contains("tds") || lower.contains("tid") { return 3 }
        if lower.contains("4 times") || lower.contains("four") || lower.contains("4x") ||
           lower.contains("qid") || lower.contains("qds") { return 4 }
        // Gemini outputs "morning · night" for BD — any two-part pattern
        if lower.contains("morning") || lower.contains("twice") || lower.contains("2x") ||
           lower.contains("bid") || lower.contains("bd") { return 2 }
        return nil
    }

    private func parseDurationDays(_ dur: String) -> Int? {
        let lower = dur.lowercased()
        // Try to find a number adjacent to a time unit (e.g. "5 days", "2 weeks")
        // This avoids extracting the wrong number from strings like "Every 12 hours for 5 days"
        let units: [(pattern: String, multiplier: Int)] = [
            ("(\\d+)\\s*month", 30),
            ("(\\d+)\\s*week",   7),
            ("(\\d+)\\s*day",    1)
        ]
        for (pattern, multiplier) in units {
            if let regex = try? NSRegularExpression(pattern: pattern),
               let m = regex.firstMatch(in: lower, range: NSRange(lower.startIndex..., in: lower)),
               let range = Range(m.range(at: 1), in: lower),
               let num = Int(lower[range]) {
                return num * multiplier
            }
        }
        return nil
    }
}

// MARK: - Supporting Types

struct MedicationEntry: Identifiable {
    let id = UUID()
    var name: String = ""
    var dosage: String = ""
    var frequency: String = ""
    var duration: String = ""
    var instructions: String = ""
    var needsReview: Bool = false
}

struct LabTestEntry: Identifiable {
    let id = UUID()
    var name: String = ""
    var instructions: String = ""
}

// MARK: - Medication Form Card with Autocomplete

struct MedicationFormCard: View {
    @Binding var entry: MedicationEntry
    let catalog: [CatalogMedication]
    let canRemove: Bool
    let onRemove: () -> Void

    @State private var suggestions: [CatalogMedication] = []
    @State private var showSuggestions = false
    @State private var selectedCatalogItem: CatalogMedication?

    private let accentColor: Color = .teal

    // Quick-select frequency options — values must match Gemini's output exactly
    // so chips highlight correctly when AI populates the form.
    private let freqChips: [(label: String, value: String)] = [
        ("OD",  "Once daily"),
        ("BD",  "Morning · Night"),
        ("TDS", "Morning · Afternoon · Night"),
        ("QID", "4 times daily"),
        ("SOS", "As needed"),
        ("HS",  "At bedtime")
    ]

    // Quick-select duration chips — values must match Gemini's output exactly
    private let durChips: [(label: String, value: String)] = [
        ("3d",  "3 days"),
        ("5d",  "5 days"),
        ("7d",  "7 days"),
        ("10d", "10 days"),
        ("14d", "14 days"),
        ("1mo", "1 month")
    ]

    var body: some View {
        VStack(spacing: 0) {
            // ── Header ─────────────────────────────────────────────────────
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "pill.fill")
                        .font(.subheadline)
                        .foregroundStyle(accentColor)
                    Text("Medication")
                        .font(.subheadline.bold())
                    if entry.needsReview {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
                Spacer()
                if canRemove {
                    Button(action: onRemove) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.red.opacity(0.6))
                    }
                }
            }
            .padding(.bottom, 14)

            if entry.needsReview {
                Label("Low confidence — verify all fields", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 10)
            }

            Divider().padding(.bottom, 16)

            VStack(spacing: 18) {
                // ── Name ───────────────────────────────────────────────────
                fieldLabel("Name", icon: "character.cursor.ibeam")
                VStack(alignment: .leading, spacing: 0) {
                    TextField("Medication name", text: $entry.name)
                        .glassField()
                        .onChange(of: entry.name) { _, newValue in
                            updateSuggestions(newValue)
                        }
                    if showSuggestions && !suggestions.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(suggestions) { item in
                                Button { applyCatalogItem(item) } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: "pill.fill")
                                            .font(.caption)
                                            .foregroundStyle(accentColor)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.name).font(.subheadline).foregroundStyle(.primary)
                                            if let g = item.genericName {
                                                Text(g).font(.caption2).foregroundStyle(.secondary)
                                            }
                                        }
                                        Spacer()
                                        if let cat = item.category {
                                            Text(cat).font(.caption2).foregroundStyle(.tertiary)
                                        }
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)
                                }
                                if item.id != suggestions.last?.id {
                                    Divider().padding(.leading, 40)
                                }
                            }
                        }
                        .background(.background)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(accentColor.opacity(0.25), lineWidth: 1))
                        .shadow(color: .black.opacity(0.07), radius: 8, y: 4)
                    }
                }

                // ── Dosage ─────────────────────────────────────────────────
                VStack(alignment: .leading, spacing: 8) {
                    fieldLabel("Dosage", icon: "scalemass")
                    if let item = selectedCatalogItem, let dosages = item.commonDosages, !dosages.isEmpty {
                        Picker("Dosage", selection: $entry.dosage) {
                            Text("Select").tag("")
                            ForEach(dosages, id: \.self) { Text($0).tag($0) }
                        }
                        .pickerStyle(.menu)
                        .tint(accentColor)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .glassField()
                    } else {
                        TextField("e.g. 500mg, 1 tablet", text: $entry.dosage)
                            .glassField()
                    }
                }

                // ── Frequency ──────────────────────────────────────────────
                VStack(alignment: .leading, spacing: 10) {
                    fieldLabel("Frequency", icon: "clock")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(freqChips, id: \.value) { chip in
                                let isSelected = entry.frequency == chip.value
                                Button {
                                    entry.frequency = isSelected ? "" : chip.value
                                } label: {
                                    Text(chip.label)
                                        .font(.subheadline.weight(.semibold))
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 9)
                                        .background(isSelected ? accentColor.opacity(0.18) : Color(.secondarySystemBackground))
                                        .foregroundStyle(isSelected ? accentColor : Color.primary.opacity(0.6))
                                        .clipShape(Capsule())
                                        .overlay(Capsule().stroke(isSelected ? accentColor : Color.primary.opacity(0.1), lineWidth: 1.5))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    // Custom input — only shown when no chip is selected
                    let isCustomFreq = !entry.frequency.isEmpty && !freqChips.map(\.value).contains(entry.frequency)
                    if entry.frequency.isEmpty || isCustomFreq {
                        TextField(isCustomFreq ? "" : "Custom frequency…", text: $entry.frequency)
                            .glassField()
                    }
                }

                // ── Duration ───────────────────────────────────────────────
                VStack(alignment: .leading, spacing: 10) {
                    fieldLabel("Duration", icon: "calendar")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(durChips, id: \.value) { chip in
                                let isSelected = entry.duration == chip.value
                                Button {
                                    entry.duration = isSelected ? "" : chip.value
                                } label: {
                                    Text(chip.label)
                                        .font(.subheadline.weight(.semibold))
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 9)
                                        .background(isSelected ? Color.purple.opacity(0.16) : Color(.secondarySystemBackground))
                                        .foregroundStyle(isSelected ? Color.purple : Color.primary.opacity(0.6))
                                        .clipShape(Capsule())
                                        .overlay(Capsule().stroke(isSelected ? Color.purple : Color.primary.opacity(0.1), lineWidth: 1.5))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    let isCustomDur = !entry.duration.isEmpty && !durChips.map(\.value).contains(entry.duration)
                    if entry.duration.isEmpty || isCustomDur {
                        TextField(isCustomDur ? "" : "Custom duration…", text: $entry.duration)
                            .glassField()
                    }
                }

                // ── Instructions ───────────────────────────────────────────
                VStack(alignment: .leading, spacing: 8) {
                    fieldLabel("Instructions", icon: "text.bubble")
                    TextField("e.g. After meals, With water, Empty stomach", text: $entry.instructions)
                        .glassField()
                }
            }
        }
        .padding(18)
        .glassCard()
        .overlay(
            RoundedRectangle(cornerRadius: 30)
                .stroke(entry.needsReview ? Color.orange.opacity(0.5) : Color.clear, lineWidth: 1.5)
        )
    }

    @ViewBuilder
    private func fieldLabel(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.footnote.bold())
            .foregroundStyle(.secondary)
    }

    private func updateSuggestions(_ query: String) {
        if query.isEmpty {
            suggestions = []
            showSuggestions = false
            selectedCatalogItem = nil
            return
        }
        let lower = query.lowercased()
        suggestions = catalog
            .filter {
                $0.name.lowercased().contains(lower) ||
                ($0.genericName?.lowercased().contains(lower) ?? false)
            }
            .prefix(7)
            .map { $0 }
        showSuggestions = !suggestions.isEmpty
    }

    private func applyCatalogItem(_ item: CatalogMedication) {
        entry.name = item.name
        selectedCatalogItem = item
        showSuggestions = false
        suggestions = []
        if let dosages = item.commonDosages, dosages.count == 1 {
            entry.dosage = dosages[0]
        }
        if let freqs = item.frequencyOptions, freqs.count == 1 {
            entry.frequency = freqs[0]
        }
    }
}

// MARK: - Lab Test Form Card with Catalog Autocomplete

struct LabTestFormCard: View {
    @Binding var entry: LabTestEntry
    let canRemove: Bool
    let onRemove: () -> Void

    @State private var suggestions: [PrescriptionLabTestItem] = []
    @State private var showSuggestions = false

    private let accentColor: Color = .blue

    var body: some View {
        VStack(spacing: 10) {
            // Header row
            HStack {
                Text("Lab Test")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Spacer()
                if canRemove {
                    Button(action: onRemove) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.red.opacity(0.7))
                    }
                }
            }

            // Name field + dropdown
            VStack(alignment: .leading, spacing: 0) {
                TextField("Test name (e.g. CBC, Lipid Panel, HbA1c)", text: $entry.name)
                    .glassField()
                    .onChange(of: entry.name) { _, newValue in
                        let results = PrescriptionLabTestCatalog.search(newValue)
                        suggestions = results
                        showSuggestions = !results.isEmpty && !newValue.isEmpty
                    }

                if showSuggestions {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(suggestions) { item in
                            Button {
                                entry.name = item.name
                                showSuggestions = false
                                suggestions = []
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "testtube.2")
                                        .font(.caption)
                                        .foregroundStyle(accentColor)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(item.name)
                                            .font(.subheadline)
                                            .foregroundStyle(.primary)
                                        HStack(spacing: 4) {
                                            Text(item.category)
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                            if let hint = item.hint {
                                                Text("· \(hint)")
                                                    .font(.caption2)
                                                    .foregroundStyle(.orange)
                                            }
                                        }
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                            }
                            if item.id != suggestions.last?.id {
                                Divider().padding(.leading, 36)
                            }
                        }
                    }
                    .background(.background)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(accentColor.opacity(0.3), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.08), radius: 6, y: 3)
                }
            }

            // Instructions
            TextField("Special instructions (optional)", text: $entry.instructions)
                .glassField()
                .font(.caption)
        }
        .padding(14)
        .glassCard()
    }
}

// MARK: - VisionKit Document Scanner Bridge

/// Wraps VNDocumentCameraViewController for automatic perspective correction,
/// edge detection, and image enhancement — significantly better than a plain
/// camera photo for prescription scans.
struct DocumentScannerView: UIViewControllerRepresentable {
    @Binding var scannedImage: UIImage?
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let vc = VNDocumentCameraViewController()
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}

    class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let parent: DocumentScannerView
        init(_ parent: DocumentScannerView) { self.parent = parent }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController,
                                          didFinishWith scan: VNDocumentCameraScan) {
            guard scan.pageCount > 0 else { parent.dismiss(); return }
            // Always use the first page — prescriptions are single-page documents
            parent.scannedImage = scan.imageOfPage(at: 0)
            parent.dismiss()
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            parent.dismiss()
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController,
                                          didFailWithError error: Error) {
            print("[DocumentScanner] Failed: \(error)")
            parent.dismiss()
        }
    }
}
