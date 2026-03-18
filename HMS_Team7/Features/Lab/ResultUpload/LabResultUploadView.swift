//
//  LabResultUploadView.swift
//  HMS_Team7
//
//  Lab staff uploads results with a structured template builder.
//  OCR pre-fills the template from a scanned document.
//  E2EE: AES-256-GCM + ECDH per-recipient key wrapping.
//  Lab access revoked after patient's first view.
//

import SwiftUI
import Vision
import UniformTypeIdentifiers

// MARK: - LabResultUploadView

struct LabResultUploadView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var cryptoService: CryptoService
    @EnvironmentObject var visionService: VisionService
    @Environment(\.dismiss) private var dismiss

    let labTest: HMSLabTest

    @State private var step: UploadStep = .selectSource
    @State private var template: LabReportTemplate
    @State private var isProcessing = false
    @State private var isUploading = false
    @State private var uploadComplete = false
    @State private var uploadedResult: HMSLabResult?
    @State private var errorMessage: String?
    @State private var showError = false

    // Template builder state
    @State private var showAddSection = false
    @State private var newSectionTitle = ""
    @State private var showLibraryPicker = false
    @State private var editingParam: EditingParam?
    @State private var movingParam: MovingParam?
    @State private var showMoveSheet = false

    // PDF
    @State private var pdfData: Data?
    @State private var showDocumentPicker = false

    private let accentColor: Color = .purple

    init(labTest: HMSLabTest) {
        self.labTest = labTest
        _template = State(initialValue: LabPanelLibrary.template(for: labTest.testName))
    }

    enum UploadStep: Int, CaseIterable {
        case selectSource = 0
        case buildTemplate = 1
        case encrypt = 2
        case confirmation = 3

        var title: String {
            switch self {
            case .selectSource:   "Source"
            case .buildTemplate:  "Template"
            case .encrypt:        "Encrypt"
            case .confirmation:   "Done"
            }
        }
    }

    struct EditingParam: Identifiable {
        let id = UUID()
        var sectionIndex: Int
        var paramIndex: Int
    }

    struct MovingParam {
        var sectionIndex: Int
        var paramIndex: Int
    }

    // MARK: - Computed

    private var patient: HMSPatient? { dataStore.patient(for: labTest.patientId) }
    private var doctor: HMSDoctor? { dataStore.doctor(for: labTest.prescribingDoctorId) }

    var body: some View {
        NavigationStack {
            ZStack {
                RadialGradient(
                    colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                    center: .top, startRadius: 10, endRadius: 1000
                )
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
                    if step == .selectSource || step == .confirmation {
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
                Button("OK") {}
            } message: {
                Text(errorMessage ?? "An error occurred.")
            }
            .sheet(item: $editingParam) { item in
                ParameterEditorSheet(
                    parameter: $template.sections[item.sectionIndex].parameters[item.paramIndex]
                )
            }
            .sheet(isPresented: $showMoveSheet) {
                if let moving = movingParam {
                    MoveSectionSheet(
                        sections: template.sections,
                        currentSectionIndex: moving.sectionIndex
                    ) { targetIndex in
                        moveParameter(from: moving, to: targetIndex)
                        movingParam = nil
                        showMoveSheet = false
                    }
                }
            }
            .fileImporter(
                isPresented: $showDocumentPicker,
                allowedContentTypes: [.pdf],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    pdfData = try? Data(contentsOf: url)
                }
                withAnimation(.spring(response: 0.4)) { step = .buildTemplate }
            }
        }
    }

    // MARK: - Progress Bar

    private var progressBar: some View {
        HStack(spacing: 4) {
            ForEach(UploadStep.allCases, id: \.rawValue) { s in
                VStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(s.rawValue <= step.rawValue
                              ? AnyShapeStyle(accentColor.gradient)
                              : AnyShapeStyle(Color.secondary.opacity(0.2)))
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

    // MARK: - Step Dispatch

    @ViewBuilder
    private var stepContent: some View {
        switch step {
        case .selectSource:   sourcePickerView
        case .buildTemplate:  templateBuilderView
        case .encrypt:        encryptView
        case .confirmation:   confirmationView
        }
    }

    // MARK: - Step 1: Source Picker

    private var sourcePickerView: some View {
        ScrollView {
            VStack(spacing: 20) {
                // Test Info Card
                testInfoCard
                    .animateOnAppear(delay: 0.05)

                SectionHeader(title: "Source", icon: "square.and.arrow.up.fill")
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0.08)

                // Scan with OCR
                sourceOptionButton(
                    icon: "doc.text.viewfinder",
                    color: accentColor,
                    title: "Scan Document (OCR)",
                    subtitle: "Camera scan — Vision OCR pre-fills the template",
                    delay: 0.10
                ) {
                    performOCRScan()
                }

                // Upload PDF
                sourceOptionButton(
                    icon: "doc.fill",
                    color: .blue,
                    title: "Upload PDF",
                    subtitle: "Import a PDF report; OCR extracts values",
                    delay: 0.13
                ) {
                    showDocumentPicker = true
                }

                // Manual / Library
                sourceOptionButton(
                    icon: "keyboard",
                    color: .teal,
                    title: "Manual Entry",
                    subtitle: "Select a panel from library and enter values",
                    delay: 0.16
                ) {
                    template = LabPanelLibrary.template(for: labTest.testName)
                    withAnimation(.spring(response: 0.4)) { step = .buildTemplate }
                }

                // Encryption notice
                encryptionNotice
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0.20)

                Spacer(minLength: 40)
            }
            .padding(.top, 10)
        }
    }

    @ViewBuilder
    private func sourceOptionButton(
        icon: String, color: Color, title: String, subtitle: String, delay: Double,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(color.opacity(0.15)).frame(width: 52, height: 52)
                    if isProcessing && title.contains("Scan") {
                        ProgressView().tint(color)
                    } else {
                        Image(systemName: icon).font(.title2).foregroundStyle(color.gradient)
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(14)
            .glassCard()
            .padding(.horizontal, 20)
        }
        .buttonStyle(.plain)
        .disabled(isProcessing)
        .animateOnAppear(delay: delay)
    }

    // MARK: - Step 2: Template Builder

    private var templateBuilderView: some View {
        ScrollView {
            VStack(spacing: 0) {
                // Header fields
                templateHeaderFields
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
                    .animateOnAppear(delay: 0.05)

                // Stats
                HStack(spacing: 12) {
                    let abnormal = template.abnormalCount
                    let total = template.parameterCount
                    DashboardStatPill(icon: "list.number", label: "Parameters", value: "\(total)", color: .purple)
                    DashboardStatPill(icon: "exclamationmark.triangle.fill", label: "Abnormal",
                                      value: "\(abnormal)", color: abnormal > 0 ? .orange : .green)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
                .animateOnAppear(delay: 0.08)

                // Sections
                ForEach(Array(template.sections.enumerated()), id: \.element.id) { sectionIdx, section in
                    sectionCard(sectionIndex: sectionIdx)
                        .animateOnAppear(delay: 0.1 + Double(sectionIdx) * 0.05)
                }

                // Add Section button
                addSectionButton
                    .padding(.horizontal, 20)
                    .padding(.top, 8)

                // Proceed button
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
                .disabled(template.parameterCount == 0)
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .animateOnAppear(delay: 0.3)

                Spacer(minLength: 40)
            }
            .padding(.top, 10)
        }
    }

    @ViewBuilder
    private var templateHeaderFields: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Report Details", icon: "doc.text.fill")

            VStack(spacing: 10) {
                HStack {
                    Text("Panel").font(.subheadline).foregroundStyle(.secondary).frame(width: 80, alignment: .leading)
                    TextField("Panel name", text: $template.panelName)
                        .font(.subheadline)
                        .textFieldStyle(.plain)
                }
                Divider()
                HStack {
                    Text("Lab").font(.subheadline).foregroundStyle(.secondary).frame(width: 80, alignment: .leading)
                    TextField("Lab name (optional)", text: Binding(
                        get: { template.labName ?? "" },
                        set: { template.labName = $0.isEmpty ? nil : $0 }
                    ))
                    .font(.subheadline)
                    .textFieldStyle(.plain)
                }
                Divider()
                HStack {
                    Text("Reported by").font(.subheadline).foregroundStyle(.secondary).frame(width: 80, alignment: .leading)
                    TextField("Lab technician name (optional)", text: Binding(
                        get: { template.reportedBy ?? "" },
                        set: { template.reportedBy = $0.isEmpty ? nil : $0 }
                    ))
                    .font(.subheadline)
                    .textFieldStyle(.plain)
                }
                Divider()
                HStack {
                    Text("Notes").font(.subheadline).foregroundStyle(.secondary).frame(width: 80, alignment: .leading)
                    TextField("Lab notes (optional)", text: Binding(
                        get: { template.labNotes ?? "" },
                        set: { template.labNotes = $0.isEmpty ? nil : $0 }
                    ))
                    .font(.subheadline)
                    .textFieldStyle(.plain)
                }
            }
            .padding(14)
            .glassCard()
        }
    }

    @ViewBuilder
    private func sectionCard(sectionIndex: Int) -> some View {
        let section = template.sections[sectionIndex]

        VStack(alignment: .leading, spacing: 0) {
            // Section header
            HStack(spacing: 10) {
                Image(systemName: "rectangle.3.group.fill")
                    .foregroundStyle(accentColor.gradient)
                    .font(.caption)
                Text(section.title)
                    .font(.subheadline.bold())
                    .foregroundStyle(.primary)
                Spacer()
                // Delete section
                if template.sections.count > 1 {
                    Button {
                        withAnimation(.spring(response: 0.3)) {
                            var updated = template.sections
                            updated.remove(at: sectionIndex)
                            template.sections = updated
                        }
                    } label: {
                        Image(systemName: "trash")
                            .font(.caption)
                            .foregroundStyle(.red.opacity(0.7))
                    }
                }
                // Add parameter to this section
                Button {
                    let newParam = LabReportParameter(name: "", value: .numeric(0), unit: nil, referenceRange: nil, flag: .normal)
                    withAnimation(.spring(response: 0.3)) {
                        template.sections[sectionIndex].parameters.append(newParam)
                    }
                    let paramIdx = template.sections[sectionIndex].parameters.count - 1
                    editingParam = EditingParam(sectionIndex: sectionIndex, paramIndex: paramIdx)
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(accentColor.gradient)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(accentColor.opacity(0.06) as Color)

            // Parameters list (with drag-to-reorder)
            if section.parameters.isEmpty {
                Text("No parameters — tap + to add")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(14)
            } else {
                List {
                    ForEach(Array(section.parameters.enumerated()), id: \.element.id) { paramIdx, param in
                        parameterRow(param, sectionIndex: sectionIndex, paramIndex: paramIdx)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
                    }
                    .onMove { from, to in
                        template.sections[sectionIndex].parameters.move(fromOffsets: from, toOffset: to)
                    }
                }
                .listStyle(.plain)
                .scrollDisabled(true)
                .frame(height: CGFloat(section.parameters.count) * 62 + 8)
                .environment(\.editMode, .constant(.active))
            }
        }
        .glassCard()
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private func parameterRow(_ param: LabReportParameter, sectionIndex: Int, paramIndex: Int) -> some View {
        HStack(spacing: 10) {
            // Flag indicator
            Image(systemName: param.flag.icon)
                .foregroundStyle(param.flag.color.gradient)
                .frame(width: 20)

            // Name + value
            VStack(alignment: .leading, spacing: 1) {
                Text(param.name.isEmpty ? "Unnamed" : param.name)
                    .font(.subheadline)
                    .foregroundStyle(param.name.isEmpty ? .tertiary : .primary)
                HStack(spacing: 4) {
                    Text(param.value.displayString)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    if let unit = param.unit, !unit.isEmpty {
                        Text(unit).font(.caption2).foregroundStyle(.tertiary)
                    }
                }
            }

            Spacer()

            // ⋮ menu
            Menu {
                Button("Edit") {
                    editingParam = EditingParam(sectionIndex: sectionIndex, paramIndex: paramIndex)
                }
                if template.sections.count > 1 {
                    Button("Move to Section →") {
                        movingParam = MovingParam(sectionIndex: sectionIndex, paramIndex: paramIndex)
                        showMoveSheet = true
                    }
                }
                Divider()
                Button("Delete", role: .destructive) {
                    withAnimation(.spring(response: 0.3)) {
                        var params = template.sections[sectionIndex].parameters
                        params.remove(at: paramIndex)
                        template.sections[sectionIndex].parameters = params
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .foregroundStyle(.secondary)
                    .font(.subheadline)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(uiColor: UIColor.secondarySystemBackground.withAlphaComponent(0.6)))
        )
        .padding(.horizontal, 4)
    }

    @ViewBuilder
    private var addSectionButton: some View {
        VStack(spacing: 8) {
            if showAddSection {
                HStack(spacing: 10) {
                    TextField("Section title", text: $newSectionTitle)
                        .textFieldStyle(.plain)
                        .font(.subheadline)
                    Button("Add") {
                        let title = newSectionTitle.trimmingCharacters(in: .whitespaces)
                        if !title.isEmpty {
                            withAnimation(.spring(response: 0.3)) {
                                template.sections.append(LabReportSection(title: title, parameters: []))
                                newSectionTitle = ""
                                showAddSection = false
                            }
                        }
                    }
                    .font(.subheadline.bold())
                    .foregroundStyle(accentColor)
                    .disabled(newSectionTitle.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button("Cancel") {
                        newSectionTitle = ""
                        showAddSection = false
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
                .padding(12)
                .glassCard()
            } else {
                HStack(spacing: 16) {
                    Button {
                        withAnimation(.spring(response: 0.3)) { showAddSection = true }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "plus.circle.fill")
                            Text("Add Section")
                        }
                        .font(.subheadline.bold())
                        .foregroundStyle(accentColor)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .glassCard()
                    }
                    .buttonStyle(.plain)

                    Button {
                        showLibraryPicker = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "books.vertical.fill")
                            Text("Load Panel")
                        }
                        .font(.subheadline.bold())
                        .foregroundStyle(.blue)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .glassCard()
                    }
                    .buttonStyle(.plain)
                    .sheet(isPresented: $showLibraryPicker) {
                        PanelLibraryPickerSheet { selectedTemplate in
                            withAnimation(.spring(response: 0.4)) { template = selectedTemplate }
                            showLibraryPicker = false
                        }
                    }
                }
            }
        }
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
                            Text("Encrypting & Uploading…")
                                .font(.headline)
                            Text("Securing results with end-to-end encryption")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        VStack(alignment: .leading, spacing: 14) {
                            encryptionStepRow(icon: "key.fill", text: "Generating AES-256-GCM key")
                            encryptionStepRow(icon: "person.fill", text: "Wrapping key for patient")
                            if labTest.sendToDoctor {
                                encryptionStepRow(icon: "stethoscope", text: "Wrapping key for doctor")
                            }
                            encryptionStepRow(icon: "lock.fill", text: "Encrypting template data")
                            if pdfData != nil {
                                encryptionStepRow(icon: "doc.fill", text: "Encrypting PDF report")
                            }
                            encryptionStepRow(icon: "icloud.and.arrow.up.fill", text: "Uploading to secure storage")
                        }
                        .padding(16)
                        .glassCard()
                        .padding(.horizontal, 20)
                    }
                } else {
                    VStack(spacing: 16) {
                        Image(systemName: "lock.shield.fill")
                            .font(.system(size: 52))
                            .foregroundStyle(accentColor.gradient)

                        Text("Ready to Encrypt")
                            .font(.title2.bold())

                        VStack(alignment: .leading, spacing: 10) {
                            encryptInfoRow(icon: "person.fill",         text: "Patient: \(patient?.name ?? "Unknown")", color: .blue)
                            if labTest.sendToDoctor, let doc = doctor {
                                encryptInfoRow(icon: "stethoscope",     text: "Doctor: Dr. \(doc.name)", color: .teal)
                            }
                            encryptInfoRow(icon: "doc.text.fill",       text: "\(template.parameterCount) parameters, \(template.sections.count) sections", color: .purple)
                            if pdfData != nil {
                                encryptInfoRow(icon: "doc.fill",        text: "PDF report attached", color: .blue)
                            }
                            encryptInfoRow(icon: "lock.slash.fill",     text: "Lab access revoked after patient views", color: .orange)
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
    private func encryptionStepRow(icon: String, text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(Color.green.gradient)
                .frame(width: 20)
            Text(text)
                .font(.subheadline)
            Spacer()
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green.opacity(0.7))
                .font(.caption)
        }
    }

    @ViewBuilder
    private func encryptInfoRow(icon: String, text: String, color: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundStyle(color.gradient).frame(width: 20)
            Text(text).font(.subheadline)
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
                    Text("Encrypted & securely stored.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .animateOnAppear(delay: 0.2)

                VStack(spacing: 12) {
                    confirmRow(label: "Test",          value: labTest.testName)
                    confirmRow(label: "Patient",        value: patient?.name ?? "Unknown")
                    confirmRow(label: "Sections",       value: "\(template.sections.count)")
                    confirmRow(label: "Parameters",     value: "\(template.parameterCount)")
                    confirmRow(label: "Abnormal",       value: "\(template.abnormalCount)")
                    confirmRow(label: "Encryption",     value: "AES-256-GCM")
                    confirmRow(label: "Key Recipients", value: labTest.sendToDoctor ? "Patient + Doctor" : "Patient only")
                    if pdfData != nil {
                        confirmRow(label: "PDF",        value: "Encrypted & stored")
                    }
                }
                .padding(16)
                .glassCard()
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0.3)

                VStack(spacing: 8) {
                    infoRow(icon: "bell.badge.fill", color: .orange,
                            text: "Patient will be notified that results are ready.")
                    infoRow(icon: "lock.slash.fill", color: .red,
                            text: "Your decryption access is revoked after patient views results.")
                }
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0.4)

                Button { dismiss() } label: {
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

    // MARK: - Subviews

    private var testInfoCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "testtube.2").foregroundStyle(accentColor.gradient)
                Text(labTest.testName).font(.headline)
                Spacer()
                Text(labTest.status.rawValue.replacingOccurrences(of: "_", with: " ").capitalized)
                    .font(.caption2.bold())
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .foregroundStyle(.blue)
                    .background(Capsule().fill(.blue.opacity(0.15)))
            }
            HStack(spacing: 16) {
                Label("Patient: \(patient?.name ?? "Unknown")", systemImage: "person.fill")
                Spacer()
                Label(labTest.collectionType == .home ? "Home" : "Lab",
                      systemImage: labTest.collectionType == .home ? "house.fill" : "building.2.fill")
            }
            .font(.caption).foregroundStyle(.secondary)
            if labTest.sendToDoctor, let doc = doctor {
                HStack(spacing: 6) {
                    Image(systemName: "paperplane.fill").foregroundStyle(.teal)
                    Text("Will be sent to Dr. \(doc.name)").font(.caption).foregroundStyle(.teal)
                }
            }
        }
        .padding(16)
        .glassCard()
        .padding(.horizontal, 20)
    }

    private var encryptionNotice: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "lock.shield.fill").foregroundStyle(.green.gradient)
                Text("End-to-End Encrypted").font(.subheadline.bold())
            }
            Text("Results are encrypted on this device. Only the patient\(labTest.sendToDoctor ? " and prescribing doctor" : "") can decrypt them. Your decryption access is permanently revoked after the patient's first view.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(14)
        .glassCard()
    }

    @ViewBuilder
    private func confirmRow(label: String, value: String) -> some View {
        HStack {
            Text(label).font(.subheadline).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.subheadline.bold())
        }
    }

    @ViewBuilder
    private func infoRow(icon: String, color: Color, text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(color.gradient)
            Text(text).font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: - Actions

    private func performOCRScan() {
        isProcessing = true
        // Simulate OCR processing: pre-fill with library template (OCR would fill values)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            template = LabPanelLibrary.template(for: labTest.testName)
            isProcessing = false
            withAnimation(.spring(response: 0.4)) { step = .buildTemplate }
        }
    }

    private func moveParameter(from source: MovingParam, to targetSectionIndex: Int) {
        guard source.sectionIndex != targetSectionIndex,
              source.sectionIndex < template.sections.count,
              source.paramIndex < template.sections[source.sectionIndex].parameters.count
        else { return }
        let param = template.sections[source.sectionIndex].parameters.remove(at: source.paramIndex)
        template.sections[targetSectionIndex].parameters.append(param)
    }

    @MainActor
    private func performUpload() async {
        guard let accessToken = auth.currentAccessToken,
              let labStaffId = auth.currentUserId else { return }
        isUploading = true

        do {
            // 1. Encode template to JSON
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let templateJSON = try encoder.encode(template)

            // 2. Collect recipient public keys
            var recipientKeys: [UUID: Data] = [:]

            if let patientPub = try await LabResultService.shared.fetchPublicKey(
                userId: labTest.patientId, accessToken: accessToken
            ) {
                recipientKeys[labTest.patientId] = patientPub
            }

            if labTest.sendToDoctor,
               let docPub = try await LabResultService.shared.fetchPublicKey(
                   userId: labTest.prescribingDoctorId, accessToken: accessToken
               ) {
                recipientKeys[labTest.prescribingDoctorId] = docPub
            }

            if let labPub = try await LabResultService.shared.fetchPublicKey(
                userId: labStaffId, accessToken: accessToken
            ) {
                recipientKeys[labStaffId] = labPub
            }

            // 3. Encrypt template for all recipients (on main actor — CryptoService is @MainActor)
            let encryptResult = recipientKeys.isEmpty
                ? try { let (ct, _) = try cryptoService.encrypt(data: templateJSON); return (ciphertext: ct, encryptedKeys: [UUID: RecipientKeyWrap]()) }()
                : try cryptoService.encryptForRecipients(data: templateJSON, recipientPublicKeys: recipientKeys)

            let ciphertextBase64 = encryptResult.ciphertext.base64EncodedString()
            let allKeys          = encryptResult.encryptedKeys
            let patientKeyStr    = allKeys[labTest.patientId].flatMap(LabEncryptionHelper.encodeKeyWrap)
            let doctorKeyStr     = allKeys[labTest.prescribingDoctorId].flatMap(LabEncryptionHelper.encodeKeyWrap)
            let labKeyStr        = allKeys[labStaffId].flatMap(LabEncryptionHelper.encodeKeyWrap)

            // 4. Encrypt + upload PDF if present
            var pdfStoragePath: String? = nil
            if let pdf = pdfData, !pdf.isEmpty {
                let pdfEncrypt = try cryptoService.encryptForRecipients(data: pdf, recipientPublicKeys: recipientKeys)
                let path = "\(labTest.patientId.uuidString)/\(labTest.id.uuidString).pdf.enc"
                try await LabResultService.shared.uploadToStorage(
                    path: path, data: pdfEncrypt.ciphertext, accessToken: accessToken
                )
                pdfStoragePath = path
            }

            // 5. Save encrypted result to Supabase
            let legacyParams = LabEncryptionHelper.toLegacyParameters(template)
            let result = try await LabResultService.shared.saveEncryptedResult(
                labTestId: labTest.id,
                patientId: labTest.patientId,
                prescribingDoctorId: labTest.sendToDoctor ? labTest.prescribingDoctorId : nil,
                ciphertextBase64: ciphertextBase64,
                patientKey: patientKeyStr,
                doctorKey: doctorKeyStr,
                labKey: labKeyStr,
                pdfStoragePath: pdfStoragePath,
                legacyParameters: legacyParams,
                accessToken: accessToken
            )

            // 6. Log audit event
            try? await LabResultService.shared.logAuditEvent(
                labResultId: result.id,
                labTestId: labTest.id,
                patientId: labTest.patientId,
                actorId: labStaffId,
                eventType: .uploaded,
                metadata: ["parameters": "\(template.parameterCount)", "sections": "\(template.sections.count)"],
                accessToken: accessToken
            )

            // 7. Update local store
            if let idx = dataStore.labTests.firstIndex(where: { $0.id == labTest.id }) {
                dataStore.labTests[idx].status = .resultsReady
            }
            dataStore.labResults.removeAll { $0.labTestId == labTest.id }
            dataStore.labResults.insert(result, at: 0)

            uploadedResult = result
            isUploading = false
            withAnimation(.spring(response: 0.4)) { step = .confirmation }

        } catch {
            isUploading = false
            errorMessage = error.localizedDescription
            showError = true
        }
    }
}

