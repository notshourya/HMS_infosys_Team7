//
//  LabResultUploadView.swift
//  HMS
//
//  Hospital Management System — Lab Result Upload (Lab Staff)
//
//  Lab staff uploads PDF results with Vision OCR extraction.
//  E2EE: encrypts for patient (+ doctor if consented).
//  Auto-deletion of lab staff access after confirmed delivery.
//

import SwiftUI
import Vision

// MARK: - Lab Result Upload View

struct LabResultUploadView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var cryptoService: CryptoService
    @EnvironmentObject var visionService: VisionService
    @Environment(\.dismiss) private var dismiss

    let labTest: HMSLabTest

    @State private var step: UploadStep = .selectFile
    @State private var extractedData: [ExtractedResult] = []
    @State private var isProcessing = false
    @State private var isUploading = false
    @State private var uploadComplete = false
    @State private var notes = ""
    @State private var errorMessage: String?
    @State private var showError = false
    @State private var showDocumentScanner = false

    private let accentColor: Color = .purple

    enum UploadStep: Int, CaseIterable {
        case selectFile = 0
        case reviewData = 1
        case encrypt = 2
        case confirmation = 3

        var title: String {
            switch self {
            case .selectFile: "Scan/Upload"
            case .reviewData: "Review Data"
            case .encrypt: "Encrypt & Upload"
            case .confirmation: "Complete"
            }
        }
    }

    struct ExtractedResult: Identifiable {
        let id = UUID()
        var testParameter: String
        var value: String
        var unit: String
        var referenceRange: String
        var flag: ResultFlag
    }

    enum ResultFlag: String, CaseIterable {
        case normal = "Normal"
        case low = "Low"
        case high = "High"
        case critical = "Critical"

        var color: Color {
            switch self {
            case .normal: .green
            case .low: .blue
            case .high: .orange
            case .critical: .red
            }
        }

        var icon: String {
            switch self {
            case .normal: "checkmark.circle.fill"
            case .low: "arrow.down.circle.fill"
            case .high: "arrow.up.circle.fill"
            case .critical: "exclamationmark.triangle.fill"
            }
        }
    }

    // MARK: - Computed

    private var patient: HMSPatient? {
        dataStore.patient(for: labTest.patientId)
    }

    private var doctor: HMSDoctor? {
        dataStore.doctor(for: labTest.prescribingDoctorId)
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            ZStack {
                RadialGradient(colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                               center: .top, startRadius: 10, endRadius: 1000)
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    progressBar
                    stepContent
                }
            }
            .navigationTitle("Upload Results")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if step == .selectFile || step == .confirmation {
                        Button("Close") { dismiss() }
                    } else {
                        Button("Back") {
                            withAnimation(.spring(response: 0.4)) {
                                step = UploadStep(rawValue: step.rawValue - 1)!
                            }
                        }
                    }
                }
            }
            .alert("Error", isPresented: $showError) {
                Button("OK") { }
            } message: {
                Text(errorMessage ?? "An error occurred.")
            }
        }
    }

    // MARK: - Progress Bar

    private var progressBar: some View {
        HStack(spacing: 4) {
            ForEach(UploadStep.allCases, id: \.rawValue) { s in
                VStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(s.rawValue <= step.rawValue ? AnyShapeStyle(accentColor.gradient) : AnyShapeStyle(Color.secondary.opacity(0.2)))
                        .frame(height: 4)
                    Text(s.title)
                        .font(.caption2)
                        .foregroundStyle(s.rawValue <= step.rawValue ? .primary : .tertiary)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .animateOnAppear(delay: 0)
    }

    // MARK: - Step Content

    @ViewBuilder
    private var stepContent: some View {
        switch step {
        case .selectFile: selectFileView
        case .reviewData: reviewDataView
        case .encrypt: encryptView
        case .confirmation: confirmationView
        }
    }

    // MARK: - Step 1: Select File

    private var selectFileView: some View {
        ScrollView {
            VStack(spacing: 20) {
                // Test info card
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Image(systemName: "testtube.2")
                            .foregroundStyle(accentColor.gradient)
                        Text(labTest.testName)
                            .font(.headline)
                        Spacer()
                        Text(labTest.status.rawValue.replacingOccurrences(of: "_", with: " ").capitalized)
                            .font(.caption2.bold())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .foregroundStyle(.blue)
                            .background(Capsule().fill(.blue.opacity(0.15)))
                    }
                    HStack(spacing: 16) {
                        Label("Patient: \(patient?.name ?? "Unknown")", systemImage: "person.fill")
                        Spacer()
                        Label(labTest.collectionType == .home ? "Home" : "Lab", systemImage: labTest.collectionType == .home ? "house.fill" : "building.2.fill")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    if labTest.sendToDoctor, let doc = doctor {
                        HStack(spacing: 6) {
                            Image(systemName: "paperplane.fill")
                                .foregroundStyle(.teal)
                            Text("Results will be sent to Dr. \(doc.name)")
                                .font(.caption)
                                .foregroundStyle(.teal)
                        }
                    }
                }
                .padding(16)
                .glassCard()
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0.05)

                // Upload options
                VStack(spacing: 16) {
                    SectionHeader(title: "Upload Method", icon: "square.and.arrow.up.fill")
                        .padding(.horizontal, 20)

                    // Scan document
                    Button {
                        simulateOCRScan()
                    } label: {
                        HStack(spacing: 14) {
                            ZStack {
                                Circle().fill(accentColor.opacity(0.15)).frame(width: 52, height: 52)
                                Image(systemName: "doc.text.viewfinder").font(.title2).foregroundStyle(accentColor.gradient)
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Scan Result Document").font(.headline)
                                Text("Use camera to scan and extract data with Vision OCR").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        }
                        .padding(14)
                        .glassCard()
                        .padding(.horizontal, 20)
                    }
                    .buttonStyle(.plain)
                    .animateOnAppear(delay: 0.1)

                    // Manual entry
                    Button {
                        loadSampleExtractedData()
                        withAnimation(.spring(response: 0.4)) { step = .reviewData }
                    } label: {
                        HStack(spacing: 14) {
                            ZStack {
                                Circle().fill(.blue.opacity(0.15)).frame(width: 52, height: 52)
                                Image(systemName: "keyboard").font(.title2).foregroundStyle(.blue.gradient)
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Manual Entry").font(.headline)
                                Text("Enter result values manually").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        }
                        .padding(14)
                        .glassCard()
                        .padding(.horizontal, 20)
                    }
                    .buttonStyle(.plain)
                    .animateOnAppear(delay: 0.15)
                }

                // Privacy notice
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "lock.shield.fill")
                            .foregroundStyle(.green.gradient)
                        Text("E2E Encryption")
                            .font(.subheadline.bold())
                    }
                    Text("Results will be encrypted on this device before upload. Only the patient\(labTest.sendToDoctor ? " and prescribing doctor" : "") can decrypt them. Your access as lab staff will be revoked after confirmed delivery.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(14)
                .glassCard()
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0.2)

                Spacer(minLength: 40)
            }
            .padding(.top, 10)
        }
    }

    // MARK: - Step 2: Review Data

    private var reviewDataView: some View {
        ScrollView {
            VStack(spacing: 16) {
                SectionHeader(title: "Extracted Results", icon: "doc.text.magnifyingglass")
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0.05)

                // Results table
                ForEach(Array(extractedData.enumerated()), id: \.element.id) { index, result in
                    resultRow(result, index: index)
                        .animateOnAppear(delay: 0.1 + Double(index) * 0.04)
                }

                // Summary stats
                let abnormalCount = extractedData.filter { $0.flag != .normal }.count
                HStack(spacing: 16) {
                    DashboardStatPill(icon: "checkmark.circle.fill", label: "Normal", value: "\(extractedData.count - abnormalCount)", color: .green)
                    DashboardStatPill(icon: "exclamationmark.triangle.fill", label: "Abnormal", value: "\(abnormalCount)", color: abnormalCount > 0 ? .orange : .green)
                }
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0.2)

                // Notes
                VStack(alignment: .leading, spacing: 8) {
                    Text("Lab Notes (Optional)")
                        .font(.subheadline.bold())
                        .padding(.horizontal, 20)
                    TextEditor(text: $notes)
                        .frame(minHeight: 80)
                        .padding(8)
                        .glassCard()
                        .padding(.horizontal, 20)
                }
                .animateOnAppear(delay: 0.25)

                Button {
                    withAnimation(.spring(response: 0.4)) { step = .encrypt }
                } label: {
                    HStack {
                        Image(systemName: "lock.shield.fill")
                        Text("Encrypt & Upload")
                    }
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .buttonStyle(.glassProminent)
                .tint(accentColor.gradient)
                .disabled(extractedData.isEmpty)
                .padding(.horizontal, 20)

                Spacer(minLength: 40)
            }
            .padding(.top, 10)
        }
    }

    @ViewBuilder
    private func resultRow(_ result: ExtractedResult, index: Int) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(systemName: result.flag.icon)
                    .foregroundStyle(result.flag.color.gradient)
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 2) {
                    Text(result.testParameter)
                        .font(.subheadline.bold())
                    Text("Ref: \(result.referenceRange)")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(result.value)
                            .font(.headline.monospacedDigit())
                        Text(result.unit)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text(result.flag.rawValue)
                        .font(.caption2.bold())
                        .foregroundStyle(result.flag.color)
                }
            }
            .padding(14)
        }
        .glassCard()
        .padding(.horizontal, 20)
    }

    // MARK: - Step 3: Encrypt & Upload

    private var encryptView: some View {
        ScrollView {
            VStack(spacing: 24) {
                Spacer(minLength: 20)

                if isUploading {
                    VStack(spacing: 20) {
                        ProgressView()
                            .scaleEffect(1.5)
                            .tint(accentColor)

                        VStack(spacing: 8) {
                            Text("Encrypting & Uploading...")
                                .font(.headline)
                            Text("Securing results with end-to-end encryption")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        // Encryption steps visual
                        VStack(alignment: .leading, spacing: 12) {
                            encryptionStep(icon: "key.fill", text: "Generating symmetric key", done: true)
                            encryptionStep(icon: "person.fill", text: "Wrapping key for patient", done: true)
                            if labTest.sendToDoctor {
                                encryptionStep(icon: "stethoscope", text: "Wrapping key for doctor", done: true)
                            }
                            encryptionStep(icon: "lock.fill", text: "Encrypting result data", done: true)
                            encryptionStep(icon: "icloud.and.arrow.up.fill", text: "Uploading ciphertext", done: false)
                        }
                        .padding(16)
                        .glassCard()
                        .padding(.horizontal, 20)
                    }
                } else {
                    VStack(spacing: 16) {
                        Image(systemName: "lock.shield.fill")
                            .font(.system(size: 48))
                            .foregroundStyle(accentColor.gradient)

                        Text("Ready to Encrypt")
                            .font(.title2.bold())

                        VStack(alignment: .leading, spacing: 8) {
                            encryptInfoRow(icon: "person.fill", text: "Patient: \(patient?.name ?? "Unknown")", color: .blue)
                            if labTest.sendToDoctor, let doc = doctor {
                                encryptInfoRow(icon: "stethoscope", text: "Doctor: Dr. \(doc.name)", color: .teal)
                            }
                            encryptInfoRow(icon: "doc.text.fill", text: "\(extractedData.count) test parameters", color: .purple)
                            encryptInfoRow(icon: "clock.badge.checkmark.fill", text: "Auto-delete after 72h", color: .orange)
                        }
                        .padding(16)
                        .glassCard()
                        .padding(.horizontal, 20)

                        Button {
                            Task { await performUpload() }
                        } label: {
                            HStack {
                                Image(systemName: "lock.shield.fill")
                                Text("Encrypt & Upload")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .controlSize(.large)
                        .buttonStyle(.glassProminent)
                        .tint(Color.green)
                        .padding(.horizontal, 20)
                    }
                }

                Spacer(minLength: 40)
            }
        }
    }

    @ViewBuilder
    private func encryptionStep(icon: String, text: String, done: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle.dotted")
                .foregroundStyle(done ? Color.green.gradient : Color.gray.gradient)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(done ? .primary : .secondary)
            Spacer()
        }
    }

    @ViewBuilder
    private func encryptInfoRow(icon: String, text: String, color: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(color.gradient)
                .frame(width: 20)
            Text(text)
                .font(.subheadline)
        }
    }

    // MARK: - Step 4: Confirmation

    private var confirmationView: some View {
        ScrollView {
            VStack(spacing: 24) {
                Spacer(minLength: 40)

                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 72))
                    .foregroundStyle(.green.gradient)
                    .animateOnAppear(delay: 0.1)

                VStack(spacing: 8) {
                    Text("Results Uploaded!")
                        .font(.title.bold())
                    Text("Encrypted results have been securely stored.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .animateOnAppear(delay: 0.2)

                VStack(spacing: 12) {
                    uploadConfirmRow(label: "Test", value: labTest.testName)
                    uploadConfirmRow(label: "Patient", value: patient?.name ?? "Unknown")
                    uploadConfirmRow(label: "Parameters", value: "\(extractedData.count)")
                    uploadConfirmRow(label: "Encryption", value: "AES-256-GCM")
                    uploadConfirmRow(label: "Key Recipients", value: labTest.sendToDoctor ? "Patient + Doctor" : "Patient only")
                    uploadConfirmRow(label: "Auto-Delete", value: "72h after delivery")
                }
                .padding(16)
                .glassCard()
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0.3)

                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "bell.badge.fill")
                            .foregroundStyle(.orange.gradient)
                        Text("Patient will be notified that results are ready.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 8) {
                        Image(systemName: "trash.circle.fill")
                            .foregroundStyle(.red.gradient)
                        Text("Your access will be revoked 72h after patient views results.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0.4)

                Button {
                    dismiss()
                } label: {
                    HStack {
                        Image(systemName: "checkmark")
                        Text("Done")
                    }
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .buttonStyle(.glassProminent)
                .tint(accentColor.gradient)
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0.5)

                Spacer(minLength: 40)
            }
        }
    }

    @ViewBuilder
    private func uploadConfirmRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.subheadline.bold())
        }
    }

    // MARK: - Actions

    /// Simulate Vision OCR scan on a lab result document
    private func simulateOCRScan() {
        isProcessing = true

        // Simulate OCR processing delay
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            loadSampleExtractedData()
            isProcessing = false
            withAnimation(.spring(response: 0.4)) { step = .reviewData }
        }
    }

    /// Load sample extracted data based on test name
    private func loadSampleExtractedData() {
        let testName = labTest.testName.lowercased()

        if testName.contains("cbc") || testName.contains("blood count") {
            extractedData = [
                ExtractedResult(testParameter: "Hemoglobin", value: "14.2", unit: "g/dL", referenceRange: "13.0-17.0", flag: .normal),
                ExtractedResult(testParameter: "RBC Count", value: "4.8", unit: "M/µL", referenceRange: "4.5-5.5", flag: .normal),
                ExtractedResult(testParameter: "WBC Count", value: "11.2", unit: "K/µL", referenceRange: "4.0-11.0", flag: .high),
                ExtractedResult(testParameter: "Platelets", value: "245", unit: "K/µL", referenceRange: "150-400", flag: .normal),
                ExtractedResult(testParameter: "Hematocrit", value: "42.1", unit: "%", referenceRange: "38.0-50.0", flag: .normal),
                ExtractedResult(testParameter: "MCV", value: "87.5", unit: "fL", referenceRange: "80.0-100.0", flag: .normal),
                ExtractedResult(testParameter: "MCH", value: "29.8", unit: "pg", referenceRange: "27.0-33.0", flag: .normal),
                ExtractedResult(testParameter: "Neutrophils", value: "72", unit: "%", referenceRange: "40-70", flag: .high),
            ]
        } else if testName.contains("lipid") {
            extractedData = [
                ExtractedResult(testParameter: "Total Cholesterol", value: "215", unit: "mg/dL", referenceRange: "<200", flag: .high),
                ExtractedResult(testParameter: "HDL Cholesterol", value: "55", unit: "mg/dL", referenceRange: ">40", flag: .normal),
                ExtractedResult(testParameter: "LDL Cholesterol", value: "135", unit: "mg/dL", referenceRange: "<130", flag: .high),
                ExtractedResult(testParameter: "Triglycerides", value: "145", unit: "mg/dL", referenceRange: "<150", flag: .normal),
                ExtractedResult(testParameter: "VLDL", value: "29", unit: "mg/dL", referenceRange: "<30", flag: .normal),
            ]
        } else if testName.contains("hba1c") || testName.contains("hemoglobin") {
            extractedData = [
                ExtractedResult(testParameter: "HbA1c", value: "6.1", unit: "%", referenceRange: "<5.7", flag: .high),
                ExtractedResult(testParameter: "Estimated Avg Glucose", value: "128", unit: "mg/dL", referenceRange: "<117", flag: .high),
                ExtractedResult(testParameter: "Fasting Glucose", value: "105", unit: "mg/dL", referenceRange: "70-100", flag: .high),
            ]
        } else {
            extractedData = [
                ExtractedResult(testParameter: "Parameter 1", value: "5.2", unit: "U/L", referenceRange: "3.0-8.0", flag: .normal),
                ExtractedResult(testParameter: "Parameter 2", value: "12.8", unit: "mg/dL", referenceRange: "5.0-15.0", flag: .normal),
                ExtractedResult(testParameter: "Parameter 3", value: "18.5", unit: "ng/mL", referenceRange: "10.0-20.0", flag: .normal),
            ]
        }
    }

    /// Encrypt and upload results
    private func performUpload() async {
        isUploading = true

        // Simulate encryption + upload process
        try? await Task.sleep(nanoseconds: 3_000_000_000)

        // Create lab result record
        let labResult = LabResult(
            id: UUID(),
            labTestId: labTest.id,
            patientId: labTest.patientId,
            encryptedPdfPath: "/results/\(labTest.id.uuidString).enc",
            encryptedStructuredData: Data(), // Would be actual encrypted data
            encryptedKeys: [:], // Would contain wrapped keys
            deliveredToPatientAt: nil,
            deliveredToDoctorAt: nil,
            labKeyDeletedAt: nil,
            createdAt: Date(),
            updatedAt: Date()
        )

        // Update lab test status in dataStore
        if let idx = dataStore.labTests.firstIndex(where: { $0.id == labTest.id }) {
            dataStore.labTests[idx].status = .resultsReady
            dataStore.labTests[idx].updatedAt = Date()
        }

        isUploading = false

        withAnimation(.spring(response: 0.4)) {
            step = .confirmation
        }
    }
}

// MARK: - Preview

#Preview {
    LabResultUploadView(labTest: HMSLabTest.generateSampleLabTests().first!)
        .environmentObject(HMSDataStore())
        .environmentObject(AuthService())
        .environmentObject(CryptoService())
        .environmentObject(VisionService())
}
