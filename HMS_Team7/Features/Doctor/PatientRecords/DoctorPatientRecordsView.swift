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

    enum RecordTab: String, CaseIterable {
        case overview = "Overview"
        case prescriptions = "Prescriptions"
        case labResults = "Lab Results"
        case history = "History"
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

                // MARK: - Record Tabs
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(RecordTab.allCases, id: \.self) { tab in
                            Button {
                                withAnimation(.spring(response: 0.3)) { selectedTab = tab }
                            } label: {
                                Text(tab.rawValue)
                                    .font(.caption.bold())
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .foregroundStyle(selectedTab == tab ? .white : .primary)
                                    .background {
                                        if selectedTab == tab {
                                            Capsule().glassEffect(.clear.tint(accentColor), in: .capsule)
                                        } else {
                                            Capsule().glassEffect(in: .capsule)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .animateOnAppear(delay: 0.1)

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
        .sheet(item: $showAccessRequestSheet) { test in
            LabResultAccessRequestSheet(test: test, patient: patient)
        }
        .sheet(item: $showLabResultDetail) { test in
            DoctorLabResultDetailSheet(test: test, patient: patient)
        }
    }

    // MARK: - Overview

    private var overviewSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Quick Stats
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    DashboardStatPill(icon: "calendar", label: "Appointments", value: "\(dataStore.appointmentsForPatient(patient.id).count)", color: .blue)
                    DashboardStatPill(icon: "doc.text.fill", label: "Prescriptions", value: "\(dataStore.prescriptionsForPatient(patient.id).count)", color: .teal)
                    DashboardStatPill(icon: "testtube.2", label: "Shared Results", value: "\(dataStore.labTestsForPatient(patient.id).filter { $0.sendToDoctor }.count)", color: .purple)
                }
                .padding(.horizontal, 20)
            }
            .animateOnAppear(delay: 0.15)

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
                    }
                    .padding(14)
                    .glassCard()
                    .padding(.horizontal, 20)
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

            let tests = dataStore.labTestsForPatient(patient.id)
                .filter { $0.prescribingDoctorId == auth.currentUserId }
                .sorted { $0.scheduledDate > $1.scheduledDate }

            if tests.isEmpty {
                EmptyStateView(
                    icon: "testtube.2",
                    title: "No Lab Tests",
                    message: "No lab tests have been ordered for this patient yet."
                )
            } else {
                ForEach(tests) { test in
                    let result = dataStore.labResults.first { $0.labTestId == test.id }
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
        for test in dataStore.labTestsForPatient(patient.id).filter({ $0.sendToDoctor }) {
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
        default: "questionmark.circle"
        }
    }

    private func labTestColor(_ status: LabTestStatus) -> Color {
        switch status {
        case .pending: .blue
        case .processing: .purple
        case .completed: .green
        case .cancelled: .red
        default: .gray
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

    // Decryption state
    @State private var fullResult: HMSLabResult?
    @State private var decryptedTemplate: LabReportTemplate?
    @State private var isDecrypting = false
    @State private var decryptError: String?
    @State private var hasLoggedView = false
    @State private var expandedSections: Set<UUID> = []

    // PDF QuickLook
    @State private var pdfPreviewURL: URL?
    @State private var isLoadingPDF = false

    // Doctor Notes
    @State private var doctorNotes: [DoctorLabNote] = []
    @State private var decryptedNotes: [UUID: String] = [:]
    @State private var isLoadingNotes = false
    @State private var showNoteEditor = false
    @State private var noteText = ""
    @State private var isSavingNote = false
    @State private var noteError: String?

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
                        // Summary cards
                        doctorSummaryCards(template: template)
                            .animateOnAppear(delay: 0.05)

                        // Imaging or parametric results
                        if LabPanelLibrary.isImaging(test.testName) {
                            doctorImagingView(template: template)
                                .animateOnAppear(delay: 0.1)
                        } else {
                            ForEach(template.sections) { section in
                                doctorParameterSection(section: section)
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

                        // PDF button
                        let result = fullResult ?? dataStore.labResults.first { $0.labTestId == test.id }
                        if result?.pdfStoragePath != nil {
                            Button {
                                Task { await loadPDF() }
                            } label: {
                                HStack {
                                    if isLoadingPDF { ProgressView().tint(.white) }
                                    else { Image(systemName: "doc.fill") }
                                    Text("View PDF Report").font(.headline.weight(.semibold))
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .controlSize(.large)
                            .buttonStyle(.glassProminent)
                            .tint(Color.blue.gradient)
                            .disabled(isLoadingPDF)
                            .padding(.horizontal, 20)
                            .animateOnAppear(delay: 0.15)
                        }

                        // Doctor Notes section
                        doctorNotesEditorSection
                            .animateOnAppear(delay: 0.2)

                    } else if let decryptError {
                        // Fallback to legacy
                        let result = fullResult ?? dataStore.labResults.first { $0.labTestId == test.id }
                        if let params = result?.resultSummary, !params.isEmpty {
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
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .quickLookPreview($pdfPreviewURL)
            .task {
                await loadFullResultIfNeeded()
                await decryptResult()
                await loadDoctorNotes()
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

    // MARK: - Parameter Sections

    @ViewBuilder
    private func doctorParameterSection(section: LabReportSection) -> some View {
        let isExpanded = expandedSections.contains(section.id)
        let sectionAbnormal = section.parameters.filter(\.flag.isAbnormal).count

        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    if isExpanded { expandedSections.remove(section.id) }
                    else { expandedSections.insert(section.id) }
                }
            } label: {
                HStack(spacing: 10) {
                    Text(section.title).font(.subheadline.bold()).foregroundColor(.primary)
                    Spacer()
                    if sectionAbnormal > 0 {
                        Text("\(sectionAbnormal) abnormal")
                            .font(.caption2.bold()).foregroundStyle(.orange)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Capsule().fill(Color.orange.opacity(0.15)))
                    } else {
                        Text("All normal").font(.caption2).foregroundStyle(.green)
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption.bold()).foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
            }
            .buttonStyle(.plain)

            if isExpanded {
                Divider().padding(.leading, 16)
                ForEach(Array(section.parameters.enumerated()), id: \.element.id) { idx, param in
                    HStack(spacing: 12) {
                        Image(systemName: param.flag.icon)
                            .foregroundStyle(param.flag.color.gradient)
                            .frame(width: 20)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(param.name).font(.subheadline.bold())
                            if let range = param.referenceRange {
                                Text("Ref: \(range)").font(.caption2).foregroundStyle(.tertiary)
                            }
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 1) {
                            HStack(spacing: 3) {
                                Text(param.value.displayString)
                                    .font(.subheadline.bold().monospacedDigit())
                                    .foregroundStyle(param.flag.color)
                                if let unit = param.unit, !unit.isEmpty {
                                    Text(unit).font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            if param.flag != .normal {
                                Text(param.flag.displayName)
                                    .font(.caption2.bold())
                                    .foregroundStyle(param.flag.color)
                            }
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    if idx < section.parameters.count - 1 {
                        Divider().padding(.leading, 48)
                    }
                }
                .padding(.bottom, 8)
            }
        }
        .glassCard()
        .padding(.horizontal, 20)
        .padding(.bottom, 4)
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
        VStack(spacing: 0) {
            ForEach(Array(parameters.enumerated()), id: \.offset) { idx, param in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(param.testParameter).font(.subheadline.bold())
                        if let range = param.referenceRange {
                            Text("Ref: \(range)").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    HStack(spacing: 4) {
                        Text(param.value).font(.subheadline.bold().monospacedDigit())
                        if let unit = param.unit { Text(unit).font(.caption2) }
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                if idx < parameters.count - 1 { Divider().padding(.leading, 16) }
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
        if fullResult == nil {
            await loadFullResultIfNeeded()
        }
        guard let result = fullResult ?? dataStore.labResults.first(where: { $0.labTestId == test.id }),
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
            let template = try decoder.decode(LabReportTemplate.self, from: decryptedData)
            decryptedTemplate = template

            // Auto-expand abnormal sections
            for section in template.sections {
                if section.parameters.contains(where: \.flag.isAbnormal) {
                    expandedSections.insert(section.id)
                }
            }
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

    // MARK: - Load PDF

    @MainActor
    private func loadPDF() async {
        if fullResult == nil {
            await loadFullResultIfNeeded()
        }
        guard let result = fullResult ?? dataStore.labResults.first(where: { $0.labTestId == test.id }),
              let storagePath = result.pdfStoragePath,
              let accessToken = auth.currentAccessToken,
              let userId = auth.currentUserId
        else { return }

        isLoadingPDF = true
        do {
            let encryptedData = try await LabResultService.shared.downloadFromStorage(
                path: storagePath, accessToken: accessToken
            )
            guard let keyStr = result.doctorKey,
                  let wrap = LabEncryptionHelper.decodeKeyWrap(keyStr)
            else { isLoadingPDF = false; return }

            let pdfData = try cryptoService.decryptFromRecipientWrap(
                ciphertext: encryptedData,
                encryptedKeys: [userId: wrap],
                ourUserId: userId
            )
            let tmpURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("doctor_\(test.id).pdf")
            try pdfData.write(to: tmpURL)
            pdfPreviewURL = tmpURL
        } catch {}
        isLoadingPDF = false
    }

    // MARK: - Doctor Notes

    @MainActor
    private func loadDoctorNotes() async {
        if fullResult == nil {
            await loadFullResultIfNeeded()
        }
        guard let result = fullResult ?? dataStore.labResults.first(where: { $0.labTestId == test.id }),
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
        if fullResult == nil {
            await loadFullResultIfNeeded()
        }
        guard let result = fullResult ?? dataStore.labResults.first(where: { $0.labTestId == test.id }),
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
