//
//  LabResultUploadView.swift
//  HMS_Team7
//
//  2-screen lab result entry:
//   Screen 1 — Fill Results: template loads immediately; toolbar has "Scan with AI" + Import.
//   Screen 2 — Review & Upload: abnormal summary, silent encryption, upload CTA.
//  E2EE: AES-256-GCM + ECDH per-recipient key wrapping.
//  Smart auto-flagging: local deterministic math + clinical critical-value thresholds.
//  Draft auto-save: persisted to UserDefaults, resumed on next open (expires after 24 h).
//

import SwiftUI
import VisionKit
import UniformTypeIdentifiers
import PDFKit
import QuickLook

// MARK: - Draft persistence

private struct LabResultDraft: Codable {
    var template: LabReportTemplate
    var savedAt: Date

    var isExpired: Bool { Date().timeIntervalSince(savedAt) > 86_400 }

    private static func key(for testId: UUID) -> String { "lab_draft_\(testId.uuidString)" }

    static func load(for testId: UUID) -> LabResultDraft? {
        guard let data = UserDefaults.standard.data(forKey: key(for: testId)),
              let draft = try? JSONDecoder().decode(LabResultDraft.self, from: data),
              !draft.isExpired else { return nil }
        return draft
    }

    static func save(_ draft: LabResultDraft, for testId: UUID) {
        let data = try? JSONEncoder().encode(draft)
        UserDefaults.standard.set(data, forKey: key(for: testId))
    }

    static func clear(for testId: UUID) {
        UserDefaults.standard.removeObject(forKey: key(for: testId))
    }
}

// MARK: - Screen 1: Fill Results