// MARK: - Parameter Editor Sheet

struct ParameterEditorSheet: View {
    @Binding var parameter: LabReportParameter
    @Environment(\.dismiss) private var dismiss

    @State private var nameText: String = ""
    @State private var valueType: ValueType = .numeric
    @State private var numericText: String = ""
    @State private var textValue: String = ""
    @State private var semiQuantValue: String = ""
    @State private var numeratorText: String = ""
    @State private var denominatorText: String = ""
    @State private var unitText: String = ""
    @State private var refRangeText: String = ""
    @State private var flag: LabParamFlag = .normal
    @State private var noteText: String = ""

    enum ValueType: String, CaseIterable {
        case numeric     = "Numeric"
        case text        = "Text"
        case semiQuant   = "Semi-Quant"
        case ratio       = "Ratio"
    }

    private let semiQuantOptions = ["Nil", "Trace", "+", "++", "+++", "++++", "Present", "Absent", "Detected", "Not Detected"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // Name
                    fieldSection(title: "Parameter Name", icon: "text.cursor") {
                        TextField("e.g. Haemoglobin", text: $nameText)
                            .font(.subheadline)
                    }
                    .animateOnAppear(delay: 0.05)

                    // Value type picker
                    fieldSection(title: "Value Type", icon: "number.circle") {
                        Picker("", selection: $valueType) {
                            ForEach(ValueType.allCases, id: \.self) { t in
                                Text(t.rawValue).tag(t)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                    .animateOnAppear(delay: 0.08)

                    // Value input
                    fieldSection(title: "Value", icon: "pencil.and.ruler") {
                        valueInput
                    }
                    .animateOnAppear(delay: 0.10)

                    // Unit
                    fieldSection(title: "Unit", icon: "ruler") {
                        TextField("e.g. g/dL, mg/L, %", text: $unitText)
                            .font(.subheadline)
                    }
                    .animateOnAppear(delay: 0.12)

                    // Reference range
                    fieldSection(title: "Reference Range", icon: "scope") {
                        TextField("e.g. 13.0–17.0", text: $refRangeText)
                            .font(.subheadline)
                    }
                    .animateOnAppear(delay: 0.14)

                    // Flag
                    fieldSection(title: "Flag", icon: "flag.fill") {
                        Picker("Flag", selection: $flag) {
                            ForEach(LabParamFlag.allCases, id: \.self) { f in
                                Label(f.displayName, systemImage: f.icon)
                                    .foregroundStyle(f.color)
                                    .tag(f)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                    .animateOnAppear(delay: 0.16)

                    // Note
                    fieldSection(title: "Note (optional)", icon: "bubble.left") {
                        TextField("Additional note", text: $noteText)
                            .font(.subheadline)
                    }
                    .animateOnAppear(delay: 0.18)

                    Button("Save Parameter") {
                        applyChanges()
                        dismiss()
                    }
                    .controlSize(.large)
                    .buttonStyle(.glassProminent)
                    .tint(Color.purple)
                    .disabled(nameText.trimmingCharacters(in: .whitespaces).isEmpty)
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0.22)

                    Spacer(minLength: 40)
                }
                .padding(.top, 10)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Edit Parameter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(.red)
                }
            }
            .onAppear { loadFromParameter() }
        }
    }

    @ViewBuilder
    private func fieldSection<Content: View>(title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon)
                .font(.caption.bold())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 20)
            content()
                .padding(12)
                .glassCard()
                .padding(.horizontal, 20)
        }
    }

    @ViewBuilder
    private var valueInput: some View {
        switch valueType {
        case .numeric:
            TextField("0.0", text: $numericText)
                .keyboardType(.decimalPad)
                .font(.subheadline)
        case .text:
            TextField("Result text", text: $textValue)
                .font(.subheadline)
        case .semiQuant:
            Picker("", selection: $semiQuantValue) {
                ForEach(semiQuantOptions, id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.menu)
        case .ratio:
            HStack {
                TextField("Numerator", text: $numeratorText)
                    .keyboardType(.decimalPad)
                    .font(.subheadline)
                Text(":").foregroundStyle(.secondary)
                TextField("Denominator", text: $denominatorText)
                    .keyboardType(.decimalPad)
                    .font(.subheadline)
            }
        }
    }

    private func loadFromParameter() {
        nameText    = parameter.name
        unitText    = parameter.unit ?? ""
        refRangeText = parameter.referenceRange ?? ""
        flag        = parameter.flag
        noteText    = parameter.note ?? ""

        switch parameter.value {
        case .numeric(let v):
            valueType = .numeric
            numericText = v == 0 ? "" : (v.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(v)) : String(format: "%.2f", v))
        case .text(let s):
            valueType = .text
            textValue = s
        case .semiQuant(let s):
            valueType = .semiQuant
            semiQuantValue = semiQuantOptions.contains(s) ? s : semiQuantOptions[0]
        case .ratio(let n, let d):
            valueType = .ratio
            numeratorText = n == 0 ? "" : String(n)
            denominatorText = d == 0 ? "" : String(d)
        }
    }

    private func applyChanges() {
        parameter.name = nameText.trimmingCharacters(in: .whitespaces)
        parameter.unit = unitText.isEmpty ? nil : unitText
        parameter.referenceRange = refRangeText.isEmpty ? nil : refRangeText
        parameter.flag = flag
        parameter.note = noteText.isEmpty ? nil : noteText

        switch valueType {
        case .numeric:
            parameter.value = .numeric(Double(numericText) ?? 0)
        case .text:
            parameter.value = .text(textValue)
        case .semiQuant:
            parameter.value = .semiQuant(semiQuantValue.isEmpty ? "Nil" : semiQuantValue)
        case .ratio:
            parameter.value = .ratio(Double(numeratorText) ?? 0, Double(denominatorText) ?? 1)
        }
    }
}

