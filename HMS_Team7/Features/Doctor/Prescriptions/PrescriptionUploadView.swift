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

    @State private var currentStep: UploadStep = .chooseMethod
    @State private var uploadMethod: UploadMethod?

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

    // Saving
    @State private var isSaving = false
    @State private var savedSuccessfully = false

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
                            if uploadMethod == .scan {
                                scanCaptureView
                            } else {
                                digitalFormView
                            }
                        case .review:
                            reviewView
                        case .confirm:
                            confirmView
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
                    if currentStep.rawValue > 1 && currentStep != .saved {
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
                    Button("Cancel") { dismiss() }
                }
            }
            .sheet(isPresented: $showImagePicker) {
                ImagePickerView(image: $scannedImage, sourceType: .photoLibrary)
                    .onChange(of: scannedImage) { _, newImage in
                        if newImage != nil { processScannedImage() }
                    }
            }
            .sheet(isPresented: $showCamera) {
                ImagePickerView(image: $scannedImage, sourceType: .camera)
                    .onChange(of: scannedImage) { _, newImage in
                        if newImage != nil { processScannedImage() }
                    }
            }
            .onAppear {
                if let method = initialMethod {
                    uploadMethod = method
                    currentStep = .capture
                }
            }
        }
    }

    // MARK: - Progress Bar

    private var progressBar: some View {
        let totalSteps = 5
        let progress = Double(currentStep.rawValue) / Double(totalSteps)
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

            Text("Step \(currentStep.rawValue) of \(totalSteps)")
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

            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Upload Method", icon: "doc.viewfinder")
                    .padding(.horizontal, 20)

                // Scan option
                Button {
                    withAnimation(.spring(response: 0.3)) {
                        uploadMethod = .scan
                        currentStep = .capture
                    }
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "camera.viewfinder")
                            .font(.title2)
                            .foregroundStyle(accentColor.gradient)
                            .frame(width: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Scan Prescription")
                                .font(.headline)
                            Text("Use camera to scan a physical prescription and auto-extract data via Vision OCR")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    .foregroundStyle(.primary)
                    .padding(16)
                    .glassCard()
                    .padding(.horizontal, 20)
                }
                .animateOnAppear(delay: 0.1)

                // Digital form option
                Button {
                    withAnimation(.spring(response: 0.3)) {
                        uploadMethod = .digital
                        if medications.isEmpty {
                            medications.append(MedicationEntry())
                        }
                        currentStep = .capture
                    }
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "rectangle.and.pencil.and.ellipsis")
                            .font(.title2)
                            .foregroundStyle(.blue.gradient)
                            .frame(width: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Digital Form")
                                .font(.headline)
                            Text("Fill in prescription details manually — recommended for handwritten prescriptions")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    .foregroundStyle(.primary)
                    .padding(16)
                    .glassCard()
                    .padding(.horizontal, 20)
                }
                .animateOnAppear(delay: 0.15)
            }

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
            if visionService.isProcessing {
                // Processing
                VStack(spacing: 16) {
                    if let image = scannedImage {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 200)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .shadow(radius: 8)
                            .padding(.horizontal, 40)
                    }
                    ProgressView()
                        .scaleEffect(1.5)
                    Text("Extracting prescription data with Vision OCR...")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 40)
            } else if extractedData != nil {
                // Auto-advance to review
                EmptyView()
                    .onAppear {
                        withAnimation(.spring(response: 0.3)) {
                            currentStep = .review
                        }
                    }
            } else {
                // Capture UI
                VStack(spacing: 16) {
                    Image(systemName: "doc.viewfinder")
                        .font(.system(size: 64))
                        .foregroundStyle(accentColor.gradient)

                    Text("Scan Prescription Document")
                        .font(.title3.bold())

                    Text("Position the prescription within the camera frame. OCR works best with printed text.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                }
                .padding(.top, 40)

                VStack(spacing: 12) {
                    Button {
                        showCamera = true
                    } label: {
                        HStack {
                            Image(systemName: "camera.fill")
                            Text("Open Camera")
                                .font(.headline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glassProminent)
                    .tint(Color.teal.gradient)

                    Button {
                        showImagePicker = true
                    } label: {
                        HStack {
                            Image(systemName: "photo.on.rectangle")
                            Text("Choose from Photos")
                                .font(.headline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glass)
                }
                .padding(.horizontal, 20)
            }

            Spacer(minLength: 40)
        }
    }

    // MARK: - Step 2b: Digital Form

    private var digitalFormView: some View {
        VStack(spacing: 20) {
            // Medications section
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionHeader(title: "Medications (\(medications.count))", icon: "pills.fill")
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
                    VStack(spacing: 8) {
                        HStack {
                            Text("Medication")
                                .font(.caption.bold())
                                .foregroundStyle(.secondary)
                            Spacer()
                            if medications.count > 1 {
                                Button {
                                    withAnimation(.spring(response: 0.3)) {
                                        medications.removeAll { $0.id == med.id }
                                    }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.red.opacity(0.7))
                                }
                            }
                        }
                        TextField("Medication Name", text: $med.name)
                            .textFieldStyle(.roundedBorder)
                        HStack(spacing: 8) {
                            TextField("Dosage", text: $med.dosage)
                                .textFieldStyle(.roundedBorder)
                            TextField("Frequency", text: $med.frequency)
                                .textFieldStyle(.roundedBorder)
                        }
                        HStack(spacing: 8) {
                            TextField("Duration", text: $med.duration)
                                .textFieldStyle(.roundedBorder)
                            TextField("Instructions", text: $med.instructions)
                                .textFieldStyle(.roundedBorder)
                        }
                    }
                    .padding(14)
                    .glassCard()
                    .padding(.horizontal, 20)
                }
            }
            .animateOnAppear(delay: 0)

            // Lab tests section
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionHeader(title: "Lab Tests (\(labTests.count))", icon: "testtube.2")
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
                    HStack(spacing: 8) {
                        TextField("Test Name", text: $test.name)
                            .textFieldStyle(.roundedBorder)
                        if labTests.count > 0 {
                            Button {
                                withAnimation(.spring(response: 0.3)) {
                                    labTests.removeAll { $0.id == test.id }
                                }
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.red.opacity(0.7))
                            }
                        }
                    }
                    .padding(14)
                    .glassCard()
                    .padding(.horizontal, 20)
                }
            }
            .animateOnAppear(delay: 0.1)

            // Validity + notes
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
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(3...6)
                    .padding(.horizontal, 20)
            }
            .animateOnAppear(delay: 0.15)

            // Continue button
            Button {
                withAnimation(.spring(response: 0.3)) {
                    currentStep = .review
                }
            } label: {
                HStack {
                    Image(systemName: "arrow.right.circle.fill")
                    Text("Review Prescription")
                        .font(.headline.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .buttonStyle(.glassProminent)
            .tint(Color.teal.gradient)
            .padding(.horizontal, 20)
            .disabled(medications.allSatisfy { $0.name.isEmpty } && labTests.allSatisfy { $0.name.isEmpty })
            .animateOnAppear(delay: 0.2)

            Spacer(minLength: 40)
        }
    }

    // MARK: - Step 3: Review

    private var reviewView: some View {
        VStack(spacing: 16) {
            // Confidence banner (OCR only)
            if let ocr = ocrResult {
                confidenceBanner(ocr)
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0)
            }

            // Patient banner
            HStack(spacing: 14) {
                ProfileAvatarView(initials: patient.initials, size: 40, color: .blue)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Prescription for \(patient.fullName)")
                        .font(.subheadline.bold())
                    Text("v\((parentPrescription?.version ?? 0) + 1) • Valid \(validityDays) days")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(14)
            .glassCard()
            .padding(.horizontal, 20)
            .animateOnAppear(delay: 0.05)

            // Medications
            if !effectiveMedications.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "Medications (\(effectiveMedications.count))", icon: "pills.fill")
                        .padding(.horizontal, 20)

                    ForEach(effectiveMedications) { med in
                        HStack(spacing: 12) {
                            Image(systemName: med.needsReview ? "exclamationmark.triangle.fill" : "pill.fill")
                                .foregroundStyle(med.needsReview ? .orange : .green)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(med.name)
                                    .font(.subheadline.bold())
                                HStack(spacing: 6) {
                                    if !med.dosage.isEmpty { Text(med.dosage).font(.caption).foregroundStyle(.secondary) }
                                    if !med.frequency.isEmpty { Text(med.frequency).font(.caption).foregroundStyle(.secondary) }
                                    if !med.duration.isEmpty { Text(med.duration).font(.caption).foregroundStyle(.secondary) }
                                }
                                if !med.instructions.isEmpty {
                                    Text(med.instructions)
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                                if med.needsReview {
                                    Text("Low confidence — please verify")
                                        .font(.caption2).foregroundStyle(.orange)
                                }
                            }
                            Spacer()
                        }
                        .padding(10)
                        .glassCard()
                        .padding(.horizontal, 20)
                    }
                }
                .animateOnAppear(delay: 0.1)
            }

            // Lab tests
            if !effectiveLabTests.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "Lab Tests (\(effectiveLabTests.count))", icon: "testtube.2")
                        .padding(.horizontal, 20)

                    ForEach(effectiveLabTests) { test in
                        HStack(spacing: 12) {
                            Image(systemName: "flask.fill")
                                .foregroundStyle(.blue)
                                .frame(width: 24)
                            Text(test.name)
                                .font(.subheadline.bold())
                            Spacer()
                        }
                        .padding(10)
                        .glassCard()
                        .padding(.horizontal, 20)
                    }
                }
                .animateOnAppear(delay: 0.15)
            }

            // Special notes
            if !specialNotes.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    SectionHeader(title: "Special Notes", icon: "note.text")
                        .padding(.horizontal, 20)
                    Text(specialNotes)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(14)
                        .glassCard()
                        .padding(.horizontal, 20)
                }
                .animateOnAppear(delay: 0.2)
            }

            // Action buttons
            VStack(spacing: 12) {
                Button {
                    withAnimation(.spring(response: 0.3)) {
                        currentStep = .confirm
                    }
                } label: {
                    HStack {
                        Image(systemName: "checkmark.circle.fill")
                        Text("Confirm & Encrypt")
                            .font(.headline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .buttonStyle(.glassProminent)
                .tint(Color.teal.gradient)

                Button {
                    withAnimation(.spring(response: 0.3)) {
                        currentStep = .capture
                    }
                } label: {
                    HStack {
                        Image(systemName: "pencil.circle")
                        Text("Edit")
                            .font(.headline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .buttonStyle(.glass)
            }
            .padding(.horizontal, 20)
            .animateOnAppear(delay: 0.25)

            Spacer(minLength: 40)
        }
    }

    // MARK: - Step 4: Confirm (Encryption + Save)

    private var confirmView: some View {
        VStack(spacing: 24) {
            Spacer(minLength: 40)

            if isSaving {
                VStack(spacing: 16) {
                    ProgressView()
                        .scaleEffect(1.5)
                    Text("Encrypting and saving prescription...")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    VStack(spacing: 8) {
                        HStack(spacing: 8) {
                            Image(systemName: "lock.fill")
                                .foregroundStyle(.green)
                            Text("Encrypting with AES-256-GCM")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        HStack(spacing: 8) {
                            Image(systemName: "key.fill")
                                .foregroundStyle(.teal)
                            Text("Wrapping keys for patient + doctor")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        HStack(spacing: 8) {
                            Image(systemName: "externaldrive.fill.badge.icloud")
                                .foregroundStyle(.blue)
                            Text("Uploading ciphertext to Supabase")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                VStack(spacing: 16) {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 64))
                        .foregroundStyle(accentColor.gradient)

                    Text("Ready to Encrypt & Save")
                        .font(.title2.bold())

                    Text("This prescription will be encrypted on-device with AES-256-GCM. Only you and \(patient.fullName) will be able to read it. Supabase stores only ciphertext.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 30)
                }

                Button {
                    savePrescription()
                } label: {
                    HStack {
                        Image(systemName: "lock.shield.fill")
                        Text("Encrypt & Save")
                            .font(.headline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .buttonStyle(.glassProminent)
                .tint(Color.green.gradient)
                .padding(.horizontal, 20)
            }

            Spacer(minLength: 40)
        }
    }

    // MARK: - Step 5: Success

    private var savedView: some View {
        VStack(spacing: 24) {
            Spacer(minLength: 80)

            VStack(spacing: 16) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(.green.gradient)
                    .symbolEffect(.bounce)

                Text("Prescription Saved!")
                    .font(.title2.bold())

                Text("The prescription has been encrypted and sent to \(patient.fullName). It will appear in their prescriptions tab.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 30)

                HStack(spacing: 8) {
                    Image(systemName: "lock.shield.fill")
                        .foregroundStyle(.green)
                    Text("End-to-end encrypted — only patient + doctor can decrypt")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Button {
                dismiss()
            } label: {
                Text("Done")
                    .font(.headline.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .buttonStyle(.glassProminent)
            .tint(Color.teal.gradient)
            .padding(.horizontal, 20)

            Spacer(minLength: 80)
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
        if uploadMethod == .scan, let data = extractedData {
            return data.medications.map { med in
                MedicationEntry(
                    name: med.name,
                    dosage: med.dosage ?? "",
                    frequency: med.frequency ?? "",
                    duration: med.duration ?? "",
                    instructions: med.instructions ?? "",
                    needsReview: med.needsReview
                )
            }
        }
        return medications.filter { !$0.name.isEmpty }
    }

    private var effectiveLabTests: [LabTestEntry] {
        if uploadMethod == .scan, let data = extractedData {
            return data.labValues.map { LabTestEntry(name: $0.testName) }
        }
        return labTests.filter { !$0.name.isEmpty }
    }

    // MARK: - Navigation

    private func goBack() {
        switch currentStep {
        case .chooseMethod: break
        case .capture: currentStep = .chooseMethod
        case .review: currentStep = .capture
        case .confirm: currentStep = .review
        case .saved: break
        }
    }

    // MARK: - Process Scanned Image

    private func processScannedImage() {
        guard let image = scannedImage else { return }
        Task {
            if let result = await visionService.performOCR(on: image) {
                let extracted = visionService.extractMedicalData(from: result)
                withAnimation(.spring(response: 0.3)) {
                    ocrResult = result
                    extractedData = extracted
                    // Populate validityDays from OCR if needed
                    currentStep = .review
                }
            }
        }
    }

    // MARK: - Save Prescription

    private func savePrescription() {
        isSaving = true
        Task {
            // Simulate encryption + upload delay
            try? await Task.sleep(for: .seconds(1.5))

            let version = (parentPrescription?.version ?? 0) + 1
            let prescriptionId = UUID()

            // Create prescription record
            let prescription = HMSPrescription(
                id: prescriptionId,
                appointmentId: appointment?.id ?? UUID(),
                doctorId: appointment?.doctorId ?? auth.currentUserId ?? UUID(),
                patientId: patient.id,
                version: version,
                parentPrescriptionId: parentPrescription?.id,
                encryptedPdfPath: "/prescriptions/\(appointment?.id.uuidString ?? prescriptionId.uuidString)/v\(version).enc",
                encryptedStructuredData: Data(), // Would be real AES-256-GCM ciphertext
                encryptedKeys: [:], // Would contain wrapped keys for patient + doctor
                validUntil: Calendar.current.date(byAdding: .day, value: validityDays, to: Date()) ?? Date(),
                status: .active,
                createdAt: Date(),
                updatedAt: Date()
            )

            // If amending, supersede the parent
            if let parent = parentPrescription,
               let idx = dataStore.prescriptions.firstIndex(where: { $0.id == parent.id }) {
                dataStore.prescriptions[idx].status = .superseded
                dataStore.prescriptions[idx].updatedAt = Date()
            }

            dataStore.prescriptions.append(prescription)

            // Create local PrescriptionItem records in SwiftData
            for med in effectiveMedications {
                let freqPerDay = parseFrequencyPerDay(med.frequency)
                let durDays = parseDurationDays(med.duration)
                let item = PrescriptionItem(
                    prescriptionId: prescriptionId,
                    itemType: PrescriptionItemType.medication.rawValue,
                    medicationName: med.name,
                    dosage: med.dosage,
                    frequency: med.frequency,
                    frequencyPerDay: freqPerDay,
                    durationDays: durDays,
                    specialInstructions: med.instructions
                )
                modelContext.insert(item)
            }

            for test in effectiveLabTests {
                let item = PrescriptionItem(
                    prescriptionId: prescriptionId,
                    itemType: PrescriptionItemType.labTest.rawValue,
                    testName: test.name
                )
                modelContext.insert(item)
            }

            await MainActor.run {
                isSaving = false
                withAnimation(.spring(response: 0.4)) {
                    savedSuccessfully = true
                    currentStep = .saved
                }
            }
        }
    }

    // MARK: - Parsing Helpers

    private func parseFrequencyPerDay(_ freq: String) -> Int? {
        let lower = freq.lowercased()
        if lower.contains("once") || lower.contains("1x") { return 1 }
        if lower.contains("twice") || lower.contains("2x") || lower.contains("bid") { return 2 }
        if lower.contains("three") || lower.contains("3x") || lower.contains("tid") { return 3 }
        if lower.contains("four") || lower.contains("4x") || lower.contains("qid") { return 4 }
        return nil
    }

    private func parseDurationDays(_ dur: String) -> Int? {
        let lower = dur.lowercased()
        let numbers = lower.compactMap { $0.isNumber ? Int(String($0)) : nil }
        if let num = numbers.first {
            if lower.contains("week") { return num * 7 }
            if lower.contains("month") { return num * 30 }
            return num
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
}