struct LabResultUploadView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var cryptoService: CryptoService
    @Environment(\.dismiss) private var dismiss

    let labTest: HMSLabTest
    let isImagingTest: Bool

    @State private var template: LabReportTemplate
    @State private var ocrFilledIds: Set<UUID> = []
    @State private var isGeminiProcessing = false
    @State private var geminiError: String?
    @State private var showGeminiError = false
    @State private var showDraftBanner = false
    @State private var showReview = false

    // Scan / Camera
    @State private var showDocumentScanner = false
    @State private var showCamera = false
    @State private var showImagePicker = false
    @State private var scannedImage: UIImage?

    // PDF
    @State private var pdfData: Data?
    @State private var showDocumentPicker = false

    // Template editing
    @State private var showAddSectionPopover = false
    @State private var showCustomSectionAlert = false
    @State private var newSectionTitle = ""
    @State private var renamingSectionIndex: Int?
    @State private var renameSectionTitle = ""
    @State private var editingParam: EditingParam?
    @State private var movingParam: MovingParam?
    @State private var showMoveSheet = false
    @FocusState private var focusedParamId: UUID?

    // Draft save debounce
    @State private var draftSaveTask: Task<Void, Never>?

    private let accentColor: Color = .teal

    struct EditingParam: Identifiable {
        let id = UUID()
        var sectionIndex: Int
        var paramIndex: Int
    }

    struct MovingParam {
        var sectionIndex: Int
        var paramIndex: Int
    }

    private var patient: HMSPatient? { dataStore.patient(for: labTest.patientId) }

    /// Sections from the original test template that have been removed from the current template.
    private var deletedTemplateSections: [LabReportSection] {
        let original = LabPanelLibrary.template(for: labTest.testName)
        let currentTitles = Set(template.sections.map { $0.title.lowercased() })
        return original.sections.filter { !currentTitles.contains($0.title.lowercased()) }
    }

    init(labTest: HMSLabTest) {
        self.labTest = labTest
        self.isImagingTest = LabPanelLibrary.isImaging(labTest.testName)
        if let draft = LabResultDraft.load(for: labTest.id) {
            _template = State(initialValue: draft.template)
            _showDraftBanner = State(initialValue: true)
        } else {
            _template = State(initialValue: LabPanelLibrary.template(for: labTest.testName))
        }
    }

    var body: some View {
        if isImagingTest {
            ImagingResultUploadView(labTest: labTest)
        } else {
            parameterBody
        }
    }

    private var parameterBody: some View {
        NavigationStack {
            mainContent
                .navigationTitle("Fill Results")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbarContent }
                .navigationDestination(isPresented: $showReview) {
                    LabResultReviewView(
                        template: $template,
                        labTest: labTest,
                        pdfData: pdfData,
                        onUploaded: {
                            LabResultDraft.clear(for: labTest.id)
                            dismiss()
                        }
                    )
                }
                .alert("Scan Error", isPresented: $showGeminiError) {
                    Button("OK") {}
                } message: {
                    Text(geminiError ?? "Could not extract values from image.")
                }
                .alert("Rename Section", isPresented: Binding(
                    get: { renamingSectionIndex != nil },
                    set: { if !$0 { renamingSectionIndex = nil } }
                )) {
                    TextField("Section title", text: $renameSectionTitle)
                    Button("Rename") {
                        if let idx = renamingSectionIndex {
                            let title = renameSectionTitle.trimmingCharacters(in: .whitespaces)
                            if !title.isEmpty { template.sections[idx].title = title }
                        }
                        renamingSectionIndex = nil
                    }
                    Button("Cancel", role: .cancel) { renamingSectionIndex = nil }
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
                    allowedContentTypes: [.pdf, .image],
                    allowsMultipleSelection: false
                ) { result in
                    guard case .success(let urls) = result, let url = urls.first else { return }
                    _ = url.startAccessingSecurityScopedResource()
                    defer { url.stopAccessingSecurityScopedResource() }
                    guard let data = try? Data(contentsOf: url) else { return }
                    if url.pathExtension.lowercased() == "pdf" {
                        pdfData = data
                        // Render all pages → Gemini for template fill
                        let pages = pdfPageImages(from: data)
                        if pages.count == 1 {
                            scannedImage = pages.first
                        } else if !pages.isEmpty {
                            Task { await processWithGeminiMultiPage(pages) }
                        }
                    } else if let img = UIImage(data: data) {
                        scannedImage = img
                    }
                }
                .fullScreenCover(isPresented: $showDocumentScanner) {
                    DocumentScannerView(scannedImage: $scannedImage)
                }
                .fullScreenCover(isPresented: $showCamera) {
                    ImagePickerView(image: $scannedImage, sourceType: .camera)
                }
                .sheet(isPresented: $showImagePicker) {
                    ImagePickerView(image: $scannedImage, sourceType: .photoLibrary)
                }
                .onChange(of: scannedImage) { _, newImage in
                    guard let image = newImage else { return }
                    Task { await processWithGemini(image) }
                }
                .onChange(of: template) { _, _ in
                    scheduleDraftSave()
                }
        }
    }

    // MARK: - Main layout

    private var mainContent: some View {
        ZStack {
            RadialGradient(
                colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                center: .top, startRadius: 10, endRadius: 1000
            )
            .ignoresSafeArea()
            scrollContent
        }
    }

    private var scrollContent: some View {
        ScrollView {
            VStack(spacing: 0) {
                if showDraftBanner {
                    draftBanner
                        .padding(.horizontal, 20)
                        .padding(.top, 12)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                if isGeminiProcessing {
                    geminiLoadingRow
                        .padding(.horizontal, 20)
                        .padding(.top, 12)
                        .transition(.opacity)
                }
                templateHeaderFields
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                    .padding(.bottom, 16)
                    .animateOnAppear(delay: 0.05)
                statsStrip
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
                    .animateOnAppear(delay: 0.08)
                ForEach(Array(template.sections.enumerated()), id: \.element.id) { sIdx, _ in
                    sectionCard(sectionIndex: sIdx)
                        .animateOnAppear(delay: 0.1 + Double(sIdx) * 0.05)
                }
                Spacer(minLength: 24)
            }
            .padding(.top, 4)
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        // Top bar — Close left, combined scan/import menu right
        ToolbarItem(placement: .cancellationAction) {
            Button("Close") {
                saveDraft()
                dismiss()
            }
            .foregroundStyle(.red)
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                showAddSectionPopover = true
            } label: {
                Image(systemName: "rectangle.stack.badge.plus")
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(accentColor.gradient)
            }
            .popover(isPresented: $showAddSectionPopover) {
                addSectionPopover
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button {
                    if VNDocumentCameraViewController.isSupported {
                        showDocumentScanner = true
                    } else {
                        showCamera = true
                    }
                } label: {
                    Label("Scan with AI", systemImage: "wand.and.stars")
                }
                Button {
                    showImagePicker = true
                } label: {
                    Label("Photo Library", systemImage: "photo.on.rectangle")
                }
                Button {
                    showDocumentPicker = true
                } label: {
                    Label("Import PDF or Image", systemImage: "square.and.arrow.down")
                }
            } label: {
                Image(systemName: "doc.viewfinder")
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(accentColor.gradient)
            }
            .disabled(isGeminiProcessing)
        }

        // Bottom bar — review right
        ToolbarItemGroup(placement: .bottomBar) {
            Spacer()

            Button {
                showReview = true
            } label: {
                Text("Review")
                    .font(.body.bold())
            }
            .tint(accentColor)
            .disabled(template.parameterCount == 0)
        }
    }

    // MARK: - Draft banner

    private var draftBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "clock.arrow.circlepath")
                .foregroundStyle(accentColor.gradient)
            Text("Resuming saved draft")
                .font(.subheadline.bold())
            Spacer()
            Button {
                withAnimation(.spring(response: 0.3)) {
                    showDraftBanner = false
                    template = LabPanelLibrary.template(for: labTest.testName)
                    LabResultDraft.clear(for: labTest.id)
                }
            } label: {
                Text("Start Fresh")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .glassCard()
    }

    // MARK: - Gemini loading row

    private var geminiLoadingRow: some View {
        HStack(spacing: 10) {
            ProgressView().tint(accentColor)
            Text("AI extracting values…")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(12)
        .glassCard()
    }

    // MARK: - Add section popover

    private var addSectionPopover: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Add Section")
                .font(.headline)
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 8)

            Divider()

            if !deletedTemplateSections.isEmpty {
                Text("RESTORE FROM TEMPLATE")
                    .font(.caption2.bold())
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 4)

                ForEach(deletedTemplateSections, id: \.id) { section in
                    Button {
                        withAnimation(.spring(response: 0.3)) {
                            template.sections.append(section)
                        }
                        showAddSectionPopover = false
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "arrow.uturn.backward.circle.fill")
                                .foregroundStyle(accentColor.gradient)
                                .frame(width: 20)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(section.title).font(.subheadline)
                                Text("\(section.parameters.count) params")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                Divider().padding(.top, 4)
            }

            Text("CUSTOM")
                .font(.caption2.bold())
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 4)

            HStack(spacing: 8) {
                TextField("Section title", text: $newSectionTitle)
                    .font(.subheadline)
                    .padding(.vertical, 8)
                    .padding(.horizontal, 14)
                    .background(Color(.tertiarySystemFill), in: Capsule())

                Button {
                    let title = newSectionTitle.trimmingCharacters(in: .whitespaces)
                    guard !title.isEmpty else { return }
                    withAnimation(.spring(response: 0.3)) {
                        template.sections.append(LabReportSection(title: title, parameters: []))
                    }
                    newSectionTitle = ""
                    showAddSectionPopover = false
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3)
                        .foregroundStyle(newSectionTitle.trimmingCharacters(in: .whitespaces).isEmpty ? Color.secondary : accentColor)
                }
                .disabled(newSectionTitle.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 14)
        }
        .frame(minWidth: 260)
        .presentationCompactAdaptation(.none)
    }

    // MARK: - Stats strip

    private var statsStrip: some View {
        HStack(spacing: 12) {
            let abnormal = template.abnormalCount
            let total = template.parameterCount
            Label("\(total) params", systemImage: "list.number")
                .font(.caption.bold())
                .foregroundStyle(.secondary)
            if abnormal > 0 {
                Label("\(abnormal) abnormal", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.bold())
                    .foregroundStyle(.orange)
            }
            Spacer()
            if pdfData != nil {
                Label("PDF attached", systemImage: "doc.fill")
                    .font(.caption.bold())
                    .foregroundStyle(.blue)
            }
        }
    }

    // MARK: - Floating Review button

    // MARK: - Template header

    @ViewBuilder
    private var templateHeaderFields: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Report Details", icon: "doc.text.fill")
            VStack(spacing: 10) {
                reportDetailRow("Panel", text: $template.panelName, placeholder: "Panel name")
                Divider()
                reportDetailOptionalRow("Lab", binding: optionalBinding(\.labName), placeholder: "Lab / hospital name")
                Divider()
                reportDetailOptionalRow("Lab No.", binding: optionalBinding(\.labNumber), placeholder: "Accession / sample ID")
                Divider()
                reportDetailOptionalRow("Department", binding: optionalBinding(\.department), placeholder: "e.g. Haematology")
                Divider()
                reportDetailOptionalRow("Technician", binding: optionalBinding(\.reportedBy), placeholder: "Lab technician name")
                Divider()
                reportDetailOptionalRow("Verified By", binding: optionalBinding(\.verifiedBy), placeholder: "Checking doctor")
                Divider()
                reportDetailOptionalRow("Pathologist", binding: optionalBinding(\.pathologist), placeholder: "Signing pathologist")
                Divider()
                reportDetailOptionalRow("Notes", binding: optionalBinding(\.labNotes), placeholder: "Lab notes")
            }
            .padding(14)
            .glassCard()
        }
    }

    private func reportDetailRow(_ label: String, text: Binding<String>, placeholder: String) -> some View {
        HStack {
            Text(label).font(.subheadline).foregroundStyle(.secondary).frame(width: 90, alignment: .leading)
            TextField(placeholder, text: text)
                .font(.subheadline).textFieldStyle(.plain)
        }
    }

    private func reportDetailOptionalRow(_ label: String, binding: Binding<String>, placeholder: String) -> some View {
        HStack {
            Text(label).font(.subheadline).foregroundStyle(.secondary).frame(width: 90, alignment: .leading)
            TextField(placeholder, text: binding)
                .font(.subheadline).textFieldStyle(.plain)
        }
    }

    /// Creates a Binding<String> for an optional String property on the template.
    private func optionalBinding(_ keyPath: WritableKeyPath<LabReportTemplate, String?>) -> Binding<String> {
        Binding<String>(
            get: { template[keyPath: keyPath] ?? "" },
            set: { template[keyPath: keyPath] = $0.isEmpty ? nil : $0 }
        )
    }

    // MARK: - Section helpers

    private func isCompactSection(_ section: LabReportSection) -> Bool {
        guard section.parameters.count >= 4 else { return false }
        return section.parameters.allSatisfy {
            if case .numeric = $0.value { return true }
            return false
        }
    }

    @ViewBuilder
    private func sectionCard(sectionIndex: Int) -> some View {
        let section = template.sections[sectionIndex]
        let compact = isCompactSection(section)

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: compact ? "square.grid.2x2.fill" : "list.bullet.rectangle.fill")
                    .foregroundStyle(accentColor.gradient)
                    .font(.caption)
                Text(section.title)
                    .font(.subheadline.bold())
                Spacer()
                // Add parameter
                Button {
                    let newParam = LabReportParameter(name: "", value: .numeric(0), unit: nil, referenceRange: nil, flag: .normal)
                    withAnimation(.spring(response: 0.3)) {
                        template.sections[sectionIndex].parameters.append(newParam)
                    }
                    let paramIdx = template.sections[sectionIndex].parameters.count - 1
                    editingParam = EditingParam(sectionIndex: sectionIndex, paramIndex: paramIdx)
                } label: {
                    Image(systemName: "square.badge.plus").font(.subheadline).foregroundStyle(accentColor.gradient)
                }
                // Section menu
                Menu {
                    Button("Rename Section") {
                        renameSectionTitle = section.title
                        renamingSectionIndex = sectionIndex
                    }
                    if template.sections.count > 1 {
                        Button("Delete Section", role: .destructive) {
                            let idx: Int = sectionIndex
                            withAnimation(.spring(response: 0.3)) {
                                _ = template.sections.remove(at: idx)
                            }
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background {
                RoundedRectangle(cornerRadius: 14)
                    .fill(accentColor.opacity(0.08))
            }

            if section.parameters.isEmpty {
                Text("No parameters — tap ⊞ to add")
                    .font(.caption).foregroundStyle(.tertiary).padding(14)
            } else if compact {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(Array(section.parameters.enumerated()), id: \.element.id) { pIdx, param in
                        compactParamCell(param, sectionIndex: sectionIndex, paramIndex: pIdx)
                    }
                }
                .padding(12)
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(Array(section.parameters.enumerated()), id: \.element.id) { pIdx, param in
                        parameterRow(param, sectionIndex: sectionIndex, paramIndex: pIdx)
                    }
                }
                .padding(12)
            }
        }
        .glassCard()
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
        .contextMenu {
            Button("Rename Section") {
                renameSectionTitle = template.sections[sectionIndex].title
                renamingSectionIndex = sectionIndex
            }
            if template.sections.count > 1 {
                Button("Delete Section", role: .destructive) {
                    let idx: Int = sectionIndex
                    withAnimation(.spring(response: 0.3)) {
                        _ = template.sections.remove(at: idx)
                    }
                }
            }
        }
    }

    // MARK: - Full-width parameter row

    @ViewBuilder
    private func parameterRow(_ param: LabReportParameter, sectionIndex: Int, paramIndex: Int) -> some View {
        let isAIFilled = ocrFilledIds.contains(param.id)

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                // Flag icon — tap to override via Menu
                Menu {
                    ForEach(LabParamFlag.allCases, id: \.self) { f in
                        Button {
                            template.sections[sectionIndex].parameters[paramIndex].flag = f
                        } label: {
                            Label(f.displayName, systemImage: f.icon)
                        }
                    }
                } label: {
                    Image(systemName: param.flag.icon)
                        .font(.caption2)
                        .foregroundStyle(param.flag.color)
                }

                Text(param.name.isEmpty ? "Unnamed" : param.name)
                    .font(.subheadline.bold())
                    .foregroundStyle(param.name.isEmpty ? .tertiary : .primary)
                if isAIFilled {
                    Image(systemName: "wand.and.stars")
                        .font(.caption2).foregroundStyle(.teal.opacity(0.7))
                }
                Spacer()
                Menu {
                    Button("Edit Details") {
                        editingParam = EditingParam(sectionIndex: sectionIndex, paramIndex: paramIndex)
                    }
                    if template.sections.count > 1 {
                        Button("Move to Section") {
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
                    Image(systemName: "ellipsis.circle").font(.caption).foregroundStyle(.secondary)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if case .numeric = param.value {
                    TextField("—", text: numericValueBinding(sectionIndex: sectionIndex, paramIndex: paramIndex))
                        .focused($focusedParamId, equals: param.id)
                        .keyboardType(.decimalPad)
                        .font(.title3.bold().monospacedDigit())
                        .frame(minWidth: 60, maxWidth: 100)
                } else {
                    Text(param.value.displayString)
                        .font(.title3.bold().monospacedDigit())
                        .onTapGesture {
                            editingParam = EditingParam(sectionIndex: sectionIndex, paramIndex: paramIndex)
                        }
                }
                if let unit = param.unit, !unit.isEmpty {
                    Text(unit).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if let ref = param.referenceRange, !ref.isEmpty {
                    Text(ref).font(.caption2).foregroundStyle(.tertiary)
                }
            }

            if case .numeric(let v) = param.value,
               let ref = param.referenceRange, !ref.isEmpty,
               let bar = rangeBarInfo(value: v, referenceRange: ref) {
                rangeBar(progress: bar.progress, color: bar.color).frame(height: 4)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12)
            .fill(Color(uiColor: UIColor.secondarySystemBackground.withAlphaComponent(0.6))))
    }

    // MARK: - Compact grid cell

    @ViewBuilder
    private func compactParamCell(_ param: LabReportParameter, sectionIndex: Int, paramIndex: Int) -> some View {
        let isAIFilled = ocrFilledIds.contains(param.id)

        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: param.flag.icon)
                    .font(.caption2).foregroundStyle(param.flag.color)
                Text(param.name)
                    .font(.caption.bold()).foregroundStyle(.secondary).lineLimit(1)
                if isAIFilled {
                    Image(systemName: "wand.and.stars")
                        .font(.caption2).foregroundStyle(.teal.opacity(0.7))
                }
                Spacer()
            }

            HStack(alignment: .firstTextBaseline, spacing: 3) {
                TextField("—", text: numericValueBinding(sectionIndex: sectionIndex, paramIndex: paramIndex))
                    .focused($focusedParamId, equals: param.id)
                    .keyboardType(.decimalPad)
                    .font(.title2.bold().monospacedDigit())
                    .minimumScaleFactor(0.6)
                if let unit = param.unit, !unit.isEmpty {
                    Text(unit).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }

            if case .numeric(let v) = param.value,
               let ref = param.referenceRange, !ref.isEmpty,
               let bar = rangeBarInfo(value: v, referenceRange: ref) {
                rangeBar(progress: bar.progress, color: bar.color).frame(height: 3)
                Text(ref).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
            } else if let ref = param.referenceRange, !ref.isEmpty {
                Text(ref).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12)
            .fill(Color(uiColor: UIColor.secondarySystemBackground.withAlphaComponent(0.6))))
        .contextMenu {
            Button("Edit Details") {
                editingParam = EditingParam(sectionIndex: sectionIndex, paramIndex: paramIndex)
            }
            if template.sections.count > 1 {
                Button("Move to Section") {
                    movingParam = MovingParam(sectionIndex: sectionIndex, paramIndex: paramIndex)
                    showMoveSheet = true
                }
            }
            Divider()
            Button("Delete", role: .destructive) {
                withAnimation {
                    var params = template.sections[sectionIndex].parameters
                    params.remove(at: paramIndex)
                    template.sections[sectionIndex].parameters = params
                }
            }
        }
    }

    // MARK: - Range bar

    @ViewBuilder
    private func rangeBar(progress: Double, color: Color) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.15))
                Capsule()
                    .fill(color.gradient)
                    .frame(width: geo.size.width * CGFloat(min(1, max(0, progress))))
                Capsule()
                    .strokeBorder(color.opacity(0.4), lineWidth: 1)
                    .frame(width: geo.size.width / 3)
                    .offset(x: geo.size.width / 3)
            }
        }
    }

    private func rangeBarInfo(value: Double, referenceRange: String) -> (progress: Double, color: Color)? {
        guard let (lo, hi) = parseRange(referenceRange), hi > lo else { return nil }
        let margin = (hi - lo) * 0.5
        let progress = (value - (lo - margin)) / ((hi + margin) - (lo - margin))
        let borderMargin = (hi - lo) * 0.1
        let color: Color = (value < lo - borderMargin || value > hi + borderMargin) ? .red
            : (value < lo || value > hi) ? .orange : .green
        return (min(1, max(0, progress)), color)
    }

    // MARK: - Add section button

    // MARK: - Auto-flag (deterministic + critical thresholds)

    private func autoFlag(value: Double, referenceRange: String, paramName: String = "") -> LabParamFlag {
        let name = paramName.lowercased()

        // Critical value (panic value) thresholds — standard LIS behaviour
        typealias Threshold = (keywords: [String], lo: Double?, hi: Double?)
        let criticalThresholds: [Threshold] = [
            (["haemoglobin", "hemoglobin", " hb", "hgb"],       7.0,   20.0),
            (["potassium"],                                       2.5,    6.5),
            (["sodium", " na "],                               120.0,  160.0),
            (["glucose", "sugar", "fbs", "rbs", "ppbs"],        40.0,  500.0),
            (["platelet", "plt"],                                50.0,    nil),
            (["wbc", "white blood", "leucocyte", "leukocyte", "tlc"], 2.0, 30.0),
            (["creatinine"],                                      nil,   10.0),
            (["inr"],                                             nil,    5.0),
            (["calcium", " ca "],                                6.0,   13.0),
            ([" ph ", "blood ph", "arterial ph"],                7.2,    7.6),
        ]

        for threshold in criticalThresholds {
            guard threshold.keywords.contains(where: { name.contains($0) }) else { continue }
            if let lo = threshold.lo, value < lo { return .critical }
            if let hi = threshold.hi, value > hi { return .critical }
            break // Matched category but within critical range — fall through
        }

        // Tiered range-based flagging
        guard let (lo, hi) = parseRange(referenceRange), hi > lo else { return .normal }
        let border = (hi - lo) * 0.1
        if value < lo - border      { return .low }
        else if value < lo          { return .borderlineLow }
        else if value > hi + border { return .high }
        else if value > hi          { return .borderlineHigh }
        else                        { return .normal }
    }

    /// Parse "lo–hi" or "lo - hi" from a reference range string.
    private func parseRange(_ referenceRange: String) -> (lo: Double, hi: Double)? {
        let separators = CharacterSet(charactersIn: "–—")
        let parts: [String]
        if referenceRange.contains("–") || referenceRange.contains("—") {
            parts = referenceRange.components(separatedBy: separators).map { $0.trimmingCharacters(in: .whitespaces) }
        } else if referenceRange.contains(" - ") {
            parts = referenceRange.components(separatedBy: " - ").map { $0.trimmingCharacters(in: .whitespaces) }
        } else { return nil }
        guard parts.count == 2,
              let lo = Double(parts[0].filter { $0.isNumber || $0 == "." }),
              let hi = Double(parts[1].filter { $0.isNumber || $0 == "." }) else { return nil }
        return (lo, hi)
    }

    /// Binding for inline numeric editing — auto-flags on every change.
    private func numericValueBinding(sectionIndex: Int, paramIndex: Int) -> Binding<String> {
        Binding<String>(
            get: {
                guard sectionIndex < template.sections.count,
                      paramIndex < template.sections[sectionIndex].parameters.count else { return "" }
                let param = template.sections[sectionIndex].parameters[paramIndex]
                guard case .numeric(let v) = param.value else { return "" }
                if v == 0 { return "" }
                return v.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(v)) : String(format: "%.2f", v)
            },
            set: { newText in
                guard sectionIndex < template.sections.count,
                      paramIndex < template.sections[sectionIndex].parameters.count else { return }
                let v = Double(newText) ?? 0
                template.sections[sectionIndex].parameters[paramIndex].value = .numeric(v)
                ocrFilledIds.remove(template.sections[sectionIndex].parameters[paramIndex].id)
                if !newText.isEmpty,
                   let ref = template.sections[sectionIndex].parameters[paramIndex].referenceRange {
                    let name = template.sections[sectionIndex].parameters[paramIndex].name
                    template.sections[sectionIndex].parameters[paramIndex].flag = autoFlag(value: v, referenceRange: ref, paramName: name)
                }
            }
        )
    }

    // MARK: - PDF → UIImage

    private func pdfFirstPageImage(from data: Data) -> UIImage? {
        return pdfPageImages(from: data, maxPages: 1).first
    }

    /// Renders up to `maxPages` pages from a PDF into UIImages (2× scale for OCR quality).
    private func pdfPageImages(from data: Data, maxPages: Int = 5) -> [UIImage] {
        guard let doc = PDFDocument(data: data) else { return [] }
        let count = min(doc.pageCount, maxPages)
        var images: [UIImage] = []
        for i in 0..<count {
            guard let page = doc.page(at: i) else { continue }
            let pageRect = page.bounds(for: .mediaBox)
            let scale: CGFloat = 2.0
            let size = CGSize(width: pageRect.width * scale, height: pageRect.height * scale)
            images.append(page.thumbnail(of: size, for: .mediaBox))
        }
        return images
    }

    // MARK: - Gemini scan

    @MainActor
    private func processWithGemini(_ image: UIImage) async {
        await processWithGeminiMultiPage([image])
    }

    @MainActor
    private func processWithGeminiMultiPage(_ images: [UIImage]) async {
        withAnimation { isGeminiProcessing = true }

        // Collect expected parameter names from the current template
        let expectedParams = template.sections.flatMap(\.parameters).map(\.name).filter { !$0.isEmpty }

        do {
            let result = try await GeminiExtractionService.shared.extractLabResults(from: images, expectedParams: expectedParams)
            applyGeminiResults(result.parameters)
            applyGeminiMetadata(result)
        } catch GeminiExtractionService.GeminiError.notConfigured {
            // Silently skip — no API key configured
        } catch {
            let urlCode = (error as? URLError)?.code.rawValue
            let detail = urlCode != nil ? " (URLError \(urlCode!))" : ""
            print("[Gemini-Lab] processWithGemini error: \(error)\(detail)")
            geminiError = "\(error.localizedDescription)\(detail)"
            showGeminiError = true
        }

        withAnimation { isGeminiProcessing = false }
        scannedImage = nil
    }

    /// Applies extracted metadata to the report template (only fills empty fields).
    private func applyGeminiMetadata(_ result: AILabExtractionResult) {
        if template.labName == nil || template.labName?.isEmpty == true {
            template.labName = result.labName
        }
        if template.labNumber == nil || template.labNumber?.isEmpty == true {
            template.labNumber = result.labNumber
        }
        if template.reportedBy == nil || template.reportedBy?.isEmpty == true {
            template.reportedBy = result.reportedBy
        }
        if template.verifiedBy == nil || template.verifiedBy?.isEmpty == true {
            template.verifiedBy = result.verifiedBy
        }
        if template.pathologist == nil || template.pathologist?.isEmpty == true {
            template.pathologist = result.pathologist
        }
        if template.department == nil || template.department?.isEmpty == true {
            template.department = result.department
        }
    }

    private func applyGeminiResults(_ aiParams: [AILabParameter]) {
        var filled: Set<UUID> = []

        for ai in aiParams {
            let aiName = ai.name.lowercased()
            var matched = false

            // Match to existing template params by name
            for sIdx in template.sections.indices {
                for pIdx in template.sections[sIdx].parameters.indices {
                    let paramName = template.sections[sIdx].parameters[pIdx].name.lowercased()
                    guard paramName.contains(aiName) || aiName.contains(paramName) else { continue }

                    if let valStr = ai.value, let num = Double(valStr) {
                        template.sections[sIdx].parameters[pIdx].value = .numeric(num)
                        filled.insert(template.sections[sIdx].parameters[pIdx].id)
                        // Auto-flag from range
                        let ref = ai.referenceRange
                            ?? template.sections[sIdx].parameters[pIdx].referenceRange
                        if let ref {
                            template.sections[sIdx].parameters[pIdx].flag = autoFlag(
                                value: num, referenceRange: ref,
                                paramName: template.sections[sIdx].parameters[pIdx].name
                            )
                        }
                    } else if let valStr = ai.value, !valStr.isEmpty {
                        template.sections[sIdx].parameters[pIdx].value = .text(valStr)
                        filled.insert(template.sections[sIdx].parameters[pIdx].id)
                    }
                    if let unit = ai.unit, !unit.isEmpty {
                        template.sections[sIdx].parameters[pIdx].unit = unit
                    }
                    if let ref = ai.referenceRange, !ref.isEmpty {
                        template.sections[sIdx].parameters[pIdx].referenceRange = ref
                    }
                    matched = true
                    break
                }
                if matched { break }
            }

            // Unmatched — add to a "Scanned Values" section
            if !matched, let valStr = ai.value, !valStr.isEmpty {
                let value: LabParamValue = Double(valStr).map { .numeric($0) } ?? .text(valStr)
                var flag: LabParamFlag = .normal
                if case .numeric(let num) = value, let ref = ai.referenceRange {
                    flag = autoFlag(value: num, referenceRange: ref, paramName: ai.name)
                }
                let newParam = LabReportParameter(
                    name: ai.name, value: value,
                    unit: ai.unit, referenceRange: ai.referenceRange, flag: flag
                )
                if let idx = template.sections.firstIndex(where: { $0.title == "Scanned Values" }) {
                    template.sections[idx].parameters.append(newParam)
                } else {
                    template.sections.append(LabReportSection(title: "Scanned Values", parameters: [newParam]))
                }
                filled.insert(newParam.id)
            }
        }

        ocrFilledIds = filled
    }

    // MARK: - Helpers

    private func moveParameter(from source: MovingParam, to targetSectionIndex: Int) {
        guard source.sectionIndex != targetSectionIndex,
              source.sectionIndex < template.sections.count,
              source.paramIndex < template.sections[source.sectionIndex].parameters.count
        else { return }
        let param = template.sections[source.sectionIndex].parameters.remove(at: source.paramIndex)
        template.sections[targetSectionIndex].parameters.append(param)
    }

    private func scheduleDraftSave() {
        draftSaveTask?.cancel()
        draftSaveTask = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            saveDraft()
        }
    }

    private func saveDraft() {
        guard template.parameterCount > 0 else { return }
        LabResultDraft.save(LabResultDraft(template: template, savedAt: Date()), for: labTest.id)
    }
}

