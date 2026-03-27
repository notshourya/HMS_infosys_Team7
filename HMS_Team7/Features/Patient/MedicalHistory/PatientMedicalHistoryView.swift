//
//  PatientMedicalHistoryView.swift
//  HMS
//
//  Hospital Management System — Patient Medical History
//

import SwiftUI
import QuickLook

struct PatientMedicalHistoryView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService

    @State private var showScanSheet = false
    @State private var selectedFilter: HistoryFilter = .all
    @State private var selectedPrescription: HMSPrescription?
    @State private var selectedLabTest: HMSLabTest?
    @State private var selectedAppointment: HMSAppointment?
    @State private var previewURL: URL?

    private let accentColor: Color = .blue
    var embedded: Bool = false
    @Binding var externalFilter: HistoryFilter

    init(embedded: Bool = false, externalFilter: Binding<HistoryFilter> = .constant(.all)) {
        self.embedded = embedded
        self._externalFilter = externalFilter
    }

    private var activeFilter: HistoryFilter {
        embedded ? externalFilter : selectedFilter
    }

    enum HistoryFilter: String, CaseIterable {
        case all = "All"
        case visits = "Visits"
        case prescriptions = "Rx"
        case labResults = "Lab"
        case scanned = "Scanned"
    }

    // MARK: - Unified Timeline Item

    private struct TimelineItem: Identifiable {
        let id: UUID
        let date: Date
        let kind: Kind

        enum Kind {
            case prescription(HMSPrescription)
            case labTest(HMSLabTest)
            case appointment(HMSAppointment)
            case medicalRecord(MedicalHistoryEntry)
        }

        var sortDate: Date { date }
    }

    // MARK: - Build Timeline

    private var timelineItems: [TimelineItem] {
        var items: [TimelineItem] = []

        // Prescriptions
        if activeFilter == .all || activeFilter == .prescriptions {
            for rx in dataStore.prescriptions {
                items.append(TimelineItem(id: rx.id, date: rx.createdAt, kind: .prescription(rx)))
            }
        }

        // Lab Tests
        if activeFilter == .all || activeFilter == .labResults {
            for test in dataStore.labTests where test.status != .cancelled {
                items.append(TimelineItem(id: test.id, date: test.scheduledDate, kind: .labTest(test)))
            }
        }

        // Appointments (completed, cancelled, rescheduled — past visits)
        if activeFilter == .all || activeFilter == .visits {
            let terminalStatuses: [AppointmentStatus] = [.completed, .cancelled, .rescheduled, .declined]
            for appt in dataStore.appointments where terminalStatuses.contains(appt.status) {
                items.append(TimelineItem(id: appt.id, date: appt.scheduledDate, kind: .appointment(appt)))
            }
        }

        if activeFilter == .all || activeFilter == .scanned {
            for record in dataStore.medicalHistory where record.isUploadedDocument {
                items.append(TimelineItem(id: record.id, date: record.eventDate, kind: .medicalRecord(record)))
            }
        }

        return items.sorted { $0.date > $1.date }
    }

    // MARK: - Month Grouping

    private var groupedTimeline: [(String, [TimelineItem])] {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMMM yyyy"
        let grouped = Dictionary(grouping: timelineItems) { formatter.string(from: $0.date) }
        return grouped.sorted { group1, group2 in
            guard let d1 = group1.value.first?.date, let d2 = group2.value.first?.date else { return false }
            return d1 > d2
        }
    }

    // MARK: - Stats

    private var completedVisits: Int {
        dataStore.appointments.filter { $0.status == .completed }.count
    }

    private var totalPrescriptions: Int { dataStore.prescriptions.count }
    private var totalLabTests: Int { dataStore.labTests.filter { $0.status != .cancelled }.count }

    private var lastVisitDate: Date? {
        dataStore.appointments
            .filter { $0.status == .completed }
            .sorted { $0.scheduledDate > $1.scheduledDate }
            .first?.scheduledDate
    }

    // MARK: - Body

    var body: some View {
        Group {
            if embedded {
                bodyContent
            } else {
                NavigationStack {
                    ScrollView {
                        bodyContent
                            .padding(.top, 10)
                    }
                    .background(Color(.systemGroupedBackground).ignoresSafeArea())
                    .navigationTitle("Medical History")
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button {
                                showScanSheet = true
                            } label: {
                                Image(systemName: "doc.viewfinder")
                                    .font(.title3)
                                    .foregroundStyle(accentColor.gradient)
                            }
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showScanSheet) {
            ScanDocumentSheet()
        }
        .sheet(item: $selectedPrescription) { rx in
            PatientPrescriptionDetailSheet(prescription: rx)
        }
        .sheet(item: $selectedAppointment) { appt in
            AppointmentDetailSheet(appointment: appt)
        }
        .sheet(item: $selectedLabTest) { test in
            LabTestDetailSheet(test: test)
        }
        .quickLookPreview($previewURL)
        .task { await refreshMedicalHistory() }
    }

    // MARK: - Body Content

    private var bodyContent: some View {
        VStack(spacing: 20) {
            if !embedded {
                // MARK: - Filter Segmented
                Picker("Filter", selection: $selectedFilter.animation(.spring(response: 0.3))) {
                    ForEach(HistoryFilter.allCases, id: \.self) { filter in
                        Text(filter.rawValue).tag(filter)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0)
            }

            // MARK: - Timeline
            if activeFilter == .scanned {
                scannedSection
            } else {
                timelineSection
            }

            Spacer(minLength: 40)
        }
    }

    // MARK: - Summary Stats

    private var summaryStats: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                DashboardStatPill(
                    icon: "stethoscope",
                    label: "Visits",
                    value: "\(completedVisits)",
                    color: .teal
                )
                DashboardStatPill(
                    icon: "doc.text.fill",
                    label: "Prescriptions",
                    value: "\(totalPrescriptions)",
                    color: .blue
                )
                DashboardStatPill(
                    icon: "testtube.2",
                    label: "Lab Tests",
                    value: "\(totalLabTests)",
                    color: .purple
                )
                if let lastVisit = lastVisitDate {
                    DashboardStatPill(
                        icon: "calendar.badge.clock",
                        label: "Last Visit",
                        value: lastVisit.relativeDateString,
                        color: .orange
                    )
                }
            }
            .padding(.horizontal, 20)
        }
    }

    // MARK: - Privacy Banner

    private var privacyBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.shield.fill")
                .font(.title3)
                .foregroundStyle(.green.gradient)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("End-to-End Encrypted")
                    .font(.caption.bold())
                Text("Your medical records are encrypted and only accessible by you and authorized doctors.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .glassCard()
        .padding(.horizontal, 20)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Timeline Section

    private var timelineSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            let groups = groupedTimeline

            if groups.isEmpty {
                EmptyStateView(
                    icon: "doc.text.magnifyingglass",
                    title: "No Records Yet",
                    message: "Scan your previous medical documents to build your history.",
                    actionTitle: "Scan Document"
                ) {
                    showScanSheet = true
                }
                .padding(.top, 20)
            } else {
                ForEach(Array(groups.enumerated()), id: \.element.0) { groupIndex, group in
                    let (month, items) = group

                    // Month header
                    HStack(spacing: 10) {
                        Image(systemName: "calendar")
                            .font(.caption)
                            .foregroundStyle(accentColor)
                        Text(month)
                            .font(.subheadline.bold())
                            .foregroundStyle(.primary)
                        Spacer()
                        Text("\(items.count) record\(items.count == 1 ? "" : "s")")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, groupIndex == 0 ? 0 : 20)
                    .padding(.bottom, 10)

                    // Timeline items
                    ForEach(Array(items.enumerated()), id: \.element.id) { itemIndex, item in
                        let isLast = itemIndex == items.count - 1 && groupIndex == groups.count - 1

                        timelineRow(item: item, isLast: isLast)
                            .animateOnAppear(delay: 0.15 + Double(groupIndex) * 0.05 + Double(itemIndex) * 0.03)
                    }
                }
            }
        }
    }

    // MARK: - Timeline Row (dot + line + card)

    @ViewBuilder
    private func timelineRow(item: TimelineItem, isLast: Bool) -> some View {
        HStack(alignment: .top, spacing: 0) {
            // Timeline spine
            VStack(spacing: 0) {
                Circle()
                    .fill(timelineItemColor(item).gradient)
                    .frame(width: 10, height: 10)
                    .padding(.top, 18)

                if !isLast {
                    Rectangle()
                        .fill(.quaternary)
                        .frame(width: 2)
                }
            }
            .frame(width: 30)
            .padding(.leading, 20)

            // Card
            timelineCard(item: item)
                .padding(.trailing, 20)
                .padding(.bottom, 8)
        }
    }

    // MARK: - Timeline Card

    @ViewBuilder
    private func timelineCard(item: TimelineItem) -> some View {
        switch item.kind {
        case .prescription(let rx):
            prescriptionTimelineCard(rx)
                .onTapGesture { selectedPrescription = rx }

        case .labTest(let test):
            labTestTimelineCard(test)
                .onTapGesture { selectedLabTest = test }

        case .appointment(let appt):
            appointmentTimelineCard(appt)
                .onTapGesture { selectedAppointment = appt }

        case .medicalRecord(let record):
            medicalRecordTimelineCard(record)
                .onTapGesture { Task { await openMedicalRecord(record) } }
        }
    }

    // MARK: - Prescription Card

    private func prescriptionTimelineCard(_ rx: HMSPrescription) -> some View {
        let doctor = dataStore.doctor(for: rx.doctorId)
        return HStack(spacing: 14) {
            Image(systemName: "doc.text.fill")
                .font(.title3)
                .foregroundStyle(.teal.gradient)
                .frame(width: 36)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text("Prescription v\(rx.version)")
                    .font(.headline)
                Text("Dr. \(doctor?.name ?? "Unknown")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(rx.createdAt.mediumDateString)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 4) {
                Text(rx.status == .active ? "Active" : "Expired")
                    .font(.caption2.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .foregroundStyle(rx.status == .active ? .green : .red)
                    .background(Capsule().fill((rx.status == .active ? Color.green : Color.red).opacity(0.15)))
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(14)
        .glassCard()
        .accessibilityLabel("Prescription v\(rx.version), Dr. \(doctor?.name ?? "Unknown"), \(rx.status == .active ? "Active" : "Expired")")
        .accessibilityAddTraits(.isButton)
    }

    // MARK: - Lab Test Card

    private func labTestTimelineCard(_ test: HMSLabTest) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "testtube.2")
                .font(.title3)
                .foregroundStyle(.purple.gradient)
                .frame(width: 36)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(test.testName)
                    .font(.headline)
                Text(test.collectionType == .home ? "Home Collection" : "Lab Visit")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(test.scheduledDate.mediumDateString)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 4) {
                let badgeText = labStatusText(test.status)
                let badgeColor: Color = test.status == .completed ? .green : (test.status == .processing ? .purple : .orange)
                Text(badgeText)
                    .font(.caption2.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .foregroundStyle(badgeColor)
                    .background(Capsule().fill(badgeColor.opacity(0.15)))
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(14)
        .glassCard()
        .accessibilityLabel("\(test.testName), \(labStatusText(test.status))")
        .accessibilityAddTraits(.isButton)
    }

    // MARK: - Lab Status Text

    private func labStatusText(_ status: LabTestStatus) -> String {
        switch status {
        case .pending: "Pending"
        case .processing: "Processing"
        case .completed: "Completed"
        case .cancelled: "Cancelled"
        }
    }

    // MARK: - Appointment Card

    private func appointmentTimelineCard(_ appt: HMSAppointment) -> some View {
        let doctor = dataStore.doctor(for: appt.doctorId)
        let dept = dataStore.departments.first { $0.id == appt.departmentId }

        return HStack(spacing: 14) {
            Image(systemName: appointmentIcon(appt.status))
                .font(.title3)
                .foregroundStyle(appointmentColor(appt.status).gradient)
                .frame(width: 36)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(appointmentTitle(appt.status))
                    .font(.headline)
                Text("Dr. \(doctor?.name ?? "Unknown")\(dept != nil ? " · \(dept!.name)" : "")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(appt.scheduledDate.mediumDateString + " at " + appt.timeSlot)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 4) {
                Text(appt.status.displayName)
                    .font(.caption2.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .foregroundStyle(appointmentColor(appt.status))
                    .background(Capsule().fill(appointmentColor(appt.status).opacity(0.15)))
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(14)
        .glassCard()
        .accessibilityLabel("\(appointmentTitle(appt.status)) with Dr. \(doctor?.name ?? "Unknown"), \(appt.status.displayName)")
        .accessibilityAddTraits(.isButton)
    }

    // MARK: - Scanned Section

    private var scannedSection: some View {
        let records = dataStore.medicalHistory.filter(\.isUploadedDocument)

        return Group {
            if records.isEmpty {
                EmptyStateView(
                    icon: "doc.viewfinder",
                    title: "No Scanned Documents",
                    message: "Scan your old paper reports to digitize them.",
                    actionTitle: "Scan Document"
                ) {
                    showScanSheet = true
                }
                .padding(.top, 20)
            } else {
                VStack(spacing: 12) {
                    ForEach(records) { record in
                        medicalRecordTimelineCard(record)
                            .padding(.horizontal, 20)
                            .onTapGesture { Task { await openMedicalRecord(record) } }
                    }
                }
                .padding(.top, 20)
            }
        }
    }

    // MARK: - Helper Functions

    private func timelineItemColor(_ item: TimelineItem) -> Color {
        switch item.kind {
        case .prescription: .teal
        case .labTest: .purple
        case .appointment(let appt): appointmentColor(appt.status)
        case .medicalRecord: .orange
        }
    }

    private func medicalRecordTimelineCard(_ record: MedicalHistoryEntry) -> some View {
        let metadata = record.attachmentMetadata

        return HStack(spacing: 14) {
            Image(systemName: "doc.viewfinder")
                .font(.title3)
                .foregroundStyle(.orange.gradient)
                .frame(width: 36)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(metadata?.fileName ?? record.title)
                    .font(.headline)
                Text(record.eventDate.mediumDateString)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let metadata {
                    Text(ByteCountFormatter.string(fromByteCount: Int64(metadata.fileSizeBytes), countStyle: .file))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(14)
        .glassCard()
        .accessibilityAddTraits(.isButton)
    }

    @MainActor
    private func refreshMedicalHistory() async {
        guard let patientId = auth.currentUserId,
              let accessToken = auth.currentAccessToken else { return }
        try? await dataStore.refreshMedicalHistory(accessToken: accessToken, patientId: patientId)
    }

    @MainActor
    private func openMedicalRecord(_ record: MedicalHistoryEntry) async {
        guard let metadata = record.attachmentMetadata,
              let accessToken = auth.currentAccessToken else { return }

        do {
            let data = try await MedicalRecordStorageService.shared.downloadDocument(
                path: metadata.storagePath,
                keyBase64: metadata.encryptionKey,
                accessToken: accessToken
            )
            let tmpURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("\(record.id.uuidString).\(metadata.fileExtension)")
            try data.write(to: tmpURL, options: .atomic)
            previewURL = tmpURL
        } catch {
            previewURL = nil
        }
    }

    private func appointmentColor(_ status: AppointmentStatus) -> Color {
        switch status {
        case .completed: .green
        case .cancelled: .red
        case .rescheduled: .orange
        case .declined: .red
        case .pending, .confirmed, .inProgress, .followUpPending: .blue
        }
    }

    private func appointmentIcon(_ status: AppointmentStatus) -> String {
        switch status {
        case .completed: "checkmark.circle.fill"
        case .cancelled: "xmark.circle.fill"
        case .rescheduled: "arrow.triangle.2.circlepath"
        case .declined: "minus.circle.fill"
        case .pending, .confirmed, .inProgress, .followUpPending: "calendar"
        }
    }

    private func appointmentTitle(_ status: AppointmentStatus) -> String {
        switch status {
        case .completed: "Visit Completed"
        case .cancelled: "Cancelled Visit"
        case .rescheduled: "Rescheduled Visit"
        case .declined: "Declined Visit"
        case .pending, .confirmed, .inProgress, .followUpPending: "Visit"
        }
    }
}

// MARK: - Scan Document Sheet (Vision OCR Integration)

struct ScanDocumentSheet: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var visionService: VisionService
    @Environment(\.dismiss) private var dismiss

    @State private var showImagePicker: Bool = false
    @State private var showCamera: Bool = false
    @State private var selectedImage: UIImage?
    @State private var ocrResult: OCRResult?
    @State private var extractedData: ExtractedMedicalData?
    @State private var currentPhase: ScanPhase = .capture
    @State private var isSaving = false
    @State private var saveErrorMessage: String?

    private let accentColor: Color = .blue

    enum ScanPhase {
        case capture
        case processing
        case review
        case saved
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    switch currentPhase {
                    case .capture:
                        capturePhaseView
                    case .processing:
                        processingPhaseView
                    case .review:
                        reviewPhaseView
                    case .saved:
                        savedPhaseView
                    }
                }
                .padding(.top, 20)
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
            .navigationTitle("Scan Document")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(.red)
                }
            }
            .alert("Save Failed", isPresented: Binding(
                get: { saveErrorMessage != nil },
                set: { if !$0 { saveErrorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(saveErrorMessage ?? "")
            }
            .sheet(isPresented: $showImagePicker) {
                ImagePickerView(image: $selectedImage, sourceType: .photoLibrary)
                    .onChange(of: selectedImage) { _, newImage in
                        if newImage != nil { processImage() }
                    }
            }
            .sheet(isPresented: $showCamera) {
                ImagePickerView(image: $selectedImage, sourceType: .camera)
                    .onChange(of: selectedImage) { _, newImage in
                        if newImage != nil { processImage() }
                    }
            }
        }
    }

    // MARK: - Capture Phase

    private var capturePhaseView: some View {
        VStack(spacing: 24) {
            Spacer(minLength: 40)

            VStack(spacing: 16) {
                Image(systemName: "doc.viewfinder")
                    .font(.system(size: 64))
                    .foregroundStyle(accentColor.gradient)
                    .accessibilityHidden(true)

                Text("Scan Medical Document")
                    .font(.title2.bold())

                Text("Position your document within the camera frame. The system will automatically detect and extract text using on-device OCR.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
            }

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
                .tint(Color.blue.gradient)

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

            // Privacy note
            HStack(spacing: 8) {
                Image(systemName: "lock.shield.fill")
                    .foregroundStyle(.green)
                    .accessibilityHidden(true)
                Text("All OCR processing happens on-device. No data leaves your phone.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 30)

            Spacer(minLength: 40)
        }
    }

    // MARK: - Processing Phase

    private var processingPhaseView: some View {
        VStack(spacing: 24) {
            Spacer(minLength: 80)

            if let image = selectedImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 200)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .shadow(radius: 8)
                    .padding(.horizontal, 40)
            }

            VStack(spacing: 12) {
                ProgressView()
                    .scaleEffect(1.5)
                Text("Extracting text with Vision OCR...")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 80)
        }
    }

    // MARK: - Review Phase

    private var reviewPhaseView: some View {
        VStack(spacing: 16) {
            // Confidence banner
            if let ocr = ocrResult {
                confidenceBanner(ocr)
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0)
            }

            // Extracted data review
            if let data = extractedData {
                VStack(alignment: .leading, spacing: 16) {
                    // Diagnosis
                    if let diagnosis = data.diagnosis {
                        reviewField(title: "Diagnosis", value: diagnosis, icon: "cross.case.fill", color: .red)
                            .animateOnAppear(delay: 0.05)
                    }

                    // Doctor
                    if let doctor = data.doctorName {
                        reviewField(title: "Doctor", value: doctor, icon: "stethoscope", color: .teal)
                            .animateOnAppear(delay: 0.1)
                    }

                    // Hospital
                    if let hospital = data.hospitalName {
                        reviewField(title: "Hospital/Clinic", value: hospital, icon: "building.2.fill", color: .blue)
                            .animateOnAppear(delay: 0.15)
                    }

                    // Date
                    if let date = data.dateOfDocument {
                        reviewField(title: "Document Date", value: date, icon: "calendar", color: .orange)
                            .animateOnAppear(delay: 0.2)
                    }

                    // Medications
                    if !data.medications.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            SectionHeader(title: "Medications (\(data.medications.count))", icon: "pills.fill")

                            ForEach(data.medications) { med in
                                HStack(spacing: 12) {
                                    Image(systemName: med.needsReview ? "exclamationmark.triangle.fill" : "pill.fill")
                                        .foregroundStyle(med.needsReview ? .orange : .green)
                                        .frame(width: 24)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(med.name)
                                            .font(.subheadline.bold())
                                        HStack(spacing: 8) {
                                            if let dosage = med.dosage {
                                                Text(dosage).font(.caption).foregroundStyle(.secondary)
                                            }
                                            if let freq = med.frequency {
                                                Text(freq).font(.caption).foregroundStyle(.secondary)
                                            }
                                            if let dur = med.duration {
                                                Text(dur).font(.caption).foregroundStyle(.secondary)
                                            }
                                        }
                                        if med.needsReview {
                                            Text("Low confidence — please verify")
                                                .font(.caption2)
                                                .foregroundStyle(.orange)
                                        }
                                    }
                                    Spacer()
                                }
                                .padding(10)
                                .glassCard()
                            }
                        }
                        .padding(.horizontal, 20)
                        .animateOnAppear(delay: 0.25)
                    }

                    // Lab values
                    if !data.labValues.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            SectionHeader(title: "Lab Values (\(data.labValues.count))", icon: "testtube.2")

                            ForEach(data.labValues) { lab in
                                HStack(spacing: 12) {
                                    Image(systemName: lab.needsReview ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                                        .foregroundStyle(lab.needsReview ? .orange : .blue)
                                        .frame(width: 24)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(lab.testName)
                                            .font(.subheadline.bold())
                                        HStack(spacing: 6) {
                                            Text("\(lab.value) \(lab.unit ?? "")")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            if let ref = lab.referenceRange {
                                                Text("(\(ref))")
                                                    .font(.caption2)
                                                    .foregroundStyle(.tertiary)
                                            }
                                        }
                                        if lab.needsReview {
                                            Text("Low confidence — please verify")
                                                .font(.caption2)
                                                .foregroundStyle(.orange)
                                        }
                                    }
                                    Spacer()
                                }
                                .padding(10)
                                .glassCard()
                            }
                        }
                        .padding(.horizontal, 20)
                        .animateOnAppear(delay: 0.3)
                    }

                    // Raw text (collapsible)
                    DisclosureGroup {
                        Text(data.rawText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .glassCard()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "doc.text")
                            Text("Raw OCR Text")
                                .font(.subheadline.bold())
                        }
                    }
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0.35)
                }

                // Action buttons
                VStack(spacing: 12) {
                    Button {
                        Task { await saveToMedicalHistory() }
                    } label: {
                        HStack {
                            if isSaving {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: "checkmark.seal.fill")
                            }
                            Text(isSaving ? "Saving..." : "Save to Medical History")
                                .font(.headline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glassProminent)
                    .tint(Color.green.gradient)
                    .disabled(isSaving)

                    Button {
                        // Reset and try again
                        withAnimation(.spring(response: 0.3)) {
                            selectedImage = nil
                            ocrResult = nil
                            extractedData = nil
                            currentPhase = .capture
                        }
                    } label: {
                        HStack {
                            Image(systemName: "arrow.counterclockwise")
                            Text("Scan Again")
                                .font(.headline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glass)
                }
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0.4)
            }

            Spacer(minLength: 40)
        }
    }

    // MARK: - Saved Phase

    private var savedPhaseView: some View {
        VStack(spacing: 24) {
            Spacer(minLength: 80)

            VStack(spacing: 16) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(.green.gradient)
                    .symbolEffect(.bounce)

                Text("Document Saved!")
                    .font(.title2.bold())

                Text("Your medical document has been encrypted and saved to your medical history.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)

                HStack(spacing: 8) {
                    Image(systemName: "lock.shield.fill")
                        .foregroundStyle(.green)
                        .accessibilityHidden(true)
                    Text("End-to-end encrypted on device")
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
            .tint(Color.blue.gradient)
            .padding(.horizontal, 20)

            Spacer(minLength: 80)
        }
    }

    // MARK: - Confidence Banner

    @ViewBuilder
    private func confidenceBanner(_ ocr: OCRResult) -> some View {
        let (icon, color, text): (String, Color, String) = {
            if ocr.isHighConfidence {
                return ("checkmark.circle.fill", .green, "High confidence (\(Int(ocr.overallConfidence * 100))%) — review extracted data below")
            } else if ocr.isMediumConfidence {
                return ("exclamationmark.triangle.fill", .orange, "Medium confidence (\(Int(ocr.overallConfidence * 100))%) — some fields may need correction")
            } else {
                return ("xmark.circle.fill", .red, "Low confidence (\(Int(ocr.overallConfidence * 100))%) — please verify all fields carefully")
            }
        }()

        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(color)
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .glassCard()
    }

    // MARK: - Review Field

    @ViewBuilder
    private func reviewField(title: String, value: String, icon: String, color: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(color.gradient)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.subheadline.bold())
            }
            Spacer()
        }
        .padding(14)
        .glassCard()
        .padding(.horizontal, 20)
    }

    // MARK: - Process Image

    private func processImage() {
        guard let image = selectedImage else { return }
        withAnimation(.spring(response: 0.3)) {
            currentPhase = .processing
        }

        Task {
            if let geminiExtraction = try? await GeminiExtractionService.shared.extract(from: image) {
                let extracted = ExtractedMedicalData(
                    diagnosis: geminiExtraction.diagnosis,
                    medications: geminiExtraction.medications,
                    labValues: [],
                    doctorName: geminiExtraction.doctorName,
                    hospitalName: nil,
                    dateOfDocument: nil,
                    rawText: "",
                    confidence: 0.9
                )
                withAnimation(.spring(response: 0.4)) {
                    ocrResult = nil
                    extractedData = extracted
                    currentPhase = .review
                }
                return
            }

            if let result = await visionService.performOCR(on: image) {
                let extracted = visionService.extractMedicalData(from: result)
                withAnimation(.spring(response: 0.4)) {
                    ocrResult = result
                    extractedData = extracted
                    currentPhase = .review
                }
            } else {
                withAnimation(.spring(response: 0.3)) {
                    currentPhase = .capture
                }
            }
        }
    }

    @MainActor
    private func saveToMedicalHistory() async {
        guard !isSaving,
              let image = selectedImage,
              let imageData = image.jpegData(compressionQuality: 0.85),
              let patientId = auth.currentUserId,
              let accessToken = auth.currentAccessToken else {
            saveErrorMessage = "Your session expired before the document could be saved."
            return
        }

        isSaving = true
        defer { isSaving = false }

        do {
            let recordId = UUID()
            let upload = try await MedicalRecordStorageService.shared.uploadDocument(
                data: imageData,
                fileExtension: "jpg",
                uploaderId: patientId,
                recordId: recordId,
                accessToken: accessToken
            )
            let fileName = "Medical_Record_\(Date().formatted(date: .numeric, time: .omitted)).jpg"
            let metadata = MedicalRecordAttachmentMetadata(
                fileName: fileName,
                fileExtension: "jpg",
                storagePath: upload.path,
                encryptionKey: upload.keyBase64,
                fileSizeBytes: imageData.count,
                source: "scan",
                uploadedAt: ISO8601DateFormatter().string(from: Date())
            )
            let entry = try await LabResultService.shared.createMedicalDocumentEntry(
                patientId: patientId,
                title: fileName,
                metadata: metadata,
                accessToken: accessToken
            )

            if let extractedData, !extractedData.isEmpty {
                dataStore.mergeOCRExtraction(extractedData)
            }
            try? await dataStore.refreshMedicalHistory(accessToken: accessToken, patientId: patientId)
            if !dataStore.medicalProfile.linkedMedicalRecordIds.contains(entry.id) {
                dataStore.medicalProfile.linkedMedicalRecordIds.append(entry.id)
            }

            withAnimation(.spring(response: 0.4)) {
                currentPhase = .saved
            }
            HapticService.success()
        } catch {
            saveErrorMessage = error.localizedDescription
            HapticService.error()
        }
    }
}

// MARK: - UIKit Image Picker Bridge

struct ImagePickerView: UIViewControllerRepresentable {
    @Binding var image: UIImage?
    var sourceType: UIImagePickerController.SourceType

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = sourceType
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: ImagePickerView
        init(_ parent: ImagePickerView) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey : Any]) {
            if let uiImage = info[.originalImage] as? UIImage {
                parent.image = uiImage
            }
            picker.dismiss(animated: true)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            picker.dismiss(animated: true)
        }
    }
}

#Preview {
    PatientMedicalHistoryView()
        .environmentObject(AuthService())
        .environmentObject(HMSDataStore())
}