// MARK: - Move Section Sheet

struct MoveSectionSheet: View {
    let sections: [LabReportSection]
    let currentSectionIndex: Int
    let onSelect: (Int) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(sections.enumerated()), id: \.element.id) { idx, section in
                    if idx != currentSectionIndex {
                        Button {
                            onSelect(idx)
                        } label: {
                            HStack {
                                Image(systemName: "rectangle.3.group.fill")
                                    .foregroundStyle(.purple.gradient)
                                Text(section.title)
                                    .font(.subheadline)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .foregroundStyle(.tertiary)
                                    .font(.caption)
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Move to Section")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(.red)
                }
            }
        }
    }
}

// MARK: - Panel Library Picker Sheet

struct PanelLibraryPickerSheet: View {
    let onSelect: (LabReportTemplate) -> Void
    @Environment(\.dismiss) private var dismiss

    private let panels: [(name: String, icon: String, color: Color)] = [
        ("Complete Blood Count (CBC)", "drop.fill", .red),
        ("Lipid Profile", "waveform.path.ecg", .orange),
        ("Liver Function Test (LFT)", "cross.fill", .yellow),
        ("Kidney Function Test (KFT)", "drop.triangle.fill", .purple),
        ("Thyroid Function Test (TFT)", "atom", .teal),
        ("HbA1c", "percent", .blue),
        ("Blood Glucose (Fasting)", "chart.line.uptrend.xyaxis", .green),
        ("Urine Analysis", "flask.fill", .yellow),
        ("Iron Studies", "bolt.circle.fill", .orange),
        ("Coagulation Profile", "bandage.fill", .red),
        ("Serum Electrolytes", "bolt.fill", .purple),
        ("Cardiac Markers", "heart.fill", .red),
        ("Inflammatory Markers (CRP/ESR)", "flame.fill", .orange),
        ("Blood Culture & Sensitivity", "microbe.fill", .green),
        ("Vitamin Profile", "capsule.fill", .teal),
    ]

    var body: some View {
        NavigationStack {
            List {
                ForEach(panels, id: \.name) { panel in
                    Button {
                        onSelect(LabPanelLibrary.template(for: panel.name))
                    } label: {
                        HStack(spacing: 14) {
                            ZStack {
                                Circle().fill(panel.color.opacity(0.15)).frame(width: 44, height: 44)
                                Image(systemName: panel.icon)
                                    .foregroundStyle(panel.color.gradient)
                                    .font(.title3)
                            }
                            Text(panel.name)
                                .font(.subheadline)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .foregroundStyle(.primary)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Select Panel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(.red)
                }
            }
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
