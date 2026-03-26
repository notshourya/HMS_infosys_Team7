//
//  DoctorPatientRecordsView.swift
//  HMS
//
//  Hospital Management System — Doctor Patient Records View
//

import SwiftUI
import QuickLook

struct DoctorPatientRecordsView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService

    let patient: HMSPatient
    @State private var requestingAccessForTest: UUID? = nil
    @State private var accessRequestReason: String = ""
    @State private var showAccessRequestSheet: HMSLabTest? = nil

    @State private var selectedTab: RecordTab = .overview
    @State private var showLabResultDetail: HMSLabTest? = nil
    private let accentColor: Color = .teal

    // Patient-specific lab data (fetched on appear since dataStore holds doctor's own data)
    @State private var patientLabTests: [HMSLabTest] = []
    @State private var patientLabResults: [HMSLabResult] = []
    @State private var isLoadingLabData = false

    // Show prescription detail / new prescription
    @State private var showPrescriptionDetail: HMSPrescription? = nil
    @State private var showNewPrescription = false

    enum RecordTab: String, CaseIterable {
        case overview = "Overview"
        case prescriptions = "Prescriptions"
        case labResults = "Lab Results"
        case history = "History"

        var icon: String {
            switch self {
            case .overview: "person.text.rectangle"
            case .prescriptions: "doc.text.fill"
            case .labResults: "testtube.2"
            case .history: "clock.arrow.circlepath"
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                // MARK: - Patient Header
                VStack(spacing: 14) {
                    ProfileAvatarView(
                        initials: patient.initials,
                        size: 72,
                        color: .blue
                    )
                    Text(patient.fullName)
                        .font(.title2.bold())
                    HStack(spacing: 16) {
                        Label("\(patient.age)y • \(patient.gender)", systemImage: "person.fill")
                        if let blood = patient.bloodType {
                            Label(blood, systemImage: "drop.fill")
                                .foregroundStyle(.red)
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 20)
                .padding(.bottom, 8)
                .animateOnAppear(delay: 0)


                // MARK: - Content
                switch selectedTab {
                case .overview:
                    overviewSection
                case .prescriptions:
                    prescriptionsSection
                case .labResults:
                    labResultsSection
                case .history:
                    historySection
                }

                Spacer(minLength: 40)
            }
            .padding(.top, 10)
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
        .navigationTitle("Patient Record")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                tabActionButton
                tabSwitcherMenu
            }
        }
        .sheet(item: $showAccessRequestSheet) { test in
            LabResultAccessRequestSheet(test: test, patient: patient)
        }
        .sheet(item: $showLabResultDetail) { test in
            DoctorLabResultDetailSheet(test: test, patient: patient)
        }
        .sheet(isPresented: $showNewPrescription) {
            PrescriptionUploadView(patient: patient)
        }
        .sheet(item: $showPrescriptionDetail) { rx in
            PrescriptionVersionHistoryView(prescription: rx)
        }
        .task {
            await fetchPatientLabData()
        }
    }

    // MARK: - Tab Action Button

    @ViewBuilder
    private var tabActionButton: some View {
        switch selectedTab {
        case .overview:
            EmptyView()
        case .prescriptions:
            Button { showNewPrescription = true } label: {
                Image(systemName: "plus.circle")
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(accentColor)
            }
        case .labResults:
            Button {
                Task { await fetchPatientLabData() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(accentColor)
            }
        case .history:
            EmptyView()
        }
    }

    // MARK: - Tab Switcher Menu

    private var tabSwitcherMenu: some View {
        Menu {
            ForEach(RecordTab.allCases, id: \.self) { tab in
                Button {
                    withAnimation(.spring(response: 0.3)) { selectedTab = tab }
                } label: {
                    Label(tab.rawValue, systemImage: tab.icon)
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: selectedTab.icon)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2)
            }
            .foregroundStyle(accentColor)
        }
    }

    // MARK: - Fetch Patient Lab Data

    @MainActor
    private func fetchPatientLabData() async {
        guard let accessToken = auth.currentAccessToken else { return }
        isLoadingLabData = true
        do {
            async let testsFetch = LabResultService.shared.fetchLabTests(patientId: patient.id, accessToken: accessToken)
            async let resultsFetch = LabResultService.shared.fetchLabResultSummaries(patientId: patient.id, accessToken: accessToken)
            let (tests, results) = try await (testsFetch, resultsFetch)
            patientLabTests = tests
            patientLabResults = results
        } catch {
            // Silently fail — RLS may block access
        }
        isLoadingLabData = false
    }

    // MARK: - Overview

    private var overviewSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Recent Appointments
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Recent Appointments", icon: "calendar")
                    .padding(.horizontal, 20)

                let recentAppts = dataStore.appointmentsForPatient(patient.id)
                    .sorted { $0.scheduledDate > $1.scheduledDate }
                    .prefix(3)

                if recentAppts.isEmpty {
                    Text("No recent appointments")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding()
                } else {
                    ForEach(Array(recentAppts)) { appt in
                        HStack(spacing: 12) {
                            Image(systemName: appt.status.icon)
                                .foregroundStyle(accentColor.gradient)
                                .frame(width: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(appt.scheduledDate.mediumDateString)
                                    .font(.subheadline.bold())
                                Text("\(appt.timeSlot) • \(appt.status.displayName)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(14)
                        .glassCard()
                        .padding(.horizontal, 20)
                    }
                }
            }
            .animateOnAppear(delay: 0.2)

            // Consent Status
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Consent Status", icon: "hand.raised.fill")
                    .padding(.horizontal, 20)

                HStack(spacing: 12) {
                    Image(systemName: "lock.shield.fill")
                        .font(.title3)
                        .foregroundStyle(.green.gradient)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Access Granted")
                            .font(.subheadline.bold())
                        Text("Patient has shared medical records with you")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(14)
                .glassCard()
                .padding(.horizontal, 20)
            }
            .animateOnAppear(delay: 0.25)
        }
    }

    // MARK: - Prescriptions

    private var prescriptionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Prescriptions", icon: "doc.text.fill")
                .padding(.horizontal, 20)

            let rxs = dataStore.prescriptionsForPatient(patient.id)

            if rxs.isEmpty {
                EmptyStateView(
                    icon: "doc.text",
                    title: "No Prescriptions",
                    message: "No prescriptions on file for this patient."
                )
            } else {
                ForEach(rxs) { rx in
                    let doctor = dataStore.doctor(for: rx.doctorId)
                    Button {
                        showPrescriptionDetail = rx
                    } label: {
                        HStack(spacing: 12) {
                            VStack(spacing: 4) {
                                Image(systemName: "doc.text.fill")
                                    .font(.title3)
                                    .foregroundStyle(rx.status == .active ? accentColor.gradient : Color.gray.gradient)
                            }
                            .frame(width: 36)

                            VStack(alignment: .leading, spacing: 4) {
                                Text("Prescription v\(rx.version)")
                                    .font(.headline)
                                Text("By Dr. \(doctor?.name ?? "Unknown")")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text("Valid until: \(rx.validUntil.mediumDateString)")
                                    .font(.caption)
                                    .foregroundStyle(rx.status == .expired ? .red : .secondary)
                            }

                            Spacer()

                            Text(rx.status.rawValue.capitalized)
                                .font(.caption2.bold())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    Capsule().fill(rx.status == .active ? Color.green.opacity(0.2) : Color.gray.opacity(0.2))
                                )

                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(14)
                        .glassCard()
                        .padding(.horizontal, 20)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .animateOnAppear(delay: 0.15)
    }

    // MARK: - Lab Results

    private var labResultsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Shared Lab Results", icon: "testtube.2")
                .padding(.horizontal, 20)

            if isLoadingLabData {
                HStack(spacing: 10) {
                    ProgressView().scaleEffect(0.8)
                    Text("Loading lab results…").font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(20)
            }

            let tests = patientLabTests
                .filter { test in
                    // Only show completed results that were shared with this doctor
                    test.status == .completed &&
                    test.sendToDoctor &&
                    patientLabResults.contains { $0.labTestId == test.id && $0.doctorKey != nil }
                }
                .sorted { $0.scheduledDate > $1.scheduledDate }

            if tests.isEmpty && !isLoadingLabData {
                EmptyStateView(
                    icon: "testtube.2",
                    title: "No Shared Results",
                    message: "No lab results have been shared with you for this patient."
                )
            } else {
                ForEach(tests) { test in
                    let result = patientLabResults.first { $0.labTestId == test.id }
                    let myRequests = dataStore.labResultAccessRequests.filter {
                        $0.labTestId == test.id && $0.doctorId == (auth.currentUserId ?? UUID())
                    }
                    let isApproved = myRequests.contains { $0.status == .approved }
                    let isPending  = myRequests.contains { $0.status == .pending }

                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            Image(systemName: labTestIcon(test.status))
                                .font(.title3)
                                .foregroundStyle(labTestColor(test.status).gradient)
                                .frame(width: 36)

                            VStack(alignment: .leading, spacing: 4) {
                                Text(test.testName)
                                    .font(.headline)
                                Text(test.scheduledDate.mediumDateString)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            VStack(alignment: .trailing, spacing: 2) {
                                Text(test.status.rawValue.replacingOccurrences(of: "_", with: " ").capitalized)
                                    .font(.caption2.bold())
                                    .foregroundStyle(labTestColor(test.status))
                                Text(test.collectionType == .home ? "Home" : "Lab")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        // Result access section
                        if result != nil {
                            Divider()
                            if isApproved || (test.sendToDoctor && result?.doctorKey != nil) {
                                // Tap to view full results
                                Button {
                                    showLabResultDetail = test
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(.green)
                                            .font(.caption)
                                        if let params = result?.resultSummary, !params.isEmpty {
                                            Text("\(params.count) parameters — \(params.filter { $0.flag == .high || $0.flag == .low || $0.flag == .critical }.count) abnormal")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        } else if result?.isEncrypted == true {
                                            Text("Encrypted results available")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Text("View")
                                            .font(.caption.bold())
                                            .foregroundStyle(.teal)
                                        Image(systemName: "chevron.right")
                                            .font(.caption2.bold())
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                .buttonStyle(.plain)
                            } else if isPending {
                                HStack(spacing: 6) {
                                    ProgressView().scaleEffect(0.7)
                                    Text("Access request pending patient approval")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            } else {
                                // Can request access
                                Button {
                                    showAccessRequestSheet = test
                                } label: {
                                    HStack {
                                        Image(systemName: "person.badge.key.fill")
                                        Text("Request Result Access")
                                            .font(.caption.bold())
                                    }
                                    .foregroundStyle(.orange)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Capsule().fill(Color.orange.opacity(0.12)))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(14)
                    .glassCard()
                    .padding(.horizontal, 20)
                }
            }
        }
        .animateOnAppear(delay: 0.15)
    }

    // MARK: - History

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Medical Timeline", icon: "clock.arrow.circlepath")
                .padding(.horizontal, 20)

            let events = buildTimeline()

            if events.isEmpty {
                EmptyStateView(
                    icon: "doc.text.magnifyingglass",
                    title: "No History",
                    message: "No medical history available for this patient yet."
                )
            } else {
                ForEach(Array(events.enumerated()), id: \.element.id) { index, event in
                    HStack(alignment: .top, spacing: 14) {
                        // Timeline indicator
                        VStack(spacing: 0) {
                            Circle()
                                .fill(event.color.gradient)
                                .frame(width: 10, height: 10)
                            if index < events.count - 1 {
                                Rectangle()
                                    .fill(Color.secondary.opacity(0.2))
                                    .frame(width: 2)
                                    .frame(minHeight: 40)
                            }
                        }
                        .frame(width: 10)
                        .padding(.top, 5)

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Image(systemName: event.icon)
                                    .font(.caption)
                                    .foregroundStyle(event.color.gradient)
                                Text(event.title)
                                    .font(.subheadline.bold())
                                Spacer()
                                Text(event.date.mediumDateString)
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                            Text(event.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .glassCard()
                    }
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0.1 + Double(index) * 0.04)
                }
            }
        }
        .animateOnAppear(delay: 0.15)
    }

    // MARK: - Timeline Builder

    private struct TimelineEvent: Identifiable {
        let id = UUID()
        let date: Date
        let icon: String
        let title: String
        let detail: String
        let color: Color
    }

    private func buildTimeline() -> [TimelineEvent] {
        var events: [TimelineEvent] = []

        // Appointments
        for appt in dataStore.appointmentsForPatient(patient.id) {
            let doctor = dataStore.doctor(for: appt.doctorId)
            events.append(TimelineEvent(
                date: appt.scheduledDate,
                icon: "calendar",
                title: "Appointment — \(appt.status.displayName)",
                detail: "With Dr. \(doctor?.name ?? "Unknown") • \(appt.timeSlot)\(appt.reasonText.map { " — \($0)" } ?? "")",
                color: .blue
            ))
        }

        // Prescriptions
        for rx in dataStore.prescriptionsForPatient(patient.id) {
            let doctor = dataStore.doctor(for: rx.doctorId)
            events.append(TimelineEvent(
                date: rx.createdAt,
                icon: "doc.text.fill",
                title: "Prescription v\(rx.version)",
                detail: "By Dr. \(doctor?.name ?? "Unknown") • Valid until \(rx.validUntil.mediumDateString) • \(rx.status.rawValue.capitalized)",
                color: .teal
            ))
        }

        // Lab Tests (only results shared with doctor)
        for test in patientLabTests.filter({ $0.sendToDoctor }) {
            events.append(TimelineEvent(
                date: test.scheduledDate,
                icon: "testtube.2",
                title: test.testName,
                detail: "\(test.status.rawValue.replacingOccurrences(of: "_", with: " ").capitalized) • \(test.collectionType == .home ? "Home collection" : "Lab visit")",
                color: .purple
            ))
        }

        return events.sorted { $0.date > $1.date }
    }

    // MARK: - Helpers

    private func labTestIcon(_ status: LabTestStatus) -> String {
        switch status {
        case .pending: "clock.fill"
        case .processing: "gearshape.2.fill"
        case .completed: "checkmark.circle.fill"
        case .cancelled: "xmark.circle.fill"
        }
    }

    private func labTestColor(_ status: LabTestStatus) -> Color {
        switch status {
        case .pending: .blue
        case .processing: .purple
        case .completed: .green
        case .cancelled: .red
        }
    }
}

// MARK: - Doctor Lab Result Detail Sheet

struct DoctorLabResultDetailSheet: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var cryptoService: CryptoService
    @Environment(\.dismiss) private var dismiss

    let test: HMSLabTest
    let patient: HMSPatient

    @EnvironmentObject var pdfExportService: PDFExportService

    // Decryption state
    @State private var fullResult: HMSLabResult?
    @State private var decryptedTemplate: LabReportTemplate?
    @State private var isDecrypting = false
    @State private var decryptError: String?
    @State private var hasLoggedView = false

    // PDF QuickLook
    @State private var pdfPreviewURL: URL?
    @State private var isLoadingPDF = false
    @State private var decryptedPDFData: Data?
    @State private var pdfError: String?

    // Fetched lab result (doctor may not have it in dataStore)
    @State private var fetchedLabResult: HMSLabResult?

    // Doctor Notes
    @State private var doctorNotes: [DoctorLabNote] = []
    @State private var decryptedNotes: [UUID: String] = [:]
    @State private var isLoadingNotes = false
    @State private var showNoteEditor = false
    @State private var noteText = ""
    @State private var isSavingNote = false
    @State private var noteError: String?

    /// Resolve the lab result from fetched or dataStore fallback
    private var labResult: HMSLabResult? {
        fetchedLabResult ?? dataStore.labResults.first { $0.labTestId == test.id }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // Patient + Test header
                    VStack(spacing: 12) {
                        ProfileAvatarView(initials: patient.initials, size: 56, color: .blue)
                        Text(patient.fullName).font(.headline)
                        Text(test.testName).font(.title2.bold())
                        Text(test.scheduledDate.mediumDateString)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .glassCard()
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0)

                    // Results
                    if isDecrypting {
                        HStack(spacing: 10) {
                            ProgressView().scaleEffect(0.8)
                            Text("Decrypting results…").font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(16)
                        .glassCard()
                        .padding(.horizontal, 20)
                    } else if let template = decryptedTemplate {
                        // Report metadata header
                        doctorReportMetadataHeader(template: template)
                            .animateOnAppear(delay: 0.05)

                        // Summary cards
                        doctorSummaryCards(template: template)
                            .animateOnAppear(delay: 0.08)

                        // Imaging or parametric results
                        if LabPanelLibrary.isImaging(test.testName) {
                            doctorImagingView(template: template)
                                .animateOnAppear(delay: 0.1)
                        } else {
                            ForEach(template.sections) { section in
                                doctorParameterTableSection(section: section)
                            }
                            .animateOnAppear(delay: 0.1)
                        }

                        // E2EE badge
                        HStack(spacing: 6) {
                            Image(systemName: "lock.shield.fill").font(.caption).foregroundStyle(.green)
                            Text("Decrypted on-device — end-to-end encrypted")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 20)

                        // PDF button — inside decryption success only if decryptedTemplate shown
                        // (actual shared button is rendered outside this block below)

                        // Doctor Notes section
                        doctorNotesEditorSection
                            .animateOnAppear(delay: 0.2)

                    } else if let decryptError {
                        // Fallback to legacy
                        if let params = labResult?.resultSummary, !params.isEmpty {
                            legacyDoctorResultsView(parameters: params)
                        } else {
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                                Text(decryptError).font(.caption).foregroundStyle(.secondary)
                            }
                            .padding(16)
                            .glassCard()
                            .padding(.horizontal, 20)
                        }
                    }

                    // Attachment button — always shown when pdfStoragePath is available,
                    // regardless of whether structured decryption succeeded
                    if labResult?.pdfStoragePath != nil {
                        VStack(spacing: 8) {
                            Button {
                                Task { await loadPDF() }
                            } label: {
                                HStack {
                                    if isLoadingPDF { ProgressView().tint(.white) }
                                    else { Image(systemName: attachmentIcon) }
                                    Text(isLoadingPDF ? "Loading…" : "View Attached File")
                                        .font(.headline.weight(.semibold))
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .controlSize(.large)
                            .buttonStyle(.glassProminent)
                            .tint(Color.blue.gradient)
                            .disabled(isLoadingPDF)
                            .padding(.horizontal, 20)
                            .animateOnAppear(delay: 0.15)

                            if let err = pdfError {
                                HStack(spacing: 6) {
                                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                                    Text(err).font(.caption2).foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 20)
                            }
                        }
                    }

                    Spacer(minLength: 40)
                }
                .padding(.top, 10)
            }
            .background {
                RadialGradient(
                    colors: [Color.teal.opacity(0.12), Color(.systemGroupedBackground)],
                    center: .top, startRadius: 10, endRadius: 1000
                )
                .ignoresSafeArea()
            }
            .navigationTitle("Lab Result")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if decryptedTemplate != nil {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            Task { await exportPDF() }
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .quickLookPreview($pdfPreviewURL)
            .task {
                // Fetch the lab result directly (doctor's dataStore may not have it)
                if fetchedLabResult == nil, let token = auth.currentAccessToken {
                    fetchedLabResult = try? await LabResultService.shared.fetchLabResult(
                        labTestId: test.id, accessToken: token
                    )
                }
                await decryptResult()
                await loadDoctorNotes()
                // Auto-load attachment if available
                if labResult?.pdfStoragePath != nil, decryptedPDFData == nil {
                    await loadPDF()
                }
            }
        }
    }

    // MARK: - Summary Cards

    @ViewBuilder
    private func doctorSummaryCards(template: LabReportTemplate) -> some View {
        let allParams = template.allParameters
        let normalCount = allParams.filter { !$0.flag.isAbnormal }.count
        let abnormalCount = template.abnormalCount
        let criticalCount = allParams.filter { $0.flag == .critical || $0.flag == .positive || $0.flag == .reactive }.count

        HStack(spacing: 10) {
            DashboardStatPill(icon: "checkmark.circle.fill", label: "Normal",
                              value: "\(normalCount)", color: .green)
            DashboardStatPill(icon: "exclamationmark.triangle.fill", label: "Abnormal",
                              value: "\(abnormalCount)",
                              color: abnormalCount > 0 ? .orange : .green)
            if criticalCount > 0 {
                DashboardStatPill(icon: "exclamationmark.octagon.fill", label: "Critical",
                                  value: "\(criticalCount)", color: .red)
            }
        }
        .padding(.horizontal, 20)
    }

    // MARK: - Report Metadata Header

    @ViewBuilder
    private func doctorReportMetadataHeader(template: LabReportTemplate) -> some View {
        let hasMetadata = template.labName != nil || template.labNumber != nil ||
            template.department != nil || template.reportedBy != nil ||
            template.verifiedBy != nil || template.pathologist != nil

        if hasMetadata {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "building.2.fill").foregroundStyle(.blue.gradient)
                    Text(template.labName ?? template.panelName)
                        .font(.subheadline.bold())
                    Spacer()
                    if let dept = template.department {
                        Text(dept)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.blue.opacity(0.1)))
                    }
                }

                let metaRows: [(String, String?)] = [
                    ("Lab No.", template.labNumber),
                    ("Technician", template.reportedBy),
                    ("Verified By", template.verifiedBy),
                    ("Pathologist", template.pathologist),
                ]
                let visibleRows = metaRows.filter { $0.1 != nil }

                if !visibleRows.isEmpty {
                    Divider()
                    LazyVGrid(columns: [
                        GridItem(.flexible(), alignment: .leading),
                        GridItem(.flexible(), alignment: .leading)
                    ], spacing: 6) {
                        ForEach(visibleRows, id: \.0) { label, value in
                            HStack(spacing: 4) {
                                Text(label).font(.caption).foregroundStyle(.tertiary)
                                Text(value ?? "").font(.caption.bold()).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .padding(14)
            .glassCard()
            .padding(.horizontal, 20)
        }
    }

    // MARK: - Parameter Table Section

    @ViewBuilder
    private func doctorParameterTableSection(section: LabReportSection) -> some View {
        let sectionAbnormal = section.parameters.filter(\.flag.isAbnormal).count
        VStack(alignment: .leading, spacing: 6) {
            // Section title sits OUTSIDE the glass card (matches patient side)
            HStack(alignment: .center, spacing: 8) {
                Text(section.title)
                    .font(.subheadline.bold())
                    .foregroundStyle(.primary)
                if sectionAbnormal > 0 {
                    Text("\(sectionAbnormal) abnormal")
                        .font(.caption2.bold())
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.orange.opacity(0.15)))
                }
                Spacer()
            }
            .padding(.horizontal, 40)
            .padding(.top, 10)
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 0) {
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

                Divider().padding(.leading, 14)

                // Parameter rows
                ForEach(Array(section.parameters.enumerated()), id: \.element.id) { idx, param in
                    HStack(spacing: 0) {
                        // Flag dot + name
                        HStack(spacing: 8) {
                            Circle()
                                .fill(param.flag.color.opacity(param.flag.isAbnormal ? 0.3 : 0.1))
                                .frame(width: 8, height: 8)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(param.name)
                                    .font(.system(size: 12, weight: .medium))
                                    .lineLimit(2)
                                if let method = param.method, !method.isEmpty {
                                    Text(method)
                                        .font(.system(size: 9))
                                        .foregroundStyle(.tertiary)
                                        .lineLimit(1)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        // Value + unit (with inline flag badge like patient side)
                        VStack(alignment: .trailing, spacing: 1) {
                            HStack(spacing: 4) {
                                if param.flag.isAbnormal {
                                    Text(param.flag.displayName.components(separatedBy: " ").first ?? "")
                                        .font(.system(size: 8, weight: .bold))
                                        .foregroundStyle(param.flag.color)
                                        .padding(.horizontal, 4).padding(.vertical, 1)
                                        .background(Capsule().fill(param.flag.color.opacity(0.15)))
                                }
                                Text(param.value.displayString)
                                    .font(.system(size: 12, weight: .bold).monospacedDigit())
                                    .foregroundStyle(param.flag.isAbnormal ? param.flag.color : .primary)
                            }
                            if let unit = param.unit, !unit.isEmpty {
                                Text(unit).font(.system(size: 9)).foregroundStyle(.tertiary)
                            }
                        }
                        .frame(width: 80, alignment: .trailing)

                        // Reference range + flag badge
                        VStack(alignment: .trailing, spacing: 2) {
                            if let range = param.referenceRange, !range.isEmpty {
                                Text(range)
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.trailing)
                            }
                            if param.flag.isAbnormal {
                                Text(param.flag.displayName)
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Capsule().fill(param.flag.color))
                            }
                        }
                        .frame(width: 82, alignment: .trailing)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)

                    if idx < section.parameters.count - 1 {
                        Divider().padding(.leading, 30)
                    }
                }
            }
            .glassCard()
            .padding(.horizontal, 20)
            .padding(.bottom, 4)
        }
    }


    // MARK: - Imaging View

    @ViewBuilder
    private func doctorImagingView(template: LabReportTemplate) -> some View {
        ForEach(template.sections) { section in
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: section.title.lowercased().contains("impression") ? "brain.head.profile" : "doc.text.magnifyingglass")
                        .foregroundStyle(.blue.gradient)
                    Text(section.title).font(.subheadline.bold())
                }
                .padding(.horizontal, 16).padding(.top, 12)

                ForEach(section.parameters) { param in
                    VStack(alignment: .leading, spacing: 4) {
                        if !param.name.isEmpty && param.name.lowercased() != section.title.lowercased() {
                            Text(param.name).font(.caption.bold()).foregroundStyle(.secondary)
                        }
                        Text(param.value.displayString)
                            .font(.subheadline).foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.bottom, 12)
            .glassCard()
            .padding(.horizontal, 20)
        }

        if let labNotes = template.labNotes, !labNotes.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "note.text").foregroundStyle(.purple.gradient)
                    Text("Lab Notes").font(.subheadline.bold())
                }
                Text(labNotes).font(.subheadline).foregroundStyle(.secondary)
            }
            .padding(16)
            .glassCard()
            .padding(.horizontal, 20)
        }
    }

    // MARK: - Legacy Results

    @ViewBuilder
    private func legacyDoctorResultsView(parameters: [LabResultParameter]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text("TEST RESULTS").font(.caption.bold()).foregroundStyle(.secondary)
                Spacer()
                let abnormalCount = parameters.filter { $0.flag != nil && $0.flag != .normal }.count
                if abnormalCount > 0 {
                    Text("\(abnormalCount) abnormal")
                        .font(.caption2.bold()).foregroundStyle(.orange)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(Color.orange.opacity(0.15)))
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(Color(.secondarySystemGroupedBackground).opacity(0.5))

            HStack(spacing: 0) {
                Text("PARAMETER").frame(maxWidth: .infinity, alignment: .leading)
                Text("RESULT").frame(width: 80, alignment: .trailing)
                Text("REF RANGE").frame(width: 82, alignment: .trailing)
            }
            .font(.system(size: 9, weight: .semibold)).foregroundStyle(.tertiary)
            .padding(.horizontal, 14).padding(.vertical, 6)

            Divider().padding(.leading, 14)

            ForEach(Array(parameters.enumerated()), id: \.offset) { idx, param in
                let isAbnormal = param.flag != nil && param.flag != .normal
                let flagColor: Color = {
                    switch param.flag {
                    case .high: return .orange; case .low: return .blue
                    case .critical: return .red; case .normal, nil: return .green
                    }
                }()

                HStack(spacing: 0) {
                    HStack(spacing: 8) {
                        Circle().fill(flagColor.opacity(isAbnormal ? 0.3 : 0.1)).frame(width: 8, height: 8)
                        Text(param.testParameter).font(.system(size: 12, weight: .medium)).lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .trailing, spacing: 1) {
                        Text(param.value).font(.system(size: 12, weight: .bold).monospacedDigit())
                            .foregroundStyle(isAbnormal ? flagColor : .primary)
                        if let unit = param.unit, !unit.isEmpty {
                            Text(unit).font(.system(size: 9)).foregroundStyle(.tertiary)
                        }
                    }
                    .frame(width: 80, alignment: .trailing)

                    VStack(alignment: .trailing, spacing: 2) {
                        if let range = param.referenceRange, !range.isEmpty {
                            Text(range).font(.system(size: 10)).foregroundStyle(.secondary)
                                .lineLimit(2).multilineTextAlignment(.trailing)
                        }
                        if isAbnormal, let flag = param.flag {
                            Text(flag.rawValue.capitalized)
                                .font(.system(size: 8, weight: .bold)).foregroundStyle(.white)
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(Capsule().fill(flagColor))
                        }
                    }
                    .frame(width: 82, alignment: .trailing)
                }
                .padding(.horizontal, 14).padding(.vertical, 8)

                if idx < parameters.count - 1 { Divider().padding(.leading, 30) }
            }
        }
        .glassCard()
        .padding(.horizontal, 20)
    }

    // MARK: - Doctor Notes Editor Section

    @ViewBuilder
    private var doctorNotesEditorSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Clinical Notes", icon: "note.text")
                .padding(.horizontal, 20)

            // Existing notes
            if isLoadingNotes {
                HStack(spacing: 10) {
                    ProgressView().scaleEffect(0.8)
                    Text("Loading notes…").font(.caption).foregroundStyle(.secondary)
                }
                .padding(16)
                .glassCard()
                .padding(.horizontal, 20)
            } else {
                ForEach(doctorNotes) { note in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(note.createdAt, style: .date)
                                .font(.caption.bold())
                                .foregroundStyle(.secondary)
                            Spacer()
                            Image(systemName: "lock.shield.fill")
                                .font(.caption2).foregroundStyle(.green)
                        }
                        if let text = decryptedNotes[note.id] {
                            Text(text).font(.subheadline)
                        } else {
                            Text("Unable to decrypt").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .glassCard()
                    .padding(.horizontal, 20)
                }
            }

            // Add note button / editor
            if showNoteEditor {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Add Clinical Note")
                        .font(.subheadline.bold())

                    TextField("Write your clinical note…", text: $noteText, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .lineLimit(3...8)

                    if let err = noteError {
                        Text(err).font(.caption).foregroundStyle(.red)
                    }

                    HStack {
                        Button("Cancel") {
                            withAnimation { showNoteEditor = false; noteText = ""; noteError = nil }
                        }
                        .foregroundStyle(.red)

                        Spacer()

                        Button {
                            Task { await saveNote() }
                        } label: {
                            HStack(spacing: 6) {
                                if isSavingNote { ProgressView().scaleEffect(0.7) }
                                else { Image(systemName: "lock.fill") }
                                Text(isSavingNote ? "Encrypting…" : "Save Note")
                                    .font(.subheadline.bold())
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.teal)
                        .disabled(noteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSavingNote)
                    }
                }
                .glassCard()
                .padding(.horizontal, 20)
            } else {
                Button {
                    withAnimation { showNoteEditor = true }
                } label: {
                    HStack {
                        Image(systemName: "plus.circle.fill")
                        Text("Add Clinical Note")
                            .font(.subheadline.bold())
                    }
                    .foregroundStyle(.teal)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .glassCard()
                    .padding(.horizontal, 20)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Decryption

    @MainActor
    private func loadFullResultIfNeeded() async {
        if let existing = fullResult {
            syncFullResultIntoStore(existing)
            return
        }
        guard let accessToken = auth.currentAccessToken else { return }
        do {
            if let fetched = try await LabResultService.shared.fetchLabResult(
                labTestId: test.id,
                accessToken: accessToken
            ) {
                fullResult = fetched
                syncFullResultIntoStore(fetched)
            }
        } catch {}
    }

    @MainActor
    private func syncFullResultIntoStore(_ result: HMSLabResult) {
        if let idx = dataStore.labResults.firstIndex(where: { $0.id == result.id }) {
            dataStore.labResults[idx] = result
        } else {
            dataStore.labResults.insert(result, at: 0)
        }
    }

    @MainActor
    private func decryptResult() async {
        guard let result = labResult,
              result.isEncrypted,
              let ciphertextBase64 = result.resultCiphertext,
              let ciphertextData = Data(base64Encoded: ciphertextBase64),
              let userId = auth.currentUserId,
              let accessToken = auth.currentAccessToken
        else { return }

        // Doctor uses doctorKey
        let keyString = result.doctorKey
        guard let keyStr = keyString,
              let wrap = LabEncryptionHelper.decodeKeyWrap(keyStr)
        else {
            decryptError = "No decryption key available. The patient may need to grant access."
            return
        }

        isDecrypting = true
        do {
            let decryptedData = try cryptoService.decryptFromRecipientWrap(
                ciphertext: ciphertextData,
                encryptedKeys: [userId: wrap],
                ourUserId: userId
            )
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            var template = try decoder.decode(LabReportTemplate.self, from: decryptedData)
            // Remap flat single-section templates into proper named sections
            template = LabPanelLibrary.reorganizeSections(template, testName: test.testName)
            decryptedTemplate = template
            isDecrypting = false

            // Log doctor_viewed audit event
            if !hasLoggedView {
                hasLoggedView = true
                try? await LabResultService.shared.logAuditEvent(
                    labResultId: result.id,
                    labTestId: test.id,
                    patientId: result.patientId,
                    actorId: userId,
                    eventType: .doctorViewed,
                    accessToken: accessToken
                )
            }
        } catch {
            isDecrypting = false
            decryptError = "Could not decrypt: \(error.localizedDescription)"
        }
    }

    // MARK: - Attachment helpers

    /// SF Symbol to show on the attachment button based on file type
    private var attachmentIcon: String {
        guard let path = labResult?.pdfStoragePath?.lowercased() else { return "doc.fill" }
        if path.hasSuffix(".jpg") || path.hasSuffix(".jpeg") || path.hasSuffix(".png") || path.hasSuffix(".heic") {
            return "photo.fill"
        }
        return "doc.fill"
    }

    // MARK: - Load attached file (PDF or image)

    @MainActor
    private func loadPDF() async {
        guard let result = labResult,
              let storagePath = result.pdfStoragePath,
              let accessToken = auth.currentAccessToken,
              let userId = auth.currentUserId
        else {
            pdfError = "No attachment available or not signed in."
            return
        }

        pdfError = nil
        isLoadingPDF = true
        defer { isLoadingPDF = false }

        do {
            let encryptedData = try await LabResultService.shared.downloadFromStorage(
                path: storagePath, accessToken: accessToken
            )

            guard let keyStr = result.doctorKey,
                  let wrap = LabEncryptionHelper.decodeKeyWrap(keyStr)
            else {
                pdfError = "File encrypted — key not available for your account."
                return
            }

            let fileData = try cryptoService.decryptFromRecipientWrap(
                ciphertext: encryptedData,
                encryptedKeys: [userId: wrap],
                ourUserId: userId
            )
            decryptedPDFData = fileData

            // Infer correct extension so QuickLook opens images as images
            let ext = (storagePath as NSString).pathExtension.lowercased()
            let safeExt = ext.isEmpty ? "pdf" : ext
            let tmpURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("doctor_\(test.id).\(safeExt)")
            try fileData.write(to: tmpURL)
            pdfPreviewURL = tmpURL
        } catch {
            pdfError = "File load failed: \(error.localizedDescription)"
        }
    }


    // MARK: - Export PDF

    @MainActor
    private func exportPDF() async {
        // If we already have decrypted PDF data cached, use it
        if let cached = decryptedPDFData {
            let tmpURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("export_doctor_\(test.id).pdf")
            try? cached.write(to: tmpURL)
            pdfExportService.sharePDF(url: tmpURL)
            return
        }

        // Download and decrypt the attached PDF
        guard let result = labResult,
              let storagePath = result.pdfStoragePath,
              let accessToken = auth.currentAccessToken,
              let userId = auth.currentUserId,
              let keyStr = result.doctorKey,
              let wrap = LabEncryptionHelper.decodeKeyWrap(keyStr)
        else { return }

        do {
            let encryptedData = try await LabResultService.shared.downloadFromStorage(
                path: storagePath, accessToken: accessToken
            )
            let pdfData = try cryptoService.decryptFromRecipientWrap(
                ciphertext: encryptedData,
                encryptedKeys: [userId: wrap],
                ourUserId: userId
            )
            decryptedPDFData = pdfData
            let tmpURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("export_doctor_\(test.id).pdf")
            try pdfData.write(to: tmpURL)
            pdfExportService.sharePDF(url: tmpURL)
        } catch {}
    }

    // MARK: - Doctor Notes

    @MainActor
    private func loadDoctorNotes() async {
        guard let result = labResult,
              let accessToken = auth.currentAccessToken,
              let userId = auth.currentUserId
        else { return }

        isLoadingNotes = true
        do {
            let notes = try await LabResultService.shared.fetchDoctorNotes(
                labResultId: result.id, accessToken: accessToken
            )
            doctorNotes = notes

            for note in notes {
                guard let wrap = LabEncryptionHelper.decodeKeyWrap(note.doctorKey),
                      let cipherData = Data(base64Encoded: note.noteCiphertext)
                else { continue }
                do {
                    let plainData = try cryptoService.decryptFromRecipientWrap(
                        ciphertext: cipherData,
                        encryptedKeys: [userId: wrap],
                        ourUserId: userId
                    )
                    if let text = String(data: plainData, encoding: .utf8) {
                        decryptedNotes[note.id] = text
                    }
                } catch {}
            }
        } catch {}
        isLoadingNotes = false
    }

    @MainActor
    private func saveNote() async {
        guard let result = labResult,
              let accessToken = auth.currentAccessToken,
              let doctorId = auth.currentUserId
        else { return }

        let trimmed = noteText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        isSavingNote = true
        noteError = nil

        do {
            let plainData = Data(trimmed.utf8)

            // Fetch patient's public key for encryption
            guard let patientPubKeyData = try await LabResultService.shared.fetchPublicKey(
                userId: test.patientId, accessToken: accessToken
            ) else {
                noteError = "Could not fetch patient's encryption key."
                isSavingNote = false
                return
            }

            // Fetch doctor's own public key
            guard let doctorPubKeyData = try await LabResultService.shared.fetchPublicKey(
                userId: doctorId, accessToken: accessToken
            ) else {
                noteError = "Could not fetch your encryption key."
                isSavingNote = false
                return
            }

            // Encrypt for both recipients
            let recipientKeys: [UUID: Data] = [
                test.patientId: patientPubKeyData,
                doctorId: doctorPubKeyData,
            ]
            let (ciphertext, encryptedKeys) = try cryptoService.encryptForRecipients(
                data: plainData,
                recipientPublicKeys: recipientKeys
            )

            // Encode key wraps
            guard let patientKeyWrap = encryptedKeys[test.patientId],
                  let doctorKeyWrap = encryptedKeys[doctorId],
                  let patientKeyStr = LabEncryptionHelper.encodeKeyWrap(patientKeyWrap),
                  let doctorKeyStr = LabEncryptionHelper.encodeKeyWrap(doctorKeyWrap)
            else {
                noteError = "Encryption key encoding failed."
                isSavingNote = false
                return
            }

            let savedNote = try await LabResultService.shared.saveDoctorNote(
                labResultId: result.id,
                labTestId: test.id,
                doctorId: doctorId,
                patientId: test.patientId,
                noteCiphertext: ciphertext.base64EncodedString(),
                patientKey: patientKeyStr,
                doctorKey: doctorKeyStr,
                accessToken: accessToken
            )

            // Add to local state
            doctorNotes.insert(savedNote, at: 0)
            decryptedNotes[savedNote.id] = trimmed

            // Log audit event
            try? await LabResultService.shared.logAuditEvent(
                labResultId: result.id,
                labTestId: test.id,
                patientId: test.patientId,
                actorId: doctorId,
                eventType: .doctorViewed,
                metadata: ["action": "note_added"],
                accessToken: accessToken
            )

            noteText = ""
            showNoteEditor = false
            HapticService.success()
        } catch {
            noteError = error.localizedDescription
        }
        isSavingNote = false
    }
}

// MARK: - Lab Result Access Request Sheet

struct LabResultAccessRequestSheet: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService
    @Environment(\.dismiss) private var dismiss

    let test: HMSLabTest
    let patient: HMSPatient
    @State private var reason: String = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String? = nil

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                VStack(spacing: 12) {
                    Image(systemName: "person.badge.key.fill")
                        .font(.system(size: 48))
                        .foregroundStyle(.orange.gradient)
                    Text("Request Result Access")
                        .font(.title2.bold())
                    Text("Send a request to \(patient.name) for access to their \(test.testName) result.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 30)
                }
                .padding(.top, 20)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Reason (optional)")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    TextField("e.g. Needed for treatment planning", text: $reason, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .lineLimit(2...4)
                }
                .padding(.horizontal, 20)

                if let err = errorMessage {
                    Text(err).font(.caption).foregroundStyle(.red).padding(.horizontal, 20)
                }

                Button {
                    submitRequest()
                } label: {
                    HStack {
                        if isSubmitting { ProgressView().tint(.white) }
                        else { Image(systemName: "paperplane.fill") }
                        Text("Send Request")
                            .font(.headline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .buttonStyle(.glassProminent)
                .tint(Color.orange.gradient)
                .padding(.horizontal, 20)
                .disabled(isSubmitting)

                Spacer()
            }
            .navigationTitle("Access Request")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(.red)
                }
            }
        }
    }

    private func submitRequest() {
        guard let token = auth.currentAccessToken,
              let doctorId = auth.currentUserId else { return }
        isSubmitting = true
        errorMessage = nil

        Task {
            do {
                // Find the lab result for this test
                let result = try await LabResultService.shared.fetchLabResult(
                    labTestId: test.id, accessToken: token
                )
                guard let result else {
                    await MainActor.run { isSubmitting = false; errorMessage = "No result found for this test yet." }
                    return
                }

                let req = try await LabResultService.shared.requestAccess(
                    labResultId: result.id,
                    labTestId: test.id,
                    patientId: test.patientId,
                    doctorId: doctorId,
                    reason: reason.isEmpty ? nil : reason,
                    accessToken: token
                )
                await MainActor.run {
                    dataStore.labResultAccessRequests.append(req)
                    isSubmitting = false
                    dismiss()
                }
            } catch {
                await MainActor.run {
                    isSubmitting = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}

#Preview {
    NavigationStack {
        DoctorPatientRecordsView(patient: .samplePatient)
            .environmentObject(HMSDataStore())
    }
}
