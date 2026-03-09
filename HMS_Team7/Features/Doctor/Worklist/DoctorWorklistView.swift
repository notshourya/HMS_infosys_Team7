//
//  DoctorWorklistView.swift
//  HMS
//
//  Doctor operational queue — single prioritized feed.
//

import SwiftUI

enum DoctorWorklistFilter: String, CaseIterable, Identifiable {
    case all
    case needsAction
    case dueToday
    case waiting

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "All"
        case .needsAction: "Needs Action"
        case .dueToday: "Due Today"
        case .waiting: "Waiting"
        }
    }

    var icon: String {
        switch self {
        case .all: "list.bullet.clipboard.fill"
        case .needsAction: "exclamationmark.circle.fill"
        case .dueToday: "calendar.badge.clock"
        case .waiting: "hourglass"
        }
    }
}

struct DoctorWorklistView: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var dataStore: HMSDataStore

    @Binding var selectedFilter: DoctorWorklistFilter

    private let accentColor: Color = .teal

    private var doctorId: UUID? { auth.currentUserId }

    private var scopedAppointments: [HMSAppointment] {
        guard let doctorId else { return [] }
        return dataStore.appointmentsForDoctor(doctorId)
    }

    private var scopedPrescriptions: [HMSPrescription] {
        guard let doctorId else { return [] }
        return dataStore.prescriptionsForDoctor(doctorId)
    }

    private var directives: [AdminInstruction] {
        dataStore.instructions(for: .doctor, userId: doctorId)
    }

    private var outgoingPendingAccessRequests: [MedicalHistoryAccessRequest] {
        guard let doctorId else { return [] }
        return dataStore.medicalHistoryAccessRequests
            .filter { $0.doctorId == doctorId && $0.status == .pending }
            .sorted { $0.requestedAt > $1.requestedAt }
    }

    private var queueItems: [DoctorQueueItem] {
        var items: [DoctorQueueItem] = []

        for appointment in scopedAppointments where appointment.status == .pending {
            let patient = dataStore.patient(for: appointment.patientId)
            items.append(DoctorQueueItem(
                id: "pending-\(appointment.id.uuidString)",
                kind: .pendingAppointment,
                icon: "calendar.badge.clock",
                title: "\(patient?.fullName ?? "Patient") pending approval",
                subtitle: "\(appointment.scheduledDate.mediumDateString) • \(appointment.timeSlot)",
                dueDate: appointment.scheduledDate,
                requiresAction: true,
                isWaiting: false,
                priorityRank: 0,
                appointment: appointment,
                prescription: nil,
                instruction: nil,
                accessRequest: nil
            ))
        }

        for appointment in scopedAppointments where appointment.status == .followUpPending {
            let patient = dataStore.patient(for: appointment.patientId)
            items.append(DoctorQueueItem(
                id: "followup-\(appointment.id.uuidString)",
                kind: .followUp,
                icon: "arrow.uturn.backward.circle.fill",
                title: "\(patient?.fullName ?? "Patient") follow-up pending",
                subtitle: "\(appointment.scheduledDate.mediumDateString) • \(appointment.timeSlot)",
                dueDate: appointment.scheduledDate,
                requiresAction: true,
                isWaiting: false,
                priorityRank: 1,
                appointment: appointment,
                prescription: nil,
                instruction: nil,
                accessRequest: nil
            ))
        }

        let cutoff = Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date()
        for prescription in scopedPrescriptions where prescription.status == .active && prescription.validUntil <= cutoff {
            let patient = dataStore.patient(for: prescription.patientId)
            let daysLeft = max(Calendar.current.dateComponents([.day], from: Date(), to: prescription.validUntil).day ?? 0, 0)
            items.append(DoctorQueueItem(
                id: "rx-\(prescription.id.uuidString)",
                kind: .expiringPrescription,
                icon: "doc.text.fill",
                title: "Prescription expiring for \(patient?.fullName ?? "Patient")",
                subtitle: "Expires in \(daysLeft)d • \(prescription.validUntil.mediumDateString)",
                dueDate: prescription.validUntil,
                requiresAction: true,
                isWaiting: false,
                priorityRank: 2,
                appointment: nil,
                prescription: prescription,
                instruction: nil,
                accessRequest: nil
            ))
        }

        for instruction in directives {
            let needsAck = instruction.requiresAcknowledgement && !instruction.isAcknowledged(by: doctorId)
            let dueText = instruction.dueAt.map { "Due \($0.formatted(date: .abbreviated, time: .omitted))" } ?? "No due date"
            items.append(DoctorQueueItem(
                id: "admin-\(instruction.id.uuidString)",
                kind: .adminInstruction,
                icon: "person.badge.shield.checkmark.fill",
                title: instruction.title,
                subtitle: "\(instruction.category) • \(dueText)",
                dueDate: instruction.dueAt,
                requiresAction: needsAck,
                isWaiting: !needsAck,
                priorityRank: needsAck ? 3 : 7,
                appointment: nil,
                prescription: nil,
                instruction: instruction,
                accessRequest: nil
            ))
        }

        for request in outgoingPendingAccessRequests {
            let patient = dataStore.patient(for: request.patientId)
            let scopesText = request.scopes.map(\.displayName).joined(separator: ", ")
            items.append(DoctorQueueItem(
                id: "access-\(request.id.uuidString)",
                kind: .accessRequestPending,
                icon: "hourglass",
                title: "Awaiting consent from \(patient?.fullName ?? "Patient")",
                subtitle: "\(scopesText) • Requested \(request.requestedAt.relativeDateString)",
                dueDate: nil,
                requiresAction: false,
                isWaiting: true,
                priorityRank: 6,
                appointment: nil,
                prescription: nil,
                instruction: nil,
                accessRequest: request
            ))
        }

        for appointment in scopedAppointments where appointment.status == .confirmed {
            items.append(DoctorQueueItem(
                id: "upcoming-\(appointment.id.uuidString)",
                kind: .upcomingAppointment,
                icon: "clock.fill",
                title: "\(dataStore.patient(for: appointment.patientId)?.fullName ?? "Patient") upcoming",
                subtitle: "\(appointment.scheduledDate.mediumDateString) • \(appointment.timeSlot)",
                dueDate: appointment.scheduledDate,
                requiresAction: false,
                isWaiting: true,
                priorityRank: 8,
                appointment: appointment,
                prescription: nil,
                instruction: nil,
                accessRequest: nil
            ))
        }

        return items.sorted { lhs, rhs in
            if lhs.priorityRank != rhs.priorityRank {
                return lhs.priorityRank < rhs.priorityRank
            }
            switch (lhs.dueDate, rhs.dueDate) {
            case let (l?, r?):
                return l < r
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            case (nil, nil):
                return lhs.title < rhs.title
            }
        }
    }

    private var filteredItems: [DoctorQueueItem] {
        switch selectedFilter {
        case .all:
            return queueItems
        case .needsAction:
            return queueItems.filter(\.requiresAction)
        case .dueToday:
            return queueItems.filter { item in
                guard let dueDate = item.dueDate else { return false }
                return Calendar.current.isDateInToday(dueDate)
            }
        case .waiting:
            return queueItems.filter(\.isWaiting)
        }
    }

    private var needsActionCount: Int { queueItems.filter(\.requiresAction).count }
    private var dueTodayCount: Int {
        queueItems.filter { item in
            guard let dueDate = item.dueDate else { return false }
            return Calendar.current.isDateInToday(dueDate)
        }.count
    }
    private var waitingCount: Int { queueItems.filter(\.isWaiting).count }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    filterChips
                        .animateOnAppear(delay: 0)

                    HStack(spacing: 12) {
                        DashboardStatPill(icon: "exclamationmark.circle.fill", label: "Needs Action", value: "\(needsActionCount)", color: .orange)
                        DashboardStatPill(icon: "calendar.badge.clock", label: "Due Today", value: "\(dueTodayCount)", color: .purple)
                        DashboardStatPill(icon: "hourglass", label: "Waiting", value: "\(waitingCount)", color: .teal)
                    }
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0.05)

                    if filteredItems.isEmpty {
                        EmptyStateView(
                            icon: "tray.fill",
                            title: "Queue is Clear",
                            message: "No work items for the selected filter."
                        )
                        .padding(.top, 30)
                    } else {
                        LazyVStack(spacing: 10) {
                            ForEach(Array(filteredItems.enumerated()), id: \.element.id) { index, item in
                                queueRow(item)
                                    .padding(.horizontal, 20)
                                    .animateOnAppear(delay: 0.08 + Double(index) * 0.04)
                            }
                        }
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
            .navigationTitle("Worklist")
        }
    }

    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(DoctorWorklistFilter.allCases) { filter in
                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) {
                            selectedFilter = filter
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: filter.icon)
                                .font(.caption)
                            Text(filter.title)
                                .font(.caption.bold())
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .foregroundStyle(selectedFilter == filter ? .white : .primary)
                        .background {
                            if selectedFilter == filter {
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
    }

    @ViewBuilder
    private func queueRow(_ item: DoctorQueueItem) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: item.icon)
                    .font(.title3)
                    .foregroundStyle(iconColor(for: item).gradient)
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .font(.subheadline.bold())
                    Text(item.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 10)

                trailingAction(for: item)
            }
            .padding(14)

            if item.kind == .pendingAppointment, let appointment = item.appointment {
                Divider()
                HStack(spacing: 10) {
                    Button {
                        approveAppointment(appointment)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                            Text("Approve")
                        }
                        .font(.caption.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                    }
                    .buttonStyle(.bordered)
                    .tint(.green)

                    Button {
                        declineAppointment(appointment)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "xmark.circle.fill")
                            Text("Decline")
                        }
                        .font(.caption.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                    }
                    .buttonStyle(.bordered)
                    .tint(.red)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
        }
        .glassCard()
    }

    @ViewBuilder
    private func trailingAction(for item: DoctorQueueItem) -> some View {
        switch item.kind {
        case .pendingAppointment, .upcomingAppointment:
            NavigationLink {
                DoctorAppointmentsView()
            } label: {
                Text("Open")
                    .font(.caption2.bold())
            }
            .buttonStyle(.bordered)

        case .followUp:
            NavigationLink {
                DoctorFollowUpsView()
            } label: {
                Text("Open")
                    .font(.caption2.bold())
            }
            .buttonStyle(.bordered)

        case .expiringPrescription:
            NavigationLink {
                DoctorPrescriptionsView()
            } label: {
                Text("Open")
                    .font(.caption2.bold())
            }
            .buttonStyle(.bordered)

        case .adminInstruction:
            if let instruction = item.instruction {
                let acknowledged = instruction.isAcknowledged(by: doctorId)
                if instruction.requiresAcknowledgement {
                    Button {
                        dataStore.acknowledgeInstruction(instruction.id, by: doctorId)
                    } label: {
                        Text(acknowledged ? "Acked" : "Acknowledge")
                            .font(.caption2.bold())
                    }
                    .buttonStyle(.bordered)
                    .disabled(acknowledged)
                } else {
                    Text("Info")
                        .font(.caption2.bold())
                        .foregroundStyle(.secondary)
                }
            }

        case .accessRequestPending:
            if let request = item.accessRequest,
               let patient = dataStore.patient(for: request.patientId) {
                NavigationLink {
                    DoctorPatientRecordsView(patient: patient)
                } label: {
                    Text("View")
                        .font(.caption2.bold())
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private func iconColor(for item: DoctorQueueItem) -> Color {
        switch item.kind {
        case .pendingAppointment: .orange
        case .followUp: .purple
        case .expiringPrescription: .red
        case .adminInstruction: item.requiresAction ? .teal : .gray
        case .accessRequestPending: .blue
        case .upcomingAppointment: .green
        }
    }

    private func approveAppointment(_ appointment: HMSAppointment) {
        guard let idx = dataStore.appointments.firstIndex(where: { $0.id == appointment.id }) else { return }
        withAnimation(.spring(response: 0.35)) {
            dataStore.appointments[idx].status = .confirmed
        }
        HapticService.success()
    }

    private func declineAppointment(_ appointment: HMSAppointment) {
        guard let idx = dataStore.appointments.firstIndex(where: { $0.id == appointment.id }) else { return }
        withAnimation(.spring(response: 0.35)) {
            dataStore.appointments[idx].status = .declined
        }
        HapticService.warning()
    }
}

private struct DoctorQueueItem: Identifiable {
    enum Kind {
        case pendingAppointment
        case followUp
        case expiringPrescription
        case adminInstruction
        case accessRequestPending
        case upcomingAppointment
    }

    let id: String
    let kind: Kind
    let icon: String
    let title: String
    let subtitle: String
    let dueDate: Date?
    let requiresAction: Bool
    let isWaiting: Bool
    let priorityRank: Int
    let appointment: HMSAppointment?
    let prescription: HMSPrescription?
    let instruction: AdminInstruction?
    let accessRequest: MedicalHistoryAccessRequest?
}

#Preview {
    DoctorWorklistView(selectedFilter: .constant(.all))
        .environmentObject(AuthService())
        .environmentObject(HMSDataStore())
}
