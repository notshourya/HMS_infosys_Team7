//
//  DoctorAppointmentDetailView.swift
//  HMS_Team7
//
//  Push-navigation detail view for an appointment, shown from the Schedule tab.
//

import SwiftUI

struct DoctorAppointmentDetailView: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var dataStore: HMSDataStore

    let appointment: HMSAppointment

    @State private var showConsultationCompletion = false
    @State private var showCancelAlert = false
    @State private var cancelReason = ""
    @State private var isSaving = false
    @State private var showMarkFollowUpAlert = false
    @State private var followUpReasonInput = ""
    @State private var isMarkingFollowUp = false
    @State private var markFollowUpError: String?
    @State private var showRescheduleRequestAlert = false
    @State private var rescheduleRequestReason = ""
    @State private var isSendingRescheduleRequest = false
    @State private var actionError: String?
    @State private var consent: ConsentGrant? = nil
    @State private var isRequestingAccess = false
    @State private var accessRequested = false

    private let accentColor: Color = .teal

    private var patient: HMSPatient? { dataStore.patient(for: appointment.patientId) }
    private var dept: Department? { dataStore.department(for: appointment.departmentId) }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                patientHeader
                appointmentDetails
                medicalRecordsSection
                actionButtons
                Spacer(minLength: 40)
            }
            .padding(.top, 10)
        }
        .background {
            RadialGradient(
                colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                center: .top, startRadius: 10, endRadius: 1000
            )
            .ignoresSafeArea()
        }
        .navigationTitle(patient?.fullName ?? "Appointment")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showConsultationCompletion) {
            ConsultationCompletionView(appointment: appointment)
        }
        .alert("Mark Follow-Up Required", isPresented: $showMarkFollowUpAlert) {
            TextField("Reason (optional)", text: $followUpReasonInput)
            Button("Mark Follow-Up") { Task { await markFollowUp() } }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("The patient will be notified to book a follow-up appointment.")
        }
        .alert("Cancel Appointment", isPresented: $showCancelAlert) {
            TextField("Reason (optional)", text: $cancelReason)
            Button("Cancel Appointment", role: .destructive) {
                Task {
                    await updateAppointment(
                        status: .cancelled,
                        reason: cancelReason.isEmpty ? "Cancelled by doctor" : cancelReason
                    )
                }
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("The patient will be notified that this appointment was cancelled.")
        }
        .alert("Request Reschedule", isPresented: $showRescheduleRequestAlert) {
            TextField("Reason (optional)", text: $rescheduleRequestReason)
            Button("Send Request") {
                Task { await requestReschedule() }
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("The patient will receive a notification asking them to reschedule this appointment.")
        }
        .task { await loadConsent() }
    }

    // MARK: - Patient Header

    private var patientHeader: some View {
        VStack(spacing: 14) {
            ProfileAvatarView(initials: patient?.initials ?? "?", size: 72, color: .blue)

            VStack(spacing: 6) {
                Text(patient?.fullName ?? "Patient")
                    .font(.title2.bold())

                HStack(spacing: 16) {
                    if let p = patient {
                        Label("\(p.age) yrs", systemImage: "calendar")
                        Label(p.gender.capitalized, systemImage: "person")
                        if let bt = p.bloodType {
                            Label(bt, systemImage: "drop.fill")
                                .foregroundStyle(.red)
                        }
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            statusBadge
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 20)
        .padding(.bottom, 8)
        .animateOnAppear(delay: 0)
    }

    private var statusBadge: some View {
        HStack(spacing: 6) {
            Image(systemName: appointment.status.icon)
            Text(appointment.status.displayName)
                .font(.caption.bold())
        }
        .foregroundStyle(statusColor)
        .padding(.horizontal, 12).padding(.vertical, 5)
        .background(Capsule().fill(statusColor.opacity(0.12)))
    }

    private var statusColor: Color {
        switch appointment.status {
        case .pending:        .orange
        case .confirmed:      accentColor
        case .completed:      .green
        case .cancelled:      .red
        case .followUpPending: .purple
        case .declined:       .red
        case .inProgress:     .blue
        default:              .secondary
        }
    }

    // MARK: - Appointment Details

    private var appointmentDetails: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionHeader(title: "Appointment Details", icon: "calendar")
                .padding(.horizontal, 20)

            VStack(spacing: 0) {
                if let dept {
                    detailRow(icon: "building.2.fill", label: "Department", value: dept.name)
                    Divider().padding(.leading, 52)
                }
                detailRow(icon: "calendar", label: "Date", value: appointment.scheduledDate.mediumDateString)
                Divider().padding(.leading, 52)
                detailRow(icon: "clock", label: "Time", value: appointment.timeSlot)
                if appointment.isFollowUp {
                    Divider().padding(.leading, 52)
                    detailRow(icon: "arrow.uturn.right.circle.fill", label: "Type", value: "Follow-Up Appointment")
                }
                if let reason = appointment.reasonText, !reason.isEmpty {
                    Divider().padding(.leading, 52)
                    detailRow(icon: "text.quote", label: "Notes", value: reason)
                }
            }
            .glassCard()
            .padding(.horizontal, 20)
        }
        .animateOnAppear(delay: 0.05)
    }

    @ViewBuilder
    private func detailRow(icon: String, label: String, value: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(accentColor.gradient)
                .frame(width: 28)
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.subheadline.bold())
                .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    // MARK: - Medical Records

    private var medicalRecordsSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionHeader(title: "Medical Records Access", icon: "doc.text.magnifyingglass")
                .padding(.horizontal, 20)

            VStack(spacing: 0) {
                if let c = consent, c.isActive {
                    switch c.level {
                    case .fullAccess:
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
                            Text("Full access granted by patient")
                                .font(.subheadline)
                            Spacer()
                        }
                        .padding(16)

                    case .selected:
                        ForEach(Array(ConsentScope.allCases.enumerated()), id: \.element) { index, scope in
                            let granted = c.scope.contains(scope)
                            if index > 0 { Divider().padding(.leading, 52) }
                            HStack(spacing: 12) {
                                Image(systemName: granted ? "checkmark.circle.fill" : "xmark.circle")
                                    .foregroundStyle(granted ? Color.green : Color(.tertiaryLabel))
                                    .frame(width: 28)
                                Image(systemName: scope.icon).font(.caption).foregroundStyle(.secondary)
                                Text(scope.displayName).font(.subheadline)
                                    .foregroundStyle(granted ? .primary : .secondary)
                                Spacer()
                            }
                            .padding(.horizontal, 16).padding(.vertical, 12)
                        }

                    case .none:
                        noAccessRow
                    }
                } else {
                    noAccessRow
                }
            }
            .glassCard()
            .padding(.horizontal, 20)
        }
        .animateOnAppear(delay: 0.1)
    }

    private var noAccessRow: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("No Records Shared")
                    .font(.subheadline.bold())
                Text("Patient hasn't shared medical data for this appointment.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                Task { await requestAccess() }
            } label: {
                if isRequestingAccess {
                    ProgressView().scaleEffect(0.8)
                } else if accessRequested {
                    Label("Requested", systemImage: "checkmark").font(.caption.bold()).foregroundStyle(.green)
                } else {
                    Label("Request", systemImage: "arrow.up.forward.circle").font(.caption.bold())
                }
            }
            .buttonStyle(.bordered)
            .tint(accessRequested ? .green : .blue)
            .disabled(accessRequested || isRequestingAccess)
            .controlSize(.small)
        }
        .padding(16)
    }

    // MARK: - Action Buttons

    @ViewBuilder
    private var actionButtons: some View {
        VStack(spacing: 12) {
            if canRequestReschedule {
                Button {
                    rescheduleRequestReason = ""
                    showRescheduleRequestAlert = true
                } label: {
                    HStack {
                        if isSendingRescheduleRequest {
                            ProgressView().tint(.orange)
                        } else {
                            Image(systemName: "arrow.triangle.2.circlepath")
                        }
                        Text(isSendingRescheduleRequest ? "Sending Request..." : "Request Reschedule")
                            .font(.headline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .buttonStyle(.glass)
                .tint(Color.orange.gradient)
                .disabled(isSaving || isMarkingFollowUp || isSendingRescheduleRequest)
            }

            if canCancelAppointment {
                Button {
                    cancelReason = ""
                    showCancelAlert = true
                } label: {
                    HStack {
                        Image(systemName: "calendar.badge.minus")
                        Text("Cancel Appointment")
                            .font(.headline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .buttonStyle(.glass)
                .tint(Color.red.gradient)
                .disabled(isSaving || isMarkingFollowUp || isSendingRescheduleRequest)
            }

            if appointment.status == .confirmed || appointment.status == .inProgress {
                Button {
                    showConsultationCompletion = true
                } label: {
                    HStack {
                        Image(systemName: "checkmark.seal.fill")
                        Text("Complete Appointment").font(.headline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .buttonStyle(.glassProminent)
                .tint(Color.green.gradient)
                .disabled(isMarkingFollowUp)

                Button {
                    followUpReasonInput = ""
                    showMarkFollowUpAlert = true
                } label: {
                    HStack {
                        if isMarkingFollowUp { ProgressView().tint(.purple) }
                        else { Image(systemName: "arrow.uturn.backward.circle.fill") }
                        Text(isMarkingFollowUp ? "Marking…" : "Mark Follow-Up Required")
                            .font(.headline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .buttonStyle(.glass)
                .tint(Color.purple.gradient)
                .disabled(isMarkingFollowUp)
            }

            if let err = actionError ?? markFollowUpError {
                Text(err).font(.caption).foregroundStyle(.red).multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 20)
        .animateOnAppear(delay: 0.15)
    }

    private var canRequestReschedule: Bool {
        switch appointment.status {
        case .confirmed, .inProgress, .followUpPending, .rescheduled:
            return true
        case .completed, .cancelled, .declined:
            return false
        case .pending:
            return true
        }
    }

    private var canCancelAppointment: Bool {
        switch appointment.status {
        case .confirmed, .followUpPending, .rescheduled:
            return true
        case .pending:
            return true
        case .inProgress, .completed, .cancelled, .declined:
            return false
        }
    }

    // MARK: - Actions

    private func loadConsent() async {
        guard let doctorId = auth.currentUserId else { return }
        consent = dataStore.activeConsent(patientId: appointment.patientId, doctorId: doctorId)
    }

    private func requestAccess() async {
        guard let baseURL = SupabaseConfig.url,
              let token = auth.currentAccessToken,
              let doctorId = auth.currentUserId else { return }
        isRequestingAccess = true
        defer { isRequestingAccess = false }

        let url = baseURL.appendingPathComponent("rest/v1/in_app_notifications")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.httpBody = try? JSONSerialization.data(withJSONObject: [
            "user_id": appointment.patientId.uuidString.lowercased(),
            "type":    "record_access_requested",
            "title":   "Records Access Request",
            "body":    "Dr. \(auth.currentUserName) is requesting access to your medical records.",
            "payload": ["appointment_id": appointment.id.uuidString.lowercased(),
                        "doctor_id": doctorId.uuidString.lowercased()]
        ] as [String: Any])

        if let (_, resp) = try? await URLSession.shared.data(for: req),
           let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) {
            accessRequested = true
            HapticService.success()
        } else {
            HapticService.error()
        }
    }

    private func markFollowUp() async {
        guard let baseURL = SupabaseConfig.url, let token = auth.currentAccessToken else { return }
        isMarkingFollowUp = true
        actionError = nil
        defer { isMarkingFollowUp = false }

        var payload: [String: Any] = ["p_appointment_id": appointment.id.uuidString.lowercased()]
        if !followUpReasonInput.isEmpty { payload["p_reason"] = followUpReasonInput }

        let rpcURL = baseURL.appendingPathComponent("rest/v1/rpc/mark_follow_up")
        var req = URLRequest(url: rpcURL)
        req.httpMethod = "POST"
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)

        if let (_, resp) = try? await URLSession.shared.data(for: req),
           let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) {
            markFollowUpError = nil
            HapticService.success()
            if let id = auth.currentUserId {
                try? await dataStore.refreshDoctorAppointmentsData(accessToken: token, doctorId: id)
            }
        } else {
            markFollowUpError = "Failed to mark follow-up. Please try again."
            HapticService.error()
        }
    }

    private func requestReschedule() async {
        guard let token = auth.currentAccessToken,
              let doctorId = auth.currentUserId else { return }

        isSendingRescheduleRequest = true
        actionError = nil
        defer { isSendingRescheduleRequest = false }

        do {
            try await dataStore.requestDoctorAppointmentReschedule(
                accessToken: token,
                appointmentId: appointment.id,
                doctorName: auth.currentUserName,
                reason: rescheduleRequestReason
            )
            try await dataStore.refreshDoctorAppointmentsData(accessToken: token, doctorId: doctorId)
            HapticService.success()
        } catch {
            actionError = error.localizedDescription
            HapticService.error()
        }
    }

    private func updateAppointment(status: AppointmentStatus, reason: String? = nil) async {
        guard let token = auth.currentAccessToken, let doctorId = auth.currentUserId else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await dataStore.updateDoctorAppointmentStatus(
                accessToken: token,
                appointmentId: appointment.id,
                status: status,
                reason: reason
            )
            try await dataStore.refreshDoctorAppointmentsData(accessToken: token, doctorId: doctorId)
            HapticService.success()
        } catch {
            HapticService.error()
        }
    }
}
