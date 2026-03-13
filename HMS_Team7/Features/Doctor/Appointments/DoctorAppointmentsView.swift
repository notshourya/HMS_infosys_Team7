//
//  DoctorAppointmentsView.swift
//  HMS
//
//  Hospital Management System — Doctor Appointment Management
//

import SwiftUI

struct DoctorAppointmentsView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService

    @State private var selectedFilter: AppointmentFilter = .all
    @State private var selectedAppointment: HMSAppointment?
    @State private var showDetail = false
    @State private var loadErrorMessage: String?

    private let accentColor: Color = .teal

    enum AppointmentFilter: String, CaseIterable {
        case all = "All"
        case pending = "Pending"
        case confirmed = "Confirmed"
        case followUp = "Follow-Up"
    }

    private var doctorAppointments: [HMSAppointment] {
        guard let doctorId = auth.currentUserId else { return [] }
        return dataStore.appointmentsForDoctor(doctorId)
            .filter { $0.scheduledDate >= Calendar.current.startOfDay(for: Date()) }
            .sorted { $0.scheduledDate < $1.scheduledDate }
    }

    private var filteredAppointments: [HMSAppointment] {
        let all = doctorAppointments
        switch selectedFilter {
        case .all: return all
        case .pending: return all.filter { $0.status == .pending }
        case .confirmed: return all.filter { $0.status == .confirmed }
        case .followUp: return all.filter { $0.status == .followUpPending }
        }
    }

    var embedded: Bool = false

    var body: some View {
        if embedded { innerContent } else { NavigationStack { innerContent } }
    }

    @ViewBuilder
    private var innerContent: some View {
            ScrollView {
                VStack(spacing: 20) {
                    // MARK: - Filter Pills
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(AppointmentFilter.allCases, id: \.self) { filter in
                                filterPill(filter)
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0)

                    // MARK: - Pending Approvals Banner
                    let pendingCount = doctorAppointments.filter({ $0.status == .pending }).count
                    if pendingCount > 0 && selectedFilter != .pending {
                        HStack(spacing: 12) {
                            Image(systemName: "bell.badge.fill")
                                .font(.title3)
                                .foregroundStyle(.orange.gradient)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(pendingCount) Pending Approval\(pendingCount > 1 ? "s" : "")")
                                    .font(.subheadline.bold())
                                Text("Tap to review appointment requests")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                        .padding(16)
                        .glassCard()
                        .padding(.horizontal, 20)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(pendingCount) pending approval\(pendingCount > 1 ? "s" : ""). Tap to review.")
                        .accessibilityAddTraits(.isButton)
                        .onTapGesture {
                            withAnimation(.spring(response: 0.3)) { selectedFilter = .pending }
                        }
                        .animateOnAppear(delay: 0.05)
                    }

                    // MARK: - Appointment List
                    if let loadErrorMessage {
                        Text(loadErrorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .padding(.horizontal, 20)
                    }

                    if dataStore.isSyncingAppointments && doctorAppointments.isEmpty {
                        ProgressView("Loading appointments...")
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.top, 30)
                    } else if filteredAppointments.isEmpty {
                        EmptyStateView(
                            icon: "calendar.badge.checkmark",
                            title: "No \(selectedFilter.rawValue) Appointments",
                            message: "There are no upcoming appointments matching this filter."
                        )
                        .padding(.top, 30)
                    } else {
                        LazyVStack(spacing: 12) {
                            ForEach(Array(filteredAppointments.enumerated()), id: \.element.id) { index, appointment in
                                appointmentCard(appointment)
                                    .animateOnAppear(delay: 0.1 + Double(index) * 0.05)
                                    .onTapGesture {
                                        selectedAppointment = appointment
                                        showDetail = true
                                    }
                            }
                        }
                        .padding(.horizontal, 20)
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
            .navigationTitle("Appointments")
            .sheet(isPresented: $showDetail) {
                if let appointment = selectedAppointment {
                    DoctorAppointmentDetailSheet(appointment: appointment)
                        .environmentObject(auth)
                        .environmentObject(dataStore)
                }
            }
            .task(id: auth.currentUserId) {
                await refreshLoop()
            }
    }

    // MARK: - Filter Pill

    @ViewBuilder
    private func filterPill(_ filter: AppointmentFilter) -> some View {
        Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                selectedFilter = filter
            }
        } label: {
            Text(filter.rawValue)
                .font(.caption.bold())
                .padding(.horizontal, 14)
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

    // MARK: - Appointment Card

    @ViewBuilder
    private func appointmentCard(_ appointment: HMSAppointment) -> some View {
        let patient = dataStore.patient(for: appointment.patientId)
        let dept = dataStore.department(for: appointment.departmentId)

        VStack(spacing: 0) {
            HStack(spacing: 14) {
                ProfileAvatarView(
                    initials: patient?.initials ?? "?",
                    size: 48,
                    color: .blue
                )

                VStack(alignment: .leading, spacing: 4) {
                    Text(patient?.fullName ?? "Patient")
                        .font(.headline)
                    if let dept {
                        Text(dept.name)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let consultationType = consultationType(for: appointment) {
                        Text("Consultation: \(consultationType)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    HStack(spacing: 4) {
                        Image(systemName: "clock")
                            .font(.caption2)
                            .accessibilityHidden(true)
                        Text("\(appointment.scheduledDate.mediumDateString) • \(appointment.timeSlot)")
                            .font(.caption)
                    }
                    .foregroundStyle(.secondary)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 4) {
                    Image(systemName: appointment.status.icon)
                        .foregroundStyle(statusColor(appointment.status).gradient)
                        .accessibilityHidden(true)
                    Text(appointment.status.displayName)
                        .font(.caption2.bold())
                        .foregroundStyle(statusColor(appointment.status))
                }
            }
            .padding(16)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(patient?.fullName ?? "Patient"), \(appointment.scheduledDate.mediumDateString), \(appointment.timeSlot)\(consultationType(for: appointment).map { ", consultation type: \($0)" } ?? ""), status: \(appointment.status.displayName)")

            // Action buttons for pending appointments
            if appointment.status == .pending {
                Divider()
                HStack(spacing: 12) {
                    Button {
                        approveAppointment(appointment)
                    } label: {
                        HStack(spacing: 4) {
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
                        HStack(spacing: 4) {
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
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
        }
        .glassCard()
    }

    private func statusColor(_ status: AppointmentStatus) -> Color {
        switch status {
        case .pending: .orange
        case .confirmed: .blue
        case .inProgress: .teal
        case .completed: .green
        case .declined, .cancelled: .red
        case .followUpPending: .purple
        case .rescheduled: .orange
        }
    }

    private func approveAppointment(_ appointment: HMSAppointment) {
        Task {
            await updateAppointment(appointment.id, status: .confirmed)
        }
    }

    private func declineAppointment(_ appointment: HMSAppointment) {
        Task {
            await updateAppointment(appointment.id, status: .declined, reason: "Declined by doctor")
        }
    }

    private func refreshLoop() async {
        while !Task.isCancelled {
            await refreshAppointments()
            try? await Task.sleep(for: .seconds(20))
        }
    }

    private func refreshAppointments() async {
        guard let accessToken = auth.currentAccessToken,
              let doctorId = auth.currentUserId else {
            loadErrorMessage = "Sign in again to load appointments."
            return
        }

        do {
            try await dataStore.refreshDoctorAppointmentsData(
                accessToken: accessToken,
                doctorId: doctorId
            )
            loadErrorMessage = nil
        } catch {
            loadErrorMessage = error.localizedDescription
        }
    }

    private func updateAppointment(_ appointmentId: UUID, status: AppointmentStatus, reason: String? = nil) async {
        guard let accessToken = auth.currentAccessToken,
              let doctorId = auth.currentUserId else {
            loadErrorMessage = "Sign in again to update appointments."
            return
        }

        do {
            try await dataStore.updateDoctorAppointmentStatus(
                accessToken: accessToken,
                appointmentId: appointmentId,
                status: status,
                reason: reason
            )
            try await dataStore.refreshDoctorAppointmentsData(
                accessToken: accessToken,
                doctorId: doctorId
            )
            loadErrorMessage = nil
        } catch {
            loadErrorMessage = error.localizedDescription
        }
    }

    private func consultationType(for appointment: HMSAppointment) -> String? {
        let trimmed = appointment.reasonText?.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed?.isEmpty == false ? trimmed : nil
    }
}

// MARK: - Appointment Detail Sheet

struct DoctorAppointmentDetailSheet: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService
    @Environment(\.dismiss) private var dismiss

    let appointment: HMSAppointment

    @State private var showConsultationCompletion = false
    @State private var showDeclineReason = false
    @State private var declineReason = ""
    @State private var isSaving = false

    private let accentColor: Color = .teal

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    let patient = dataStore.patient(for: appointment.patientId)
                    let dept = dataStore.department(for: appointment.departmentId)

                    // Patient Info
                    VStack(spacing: 14) {
                        ProfileAvatarView(
                            initials: patient?.initials ?? "?",
                            size: 72,
                            color: .blue
                        )
                        Text(patient?.fullName ?? "Patient")
                            .font(.title2.bold())
                        if let blood = patient?.bloodType {
                            HStack(spacing: 4) {
                                Image(systemName: "drop.fill")
                                    .foregroundStyle(.red)
                                    .accessibilityHidden(true)
                                Text(blood)
                            }
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                    .glassCard()
                    .padding(.horizontal, 20)

                    // Appointment Details
                    VStack(alignment: .leading, spacing: 4) {
                        SectionHeader(title: "Appointment Details", icon: "calendar")
                            .padding(.horizontal, 20)
                        VStack(spacing: 0) {
                            detailRow(icon: "building.2.fill", label: "Department", value: dept?.name ?? "—")
                            Divider().padding(.leading, 52)
                            detailRow(icon: "calendar", label: "Date", value: appointment.scheduledDate.mediumDateString)
                            Divider().padding(.leading, 52)
                            detailRow(icon: "clock", label: "Time", value: appointment.timeSlot)
                            Divider().padding(.leading, 52)
                            detailRow(icon: "flag.fill", label: "Status", value: appointment.status.displayName)
                            if let reason = appointment.reasonText {
                                Divider().padding(.leading, 52)
                                detailRow(icon: "text.quote", label: "Notes", value: reason)
                            }
                        }
                        .glassCard()
                        .padding(.horizontal, 20)
                    }

                    // Actions
                    if appointment.status == .confirmed || appointment.status == .inProgress {
                        VStack(spacing: 12) {
                            Button {
                                showConsultationCompletion = true
                            } label: {
                                HStack {
                                    Image(systemName: "checkmark.seal.fill")
                                    Text("Complete Appointment")
                                        .font(.headline.weight(.semibold))
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .controlSize(.large)
                            .buttonStyle(.glassProminent)
                            .tint(Color.green.gradient)

                            Button {
                                showConsultationCompletion = true
                            } label: {
                                HStack {
                                    Image(systemName: "arrow.uturn.backward.circle.fill")
                                    Text("Mark Follow-Up Required")
                                        .font(.headline.weight(.semibold))
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .controlSize(.large)
                            .buttonStyle(.glass)
                            .tint(Color.purple.gradient)
                        }
                        .padding(.horizontal, 20)
                    }

                    // Approve / Decline for pending
                    if appointment.status == .pending {
                        VStack(spacing: 12) {
                            Button {
                                Task {
                                    await updateAppointment(status: .confirmed)
                                }
                            } label: {
                                HStack {
                                    Image(systemName: "checkmark.circle.fill")
                                    Text("Approve Appointment")
                                        .font(.headline.weight(.semibold))
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .controlSize(.large)
                            .buttonStyle(.glassProminent)
                            .tint(Color.green.gradient)
                            .disabled(isSaving)

                            Button {
                                showDeclineReason = true
                            } label: {
                                HStack {
                                    Image(systemName: "xmark.circle.fill")
                                    Text("Decline Appointment")
                                        .font(.headline.weight(.semibold))
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .controlSize(.large)
                            .buttonStyle(.glass)
                            .tint(Color.red.gradient)
                            .disabled(isSaving)
                        }
                        .padding(.horizontal, 20)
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
            .navigationTitle("Appointment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showConsultationCompletion) {
                ConsultationCompletionView(appointment: appointment)
            }
            .alert("Decline Reason", isPresented: $showDeclineReason) {
                TextField("Reason (optional)", text: $declineReason)
                Button("Decline", role: .destructive) {
                    Task {
                        await updateAppointment(
                            status: .declined,
                            reason: declineReason.isEmpty ? "Declined by doctor" : declineReason
                        )
                    }
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("Provide an optional reason for declining this appointment.")
            }
        }
    }

    @ViewBuilder
    private func detailRow(icon: String, label: String, value: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(accentColor.gradient)
                .frame(width: 28)
                .accessibilityHidden(true)
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.subheadline.bold())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func updateAppointment(status: AppointmentStatus, reason: String? = nil) async {
        guard let accessToken = auth.currentAccessToken,
              let doctorId = auth.currentUserId else {
            return
        }

        isSaving = true
        defer { isSaving = false }

        do {
            try await dataStore.updateDoctorAppointmentStatus(
                accessToken: accessToken,
                appointmentId: appointment.id,
                status: status,
                reason: reason
            )
            try await dataStore.refreshDoctorAppointmentsData(
                accessToken: accessToken,
                doctorId: doctorId
            )
            dismiss()
        } catch {
            return
        }
    }
}

#Preview {
    DoctorAppointmentsView()
        .environmentObject(HMSDataStore())
        .environmentObject(AuthService())
}
