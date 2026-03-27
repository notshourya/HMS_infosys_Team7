//
//  DoctorAppointmentDetailView.swift
//  HMS_Team7
//
//  Push-navigation detail view for an appointment, shown from the Schedule tab.
//

import SwiftUI
import QuickLook

struct DoctorAppointmentDetailView: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var consentService: ConsentService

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
    @State private var sharedMedicalHistory: [MedicalHistoryEntry] = []
    @State private var isLoadingMedicalHistory = false
    @State private var medicalHistoryPreviewURL: URL?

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
        .quickLookPreview($medicalHistoryPreviewURL)
        .task { await loadAppointmentMedicalAccess() }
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
                    detailRow(icon: "arrow.uturn.right.circle.fill", label: "Type", value: "Follow-Up")
                }
                if let reason = appointment.followUpReason, !reason.isEmpty {
                    Divider().padding(.leading, 52)
                    detailRow(icon: "text.quote", label: "Follow-Up Reason", value: reason)
                }
                if [.cancelled, .declined].contains(appointment.status),
                   let reason = appointment.declineReason, !reason.isEmpty {
                    Divider().padding(.leading, 52)
                    detailRow(icon: "xmark.circle", label: "Cancel Reason", value: reason)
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

                        medicalHistoryEntriesView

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

                        if c.scope.contains(.medicalHistory) {
                            medicalHistoryEntriesView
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

    @ViewBuilder
    private var medicalHistoryEntriesView: some View {
        if isLoadingMedicalHistory {
            HStack(spacing: 10) {
                ProgressView().scaleEffect(0.8)
                Text("Loading shared medical records…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
        } else if sharedMedicalHistory.isEmpty {
            HStack(spacing: 10) {
                Image(systemName: "doc.text")
                    .foregroundStyle(.secondary)
                Text("No uploaded medical records were shared for this patient yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(16)
        } else {
            Divider().padding(.leading, 52)

            VStack(spacing: 0) {
                ForEach(Array(sharedMedicalHistory.enumerated()), id: \.element.id) { index, record in
                    if index > 0 { Divider().padding(.leading, 52) }
                    Button {
                        Task { await openMedicalRecord(record) }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "doc.viewfinder")
                                .foregroundStyle(.orange)
                                .frame(width: 28)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(record.attachmentMetadata?.fileName ?? record.title)
                                    .font(.subheadline.bold())
                                    .foregroundStyle(.primary)
                                Text(record.eventDate.mediumDateString)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2.bold())
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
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
            }

        }
        .padding(.horizontal, 20)
        .animateOnAppear(delay: 0.15)
    }

    // MARK: - Actions

    private func loadAppointmentMedicalAccess() async {
        guard let doctorId = auth.currentUserId,
              let accessToken = auth.currentAccessToken else { return }

        do {
            let requests = try await consentService.loadMedicalHistoryRequestsForDoctor(
                doctorId: doctorId,
                patientId: appointment.patientId,
                accessToken: accessToken
            )
            requests.forEach { dataStore.upsertAccessRequest($0) }
            accessRequested = requests.contains { $0.status == .pending }
        } catch {
            accessRequested = dataStore.latestMedicalHistoryRequest(
                patientId: appointment.patientId,
                doctorId: doctorId
            )?.status == .pending
        }

        do {
            consent = try await consentService.fetchConsent(
                patientId: appointment.patientId,
                doctorId: doctorId,
                appointmentId: appointment.id,
                accessToken: accessToken
            )
            if let consent {
                dataStore.upsertLocalConsentGrant(
                    patientId: consent.patientId,
                    doctorId: consent.doctorId,
                    scopes: consent.scope,
                    level: consent.level,
                    appointmentId: consent.appointmentId
                )
            }
        } catch {
            consent = dataStore.activeConsent(
                patientId: appointment.patientId,
                doctorId: doctorId,
                appointmentId: appointment.id
            )
        }

        guard let consent, consent.isActive else {
            sharedMedicalHistory = []
            return
        }

        let canViewMedicalHistory = consent.level == .fullAccess || consent.scope.contains(.medicalHistory)
        guard canViewMedicalHistory else {
            sharedMedicalHistory = []
            return
        }

        isLoadingMedicalHistory = true
        defer { isLoadingMedicalHistory = false }

        do {
            let history = try await LabResultService.shared.fetchMedicalHistory(
                patientId: appointment.patientId,
                accessToken: accessToken
            )
            sharedMedicalHistory = history.filter(\.isUploadedDocument)
        } catch {
            sharedMedicalHistory = []
        }
    }

    private func requestAccess() async {
        guard let baseURL = SupabaseConfig.url,
              let token = auth.currentAccessToken,
              let doctorId = auth.currentUserId else { return }
        isRequestingAccess = true
        defer { isRequestingAccess = false }

        do {
            let request = try await consentService.createMedicalHistoryRequest(
                patientId: appointment.patientId,
                doctorId: doctorId,
                appointmentId: appointment.id,
                scopes: [.medicalHistory],
                reason: "Access requested from appointment details.",
                accessToken: token
            )

            let url = baseURL.appendingPathComponent("rest/v1/in_app_notifications")
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.httpBody = try? JSONSerialization.data(withJSONObject: [
                "user_id": appointment.patientId.uuidString.lowercased(),
                "type": NotificationType.recordAccessRequested.rawValue,
                "title": "Records Access Request",
                "body": "Dr. \(auth.currentUserName) is requesting access to your medical records.",
                "payload": [
                    "request_id": request.id.uuidString.lowercased(),
                    "appointment_id": appointment.id.uuidString.lowercased(),
                    "doctor_id": doctorId.uuidString.lowercased(),
                    "patient_id": appointment.patientId.uuidString.lowercased(),
                    "scopes": ConsentScope.medicalHistory.rawValue,
                    "reason": request.reason ?? ""
                ]
            ] as [String: Any])

            if let (_, resp) = try? await URLSession.shared.data(for: req),
               let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                dataStore.upsertAccessRequest(request)
                accessRequested = true
                HapticService.success()
            } else {
                dataStore.upsertAccessRequest(request)
                accessRequested = true
                HapticService.success()
            }
        } catch {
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
            medicalHistoryPreviewURL = tmpURL
        } catch {
            medicalHistoryPreviewURL = nil
        }
    }
}