// MARK: - Screen 2: Review & Upload

struct LabResultReviewView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var cryptoService: CryptoService

    @Binding var template: LabReportTemplate
    let labTest: HMSLabTest
    let pdfData: Data?
    let onUploaded: () -> Void

    @State private var isUploading = false
    @State private var uploadComplete = false
    @State private var errorMessage: String?
    @State private var showError = false
    @State private var pdfPreviewURL: URL?

    private let accentColor: Color = .teal

    private var patient: HMSPatient? { dataStore.patient(for: labTest.patientId) }
    private var doctor: HMSDoctor? { dataStore.doctor(for: labTest.prescribingDoctorId) }

    var body: some View {
        ZStack {
            RadialGradient(
                colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                center: .top, startRadius: 10, endRadius: 1000
            )
            .ignoresSafeArea()

            if uploadComplete {
                confirmationView
            } else {
                reviewContent
            }
        }
        .navigationTitle(uploadComplete ? "Upload Complete" : "Review & Upload")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(isUploading || uploadComplete)
        .toolbar {
            if !uploadComplete {
                ToolbarItem(placement: .topBarTrailing) {
                    if isUploading {
                        ProgressView().tint(accentColor)
                    } else {
                        Button("Upload") {
                            Task { await performUpload() }
                        }
                        .font(.body.bold())
                        .tint(accentColor)
                    }
                }
            }
        }
        .alert("Upload Error", isPresented: $showError) {
            Button("OK") {}
        } message: {
            Text(errorMessage ?? "An error occurred.")
        }
    }

    // MARK: - Review content

    private var reviewContent: some View {
        ScrollView {
            VStack(spacing: 16) {
                summaryCard
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0.05)

                if let pdf = pdfData {
                    documentPreviewCard(pdf)
                        .padding(.horizontal, 20)
                        .animateOnAppear(delay: 0.08)
                }

                if template.abnormalCount > 0 {
                    abnormalSummary
                        .padding(.horizontal, 20)
                        .animateOnAppear(delay: 0.1)
                }

                resultsPreview
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0.13)

                if isUploading {
                    uploadingView
                        .padding(.horizontal, 20)
                }

                Spacer(minLength: 40)
            }
            .padding(.top, 16)
        }
    }

    // MARK: - Summary card

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(labTest.testName).font(.headline)
                    if let name = patient?.name {
                        Label(name, systemImage: "person.fill")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    if labTest.sendToDoctor, let doc = doctor {
                        Label("Dr. \(doc.name)", systemImage: "stethoscope")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Label(labTest.collectionType == .home ? "Home" : "Lab",
                      systemImage: labTest.collectionType == .home ? "house.fill" : "building.2.fill")
                    .font(.caption.bold())
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .foregroundStyle(accentColor)
                    .background(Capsule().fill(accentColor.opacity(0.12)))
            }

            Divider()

            HStack(spacing: 0) {
                statCell(value: "\(template.sections.count)", label: "Sections")
                Divider().frame(height: 30)
                statCell(value: "\(template.parameterCount)", label: "Parameters")
                if template.abnormalCount > 0 {
                    Divider().frame(height: 30)
                    statCell(value: "\(template.abnormalCount)", label: "Flagged", color: .orange)
                }
                if pdfData != nil {
                    Divider().frame(height: 30)
                    statCell(value: "1", label: "Document", color: .blue)
                }
            }
        }
        .padding(16)
        .glassCard()
    }

    private func statCell(value: String, label: String, color: Color = .primary) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title3.bold()).foregroundStyle(color)
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Document preview

    @ViewBuilder
    private func documentPreviewCard(_ data: Data) -> some View {
        let pageCount = PDFDocument(data: data)?.pageCount

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Attached Document", systemImage: "doc.fill")
                    .font(.subheadline.bold())
                    .foregroundStyle(.secondary)
                Spacer()
                if let count = pageCount, count > 1 {
                    Text("\(count) pages")
                        .font(.caption2.bold())
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(.blue.opacity(0.15)))
                        .foregroundStyle(.blue)
                }
            }

            if let thumbnail = pdfThumbnail(from: data) {
                Image(uiImage: thumbnail)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
                    .overlay(alignment: .bottom) {
                        Text("Long press to view full document")
                            .font(.caption2)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(.ultraThinMaterial, in: Capsule())
                            .padding(.bottom, 8)
                    }
            } else if let img = UIImage(data: data) {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
                    .overlay(alignment: .bottom) {
                        Text("Long press to view full image")
                            .font(.caption2)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(.ultraThinMaterial, in: Capsule())
                            .padding(.bottom, 8)
                    }
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "doc.fill").font(.title2).foregroundStyle(.blue.gradient)
                    Text("PDF document attached").font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            }
        }
        .padding(14)
        .glassCard()
        .onLongPressGesture {
            openPDFPreview(data)
        }
        .quickLookPreview($pdfPreviewURL)
    }

    private func openPDFPreview(_ data: Data) {
        let ext = PDFDocument(data: data) != nil ? "pdf" : "jpg"
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("lab_report_preview.\(ext)")
        try? data.write(to: tempURL)
        pdfPreviewURL = tempURL
    }

    private func pdfThumbnail(from data: Data) -> UIImage? {
        guard let doc = PDFDocument(data: data),
              let page = doc.page(at: 0) else { return nil }
        let pageRect = page.bounds(for: .mediaBox)
        let scale = min(600 / pageRect.width, 800 / pageRect.height)
        let size = CGSize(width: pageRect.width * scale, height: pageRect.height * scale)
        return page.thumbnail(of: size, for: .mediaBox)
    }

    // MARK: - Abnormal summary

    private var abnormalSummary: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Flagged Parameters", systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline.bold())
                .foregroundStyle(.orange)

            ForEach(template.sections, id: \.id) { section in
                ForEach(section.parameters.filter(\.flag.isAbnormal), id: \.id) { param in
                    HStack(spacing: 8) {
                        Image(systemName: param.flag.icon)
                            .font(.caption2)
                            .foregroundStyle(param.flag.color)
                        Text(param.name).font(.subheadline)
                        Spacer()
                        Text(param.value.displayString + (param.unit.map { " \($0)" } ?? ""))
                            .font(.subheadline.bold())
                            .foregroundStyle(param.flag.color)
                        Text(param.flag.displayName)
                            .font(.caption2.bold())
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .foregroundStyle(param.flag.color)
                            .background(Capsule().fill(param.flag.color.opacity(0.12)))
                    }
                }
            }
        }
        .padding(14)
        .glassCard()
    }

    // MARK: - Results preview

    private var resultsPreview: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Results", systemImage: "list.clipboard.fill")
                .font(.subheadline.bold())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            ForEach(template.sections, id: \.id) { section in
                resultSectionCard(section)
            }
        }
    }

    private func resultSectionCard(_ section: LabReportSection) -> some View {
        VStack(alignment: .leading, spacing: 0) {

            // Section header
            HStack(spacing: 8) {
                Image(systemName: "list.bullet.rectangle.fill")
                    .font(.caption)
                    .foregroundStyle(accentColor.gradient)
                Text(section.title)
                    .font(.subheadline.bold())
                Spacer()
                Text("\(section.parameters.count) params")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))

            if section.parameters.isEmpty {
                Text("No parameters")
                    .font(.caption).foregroundStyle(.tertiary)
                    .padding(14)
            } else {
                // Column headers
                HStack(spacing: 0) {
                    Text("PARAMETER").frame(maxWidth: .infinity, alignment: .leading)
                    Text("RESULT").frame(width: 80, alignment: .trailing)
                    Text("REF RANGE").frame(width: 82, alignment: .trailing)
                }
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)

                Divider().padding(.horizontal, 14)

                VStack(spacing: 0) {
                    ForEach(Array(section.parameters.enumerated()), id: \.element.id) { i, param in
                        resultRow(param)
                        if i < section.parameters.count - 1 {
                            Divider().padding(.leading, 14).opacity(0.5)
                        }
                    }
                }
                .padding(.bottom, 6)
            }
        }
        .glassCard()
    }

    @ViewBuilder
    private func resultRow(_ param: LabReportParameter) -> some View {
        let isAbnormal = param.flag.isAbnormal
        HStack(spacing: 0) {
            // Left flag accent bar
            RoundedRectangle(cornerRadius: 2)
                .fill(isAbnormal ? param.flag.color : Color.clear)
                .frame(width: 3, height: 36)
                .padding(.leading, 10)
                .padding(.trailing, 8)

            // Name
            Text(param.name.isEmpty ? "—" : param.name)
                .font(.subheadline)
                .foregroundStyle(isAbnormal ? param.flag.color : .primary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

            // Value + unit
            VStack(alignment: .trailing, spacing: 1) {
                Text(param.value.displayString)
                    .font(.subheadline.bold().monospacedDigit())
                    .foregroundStyle(isAbnormal ? param.flag.color : .primary)
                if let unit = param.unit, !unit.isEmpty {
                    Text(unit).font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }
            .frame(width: 80, alignment: .trailing)

            // Reference + badge
            VStack(alignment: .trailing, spacing: 2) {
                if let ref = param.referenceRange, !ref.isEmpty {
                    Text(ref)
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
                if isAbnormal {
                    Text(param.flag.displayName)
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(param.flag.color)
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(param.flag.color.opacity(0.12), in: Capsule())
                }
            }
            .frame(width: 82, alignment: .trailing)
            .padding(.trailing, 14)
        }
        .padding(.vertical, 8)
    }

    // MARK: - Uploading

    private var uploadingView: some View {
        VStack(spacing: 16) {
            ProgressView().scaleEffect(1.3).tint(accentColor)
            Text("Uploading results…").font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .glassCard()
    }

    // MARK: - Confirmation

    private var confirmationView: some View {
        ScrollView {
            VStack(spacing: 24) {
                Spacer(minLength: 40)

                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 72))
                    .foregroundStyle(.green.gradient)
                    .animateOnAppear(delay: 0.1)

                VStack(spacing: 8) {
                    Text("Results Uploaded!").font(.title.bold())
                    Text("Securely stored and patient notified.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .animateOnAppear(delay: 0.2)

                VStack(spacing: 12) {
                    confirmRow(label: "Test",       value: labTest.testName)
                    confirmRow(label: "Patient",    value: patient?.name ?? "Unknown")
                    confirmRow(label: "Sections",   value: "\(template.sections.count)")
                    confirmRow(label: "Parameters", value: "\(template.parameterCount)")
                    if template.abnormalCount > 0 {
                        confirmRow(label: "Flagged", value: "\(template.abnormalCount)")
                    }
                    if pdfData != nil { confirmRow(label: "Document", value: "Attached") }
                }
                .padding(16).glassCard().padding(.horizontal, 20)
                .animateOnAppear(delay: 0.3)

                HStack(spacing: 8) {
                    Image(systemName: "bell.badge.fill").foregroundStyle(Color.orange.gradient)
                    Text("Patient will be notified that results are ready.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0.4)

                Button {
                    onUploaded()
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
    private func confirmRow(label: String, value: String) -> some View {
        HStack {
            Text(label).font(.subheadline).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.subheadline.bold())
        }
    }

    // MARK: - Upload

    @MainActor
    private func performUpload() async {
        guard let accessToken = auth.currentAccessToken,
              let labStaffId = auth.currentUserId else { return }
        isUploading = true

        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let templateJSON = try encoder.encode(template)

            var recipientKeys: [UUID: Data] = [:]

            if let patientPub = try await LabResultService.shared.fetchPublicKey(
                userId: labTest.patientId, accessToken: accessToken
            ) { recipientKeys[labTest.patientId] = patientPub }

            if labTest.sendToDoctor,
               let docPub = try await LabResultService.shared.fetchPublicKey(
                   userId: labTest.prescribingDoctorId, accessToken: accessToken
               ) { recipientKeys[labTest.prescribingDoctorId] = docPub }

            if let labPub = try await LabResultService.shared.fetchPublicKey(
                userId: labStaffId, accessToken: accessToken
            ) { recipientKeys[labStaffId] = labPub }

            // Encrypt template and get the symmetric key
            let (templateCiphertext, symmetricKey) = try cryptoService.encrypt(data: templateJSON)

            // Wrap the symmetric key for each recipient
            var allKeys: [UUID: RecipientKeyWrap] = [:]
            for (recipientId, publicKeyData) in recipientKeys {
                let wrap = try cryptoService.wrapKeyForRecipient(symmetricKey: symmetricKey, recipientPublicKeyData: publicKeyData)
                allKeys[recipientId] = wrap
            }

            let ciphertextBase64  = templateCiphertext.base64EncodedString()
            let patientKeyStr     = allKeys[labTest.patientId].flatMap(LabEncryptionHelper.encodeKeyWrap)
            let doctorKeyStr      = allKeys[labTest.prescribingDoctorId].flatMap(LabEncryptionHelper.encodeKeyWrap)
            let labKeyStr         = allKeys[labStaffId].flatMap(LabEncryptionHelper.encodeKeyWrap)

            // Encrypt PDF with the SAME symmetric key so the same key wraps work for both
            var pdfStoragePath: String? = nil
            if let pdf = pdfData, !pdf.isEmpty {
                let pdfCiphertext = try cryptoService.encrypt(data: pdf, symmetricKey: symmetricKey)
                let path = "\(labTest.patientId.uuidString.lowercased())/\(labTest.id.uuidString.lowercased()).pdf.enc"
                try await LabResultService.shared.uploadToStorage(path: path, data: pdfCiphertext, accessToken: accessToken)
                pdfStoragePath = path
            }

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

            try? await LabResultService.shared.logAuditEvent(
                labResultId: result.id,
                labTestId: labTest.id,
                patientId: labTest.patientId,
                actorId: labStaffId,
                eventType: .uploaded,
                metadata: ["parameters": "\(template.parameterCount)", "sections": "\(template.sections.count)"],
                accessToken: accessToken
            )

            if let idx = dataStore.labTests.firstIndex(where: { $0.id == labTest.id }) {
                dataStore.labTests[idx].status = .completed
            }
            dataStore.labResults.removeAll { $0.labTestId == labTest.id }
            dataStore.labResults.insert(result, at: 0)

            isUploading = false
            withAnimation(.spring(response: 0.4)) { uploadComplete = true }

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
                    fieldSection(title: "Parameter Name", icon: "text.cursor") {
                        TextField("e.g. Haemoglobin", text: $nameText)
                            .font(.subheadline)
                    }
                    .animateOnAppear(delay: 0.05)

                    fieldSection(title: "Value Type", icon: "number.circle") {
                        Picker("", selection: $valueType) {
                            ForEach(ValueType.allCases, id: \.self) { t in
                                Text(t.rawValue).tag(t)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                    .animateOnAppear(delay: 0.08)

                    fieldSection(title: "Value", icon: "pencil.and.ruler") {
                        valueInput
                    }
                    .animateOnAppear(delay: 0.10)

                    fieldSection(title: "Unit", icon: "ruler") {
                        TextField("e.g. g/dL, mg/L, %", text: $unitText)
                            .font(.subheadline)
                    }
                    .animateOnAppear(delay: 0.12)

                    fieldSection(title: "Reference Range", icon: "scope") {
                        TextField("e.g. 13.0–17.0", text: $refRangeText)
                            .font(.subheadline)
                    }
                    .animateOnAppear(delay: 0.14)

                    fieldSection(title: "Note (optional)", icon: "bubble.left") {
                        TextField("Additional note", text: $noteText)
                            .font(.subheadline)
                    }
                    .animateOnAppear(delay: 0.16)

                    Spacer(minLength: 40)
                }
                .padding(.top, 10)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Edit Parameter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }.foregroundStyle(.red)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        applyChanges()
                        dismiss()
                    }
                    .font(.body.bold())
                    .disabled(nameText.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear { loadFromParameter() }
        }
    }

    @ViewBuilder
    private func fieldSection<Content: View>(title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon)
                .font(.caption.bold()).foregroundStyle(.secondary).padding(.horizontal, 20)
            content()
                .padding(12).glassCard().padding(.horizontal, 20)
        }
    }

    @ViewBuilder
    private var valueInput: some View {
        switch valueType {
        case .numeric:
            TextField("0.0", text: $numericText).keyboardType(.decimalPad).font(.subheadline)
        case .text:
            TextField("Result text", text: $textValue).font(.subheadline)
        case .semiQuant:
            Picker("", selection: $semiQuantValue) {
                ForEach(semiQuantOptions, id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.menu)
        case .ratio:
            HStack {
                TextField("Numerator", text: $numeratorText).keyboardType(.decimalPad).font(.subheadline)
                Text(":").foregroundStyle(.secondary)
                TextField("Denominator", text: $denominatorText).keyboardType(.decimalPad).font(.subheadline)
            }
        }
    }

    private func loadFromParameter() {
        nameText     = parameter.name
        unitText     = parameter.unit ?? ""
        refRangeText = parameter.referenceRange ?? ""
        noteText     = parameter.note ?? ""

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
        parameter.note = noteText.isEmpty ? nil : noteText

        switch valueType {
        case .numeric:  parameter.value = .numeric(Double(numericText) ?? 0)
        case .text:     parameter.value = .text(textValue)
        case .semiQuant: parameter.value = .semiQuant(semiQuantValue.isEmpty ? "Nil" : semiQuantValue)
        case .ratio:    parameter.value = .ratio(Double(numeratorText) ?? 0, Double(denominatorText) ?? 1)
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
                                Image(systemName: "rectangle.3.group.fill").foregroundStyle(.teal.gradient)
                                Text(section.title).font(.subheadline)
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(.tertiary).font(.caption)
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
                    Button("Cancel") { dismiss() }.foregroundStyle(.red)
                }
            }
        }
    }
}

// MARK: - Imaging Result Upload View

struct ImagingResultUploadView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var cryptoService: CryptoService
    @Environment(\.dismiss) private var dismiss

    let labTest: HMSLabTest

    @State private var findings: String = ""
    @State private var impression: String = ""
    @State private var reportedBy: String = ""
    @State private var pdfData: Data?
    @State private var showDocumentPicker = false
    @State private var showCamera = false
    @State private var showImagePicker = false
    @State private var scannedImage: UIImage?
    @State private var showDocumentScanner = false
    @State private var isUploading = false
    @State private var uploadComplete = false
    @State private var errorMessage: String?
    @State private var showError = false

    private let accentColor: Color = .teal
    private var patient: HMSPatient? { dataStore.patient(for: labTest.patientId) }

    private var canUpload: Bool {
        !findings.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || pdfData != nil
    }

    var body: some View {
        NavigationStack {
            ZStack {
                RadialGradient(
                    colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                    center: .top, startRadius: 10, endRadius: 1000
                )
                .ignoresSafeArea()

                if uploadComplete {
                    imagingConfirmation
                } else {
                    imagingForm
                }
            }
            .navigationTitle(labTest.testName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }.foregroundStyle(.red)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            if VNDocumentCameraViewController.isSupported {
                                showDocumentScanner = true
                            } else {
                                showCamera = true
                            }
                        } label: { Label("Scan Report", systemImage: "doc.viewfinder") }
                        Button { showImagePicker = true } label: {
                            Label("Photo Library", systemImage: "photo.on.rectangle")
                        }
                        Button { showDocumentPicker = true } label: {
                            Label("Import PDF", systemImage: "square.and.arrow.down")
                        }
                    } label: {
                        Image(systemName: "doc.viewfinder")
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(accentColor.gradient)
                    }
                }
            }
            .alert("Upload Error", isPresented: $showError) {
                Button("OK") {}
            } message: {
                Text(errorMessage ?? "An error occurred.")
            }
            .fileImporter(isPresented: $showDocumentPicker, allowedContentTypes: [.pdf, .image], allowsMultipleSelection: false) { result in
                guard case .success(let urls) = result, let url = urls.first else { return }
                pdfData = try? Data(contentsOf: url)
            }
            .fullScreenCover(isPresented: $showDocumentScanner) {
                DocumentScannerView(scannedImage: $scannedImage)
            }
            .fullScreenCover(isPresented: $showCamera) {
                ImagePickerView(image: $scannedImage, sourceType: .camera)
            }
            .sheet(isPresented: $showImagePicker) {
                ImagePickerView(image: $scannedImage, sourceType: .photoLibrary)
            }
            .onChange(of: scannedImage) { _, img in
                guard let img, let data = img.jpegData(compressionQuality: 0.85) else { return }
                pdfData = data
                scannedImage = nil
            }
        }
    }

    // MARK: - Form

    private var imagingForm: some View {
        ScrollView {
            VStack(spacing: 20) {
                // Test info card
                HStack(spacing: 12) {
                    Image(systemName: imagingIcon)
                        .font(.title2)
                        .foregroundStyle(accentColor.gradient)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(accentColor.opacity(0.12)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(labTest.testName).font(.headline)
                        Text("Patient: \(patient?.name ?? "Unknown")")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(14)
                .glassCard()
                .animateOnAppear(delay: 0.05)

                // Findings
                VStack(alignment: .leading, spacing: 8) {
                    Label("Findings", systemImage: "text.alignleft")
                        .font(.subheadline.bold()).foregroundStyle(.secondary)
                    TextEditor(text: $findings)
                        .font(.subheadline)
                        .frame(minHeight: 100)
                        .scrollContentBackground(.hidden)
                        .overlay(alignment: .topLeading) {
                            if findings.isEmpty {
                                Text("Describe radiological findings…")
                                    .font(.subheadline).foregroundStyle(.tertiary)
                                    .padding(.top, 8).padding(.leading, 4)
                                    .allowsHitTesting(false)
                            }
                        }
                }
                .padding(14)
                .glassCard()
                .animateOnAppear(delay: 0.08)

                // Impression
                VStack(alignment: .leading, spacing: 8) {
                    Label("Impression / Conclusion", systemImage: "checkmark.message")
                        .font(.subheadline.bold()).foregroundStyle(.secondary)
                    TextEditor(text: $impression)
                        .font(.subheadline)
                        .frame(minHeight: 70)
                        .scrollContentBackground(.hidden)
                        .overlay(alignment: .topLeading) {
                            if impression.isEmpty {
                                Text("Radiologist's impression (optional)…")
                                    .font(.subheadline).foregroundStyle(.tertiary)
                                    .padding(.top, 8).padding(.leading, 4)
                                    .allowsHitTesting(false)
                            }
                        }
                }
                .padding(14)
                .glassCard()
                .animateOnAppear(delay: 0.1)

                // Reported by
                VStack(alignment: .leading, spacing: 8) {
                    Label("Reported by", systemImage: "person.text.rectangle")
                        .font(.subheadline.bold()).foregroundStyle(.secondary)
                    TextField("Radiologist name (optional)", text: $reportedBy)
                        .font(.subheadline)
                }
                .padding(14)
                .glassCard()
                .animateOnAppear(delay: 0.12)

                // Attached report
                VStack(alignment: .leading, spacing: 8) {
                    Label("Report File", systemImage: "doc.fill")
                        .font(.subheadline.bold()).foregroundStyle(.secondary)
                    if pdfData != nil {
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                            Text("Report attached").font(.subheadline)
                            Spacer()
                            Button("Remove") { pdfData = nil }
                                .font(.caption.bold()).foregroundStyle(.red)
                        }
                    } else {
                        Text("No file attached — use the scan button in the toolbar")
                            .font(.caption).foregroundStyle(.tertiary)
                    }
                }
                .padding(14)
                .glassCard()
                .animateOnAppear(delay: 0.14)

                // Upload button
                if isUploading {
                    HStack(spacing: 10) {
                        ProgressView().tint(accentColor)
                        Text("Encrypting & uploading…").font(.subheadline).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity).padding(20).glassCard()
                } else {
                    Button {
                        Task { await performImagingUpload() }
                    } label: {
                        HStack {
                            Image(systemName: "lock.shield.fill")
                            Text("Encrypt & Upload")
                                .font(.headline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glassProminent)
                    .tint(Color.green.gradient)
                    .disabled(!canUpload)
                    .animateOnAppear(delay: 0.18)
                }

                Spacer(minLength: 40)
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
        }
    }

    // MARK: - Confirmation

    private var imagingConfirmation: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 72)).foregroundStyle(.green.gradient)
                .animateOnAppear(delay: 0.1)
            VStack(spacing: 8) {
                Text("Report Uploaded!").font(.title.bold())
                Text("Encrypted & securely stored.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            .animateOnAppear(delay: 0.2)
            Button { dismiss() } label: {
                Text("Done").frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .buttonStyle(.glassProminent)
            .tint(accentColor.gradient)
            .padding(.horizontal, 20)
            .animateOnAppear(delay: 0.3)
            Spacer()
        }
    }

    // MARK: - Imaging icon

    private var imagingIcon: String {
        let name = labTest.testName.lowercased()
        if name.contains("x-ray") || name.contains("xray") { return "xmark.square.fill" }
        if name.contains("mri") { return "waveform.badge.magnifyingglass" }
        if name.contains("ct") { return "rotate.3d" }
        if name.contains("ultrasound") || name.contains("usg") { return "waveform" }
        if name.contains("ecg") || name.contains("ekg") { return "waveform.path.ecg" }
        if name.contains("echo") { return "heart.circle.fill" }
        return "doc.richtext.fill"
    }

    // MARK: - Upload

    @MainActor
    private func performImagingUpload() async {
        guard let accessToken = auth.currentAccessToken,
              let labStaffId = auth.currentUserId else { return }
        isUploading = true

        do {
            // Build a minimal single-section template from the free-text fields
            var reportTemplate = LabReportTemplate(
                panelName: labTest.testName,
                reportedBy: reportedBy.isEmpty ? nil : reportedBy,
                reportedAt: Date(),
                sections: []
            )
            if !findings.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                reportTemplate.sections.append(LabReportSection(title: "Findings", parameters: [
                    LabReportParameter(name: "Findings", value: .text(findings), unit: nil, referenceRange: nil, flag: .normal)
                ]))
            }
            if !impression.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                reportTemplate.sections.append(LabReportSection(title: "Impression", parameters: [
                    LabReportParameter(name: "Impression", value: .text(impression), unit: nil, referenceRange: nil, flag: .normal)
                ]))
            }

            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let templateJSON = try encoder.encode(reportTemplate)

            var recipientKeys: [UUID: Data] = [:]
            if let patientPub = try await LabResultService.shared.fetchPublicKey(userId: labTest.patientId, accessToken: accessToken) {
                recipientKeys[labTest.patientId] = patientPub
            }
            if labTest.sendToDoctor,
               let docPub = try await LabResultService.shared.fetchPublicKey(userId: labTest.prescribingDoctorId, accessToken: accessToken) {
                recipientKeys[labTest.prescribingDoctorId] = docPub
            }
            if let labPub = try await LabResultService.shared.fetchPublicKey(userId: labStaffId, accessToken: accessToken) {
                recipientKeys[labStaffId] = labPub
            }

            // Encrypt template and get the symmetric key
            let (templateCiphertext2, symmetricKey2) = try cryptoService.encrypt(data: templateJSON)

            // Wrap the symmetric key for each recipient
            var allKeys2: [UUID: RecipientKeyWrap] = [:]
            for (recipientId, publicKeyData) in recipientKeys {
                let wrap = try cryptoService.wrapKeyForRecipient(symmetricKey: symmetricKey2, recipientPublicKeyData: publicKeyData)
                allKeys2[recipientId] = wrap
            }

            let patientKeyStr = allKeys2[labTest.patientId].flatMap(LabEncryptionHelper.encodeKeyWrap)
            let doctorKeyStr  = allKeys2[labTest.prescribingDoctorId].flatMap(LabEncryptionHelper.encodeKeyWrap)
            let labKeyStr     = allKeys2[labStaffId].flatMap(LabEncryptionHelper.encodeKeyWrap)

            // Encrypt PDF with the SAME symmetric key
            var pdfStoragePath: String? = nil
            if let pdf = pdfData, !pdf.isEmpty {
                let pdfCiphertext = try cryptoService.encrypt(data: pdf, symmetricKey: symmetricKey2)
                let path = "\(labTest.patientId.uuidString.lowercased())/\(labTest.id.uuidString.lowercased()).pdf.enc"
                try await LabResultService.shared.uploadToStorage(path: path, data: pdfCiphertext, accessToken: accessToken)
                pdfStoragePath = path
            }

            let legacyParams = LabEncryptionHelper.toLegacyParameters(reportTemplate)
            let result = try await LabResultService.shared.saveEncryptedResult(
                labTestId: labTest.id,
                patientId: labTest.patientId,
                prescribingDoctorId: labTest.sendToDoctor ? labTest.prescribingDoctorId : nil,
                ciphertextBase64: templateCiphertext2.base64EncodedString(),
                patientKey: patientKeyStr,
                doctorKey: doctorKeyStr,
                labKey: labKeyStr,
                pdfStoragePath: pdfStoragePath,
                legacyParameters: legacyParams,
                accessToken: accessToken
            )

            try? await LabResultService.shared.logAuditEvent(
                labResultId: result.id, labTestId: labTest.id,
                patientId: labTest.patientId, actorId: labStaffId,
                eventType: .uploaded,
                metadata: ["type": "imaging", "test": labTest.testName],
                accessToken: accessToken
            )

            if let idx = dataStore.labTests.firstIndex(where: { $0.id == labTest.id }) {
                dataStore.labTests[idx].status = .completed
            }
            dataStore.labResults.removeAll { $0.labTestId == labTest.id }
            dataStore.labResults.insert(result, at: 0)

            isUploading = false
            withAnimation(.spring(response: 0.4)) { uploadComplete = true }

        } catch {
            isUploading = false
            errorMessage = error.localizedDescription
            showError = true
        }
    }
}

// MARK: - Preview

#Preview {
    LabResultUploadView(labTest: HMSLabTest.generateSampleLabTests().first!)
        .environmentObject(HMSDataStore())
        .environmentObject(AuthService())
        .environmentObject(CryptoService())
}
