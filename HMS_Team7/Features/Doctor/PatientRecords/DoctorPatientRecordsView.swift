//
//  DoctorPatientRecordsView.swift
//  HMS
//
//  Hospital Management System — Doctor Patient Records View
//

import SwiftUI

struct DoctorPatientRecordsView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService

    let patient: HMSPatient
    @State private var requestingAccessForTest: UUID? = nil
    @State private var accessRequestReason: String = ""
    @State private var showAccessRequestSheet: HMSLabTest? = nil

    @State private var selectedTab: RecordTab = .overview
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
                            if isApproved {
                                // Show summary
                                if let params = result?.resultSummary, !params.isEmpty {
                                    HStack(spacing: 6) {
                                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).font(.caption)
                                        Text("\(params.count) parameters — \(params.filter { $0.flag == .high || $0.flag == .low || $0.flag == .critical }.count) abnormal")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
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
        case .booked: "clock.fill"
        case .sampleCollected: "testtube.2"
        case .processing: "gearshape.2.fill"
        case .resultsReady: "checkmark.seal.fill"
        case .delivered: "checkmark.circle.fill"
        case .deleted: "trash.fill"
        }
    }

    private func labTestColor(_ status: LabTestStatus) -> Color {
        switch status {
        case .booked: .blue
        case .sampleCollected: .orange
        case .processing: .purple
        case .resultsReady: .green
        case .delivered: .teal
        case .deleted: .gray
        }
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
