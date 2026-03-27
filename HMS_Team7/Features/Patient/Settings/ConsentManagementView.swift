//
//  ConsentManagementView.swift
//  HMS
//
//  Hospital Management System — Patient Consent Management
//
//  Master Prompt §3.3 — Consent Management
//  Allows patients to view, grant, revoke, and manage data access
//  consents for their doctors. Supports emergency time-limited access.
//  All consent actions are crypto-enforced and audit-logged.
//

import SwiftUI

struct ConsentManagementView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var consentService: ConsentService

    @State private var showGrantSheet = false
    @State private var showEmergencySheet = false
    @State private var consentToRevoke: ConsentGrant?
    @State private var showRevokeConfirmation = false
    @State private var errorMessage: String?
    @State private var showSuccess = false
    @State private var successMessage = ""
    @State private var processingRequestIDs: Set<UUID> = []

    private let accentColor: Color = .blue

    private var currentPatientId: UUID {
        auth.currentUserId ?? dataStore.currentPatient.id
    }

    private var activeConsents: [ConsentGrant] {
        consentService.activeConsents.filter { $0.isActive }
    }

    private var revokedConsents: [ConsentGrant] {
        consentService.activeConsents.filter { !$0.isActive }
    }

    private var pendingDoctorRequests: [MedicalHistoryAccessRequest] {
        dataStore.pendingAccessRequests(for: currentPatientId)
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                ScrollView {
                    VStack(spacing: 24) {
                        // MARK: - Info Banner
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 10) {
                                Image(systemName: "lock.shield.fill")
                                    .font(.title2)
                                    .foregroundStyle(.green.gradient)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("E2E Encrypted Access")
                                        .font(.subheadline.bold())
                                    Text("Your data is encrypted end-to-end. Granting consent wraps your keys for the doctor's access. Revoking deletes their keys immediately.")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .padding(16)
                        .glassCard()
                        .padding(.horizontal, 20)
                        .animateOnAppear(delay: 0)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("E2E Encrypted Access. Your data is encrypted end-to-end. Granting consent wraps your keys for the doctor's access. Revoking deletes their keys immediately.")

                        if !pendingDoctorRequests.isEmpty {
                            doctorRequestsSection
                                .animateOnAppear(delay: 0.03)
                        }

                        // MARK: - Active Consents
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                SectionHeader(title: "Active Consents", icon: "checkmark.shield.fill")
                                Spacer()
                                Text("\(activeConsents.count)")
                                    .font(.caption.bold())
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(.green.gradient, in: .capsule)
                            }
                            .padding(.horizontal, 20)

                            if activeConsents.isEmpty {
                                EmptyStateView(
                                    icon: "hand.raised.slash.fill",
                                    title: "No Active Consents",
                                    message: "You haven't granted any doctor access to your records.",
                                    actionTitle: "Grant Access"
                                ) {
                                    showGrantSheet = true
                                }
                            } else {
                                ForEach(Array(activeConsents.enumerated()), id: \.element.id) { index, consent in
                                    consentCard(consent, isActive: true)
                                        .animateOnAppear(delay: 0.05 + Double(index) * 0.05)
                                }
                            }
                        }
                        .animateOnAppear(delay: 0.05)

                        // MARK: - Revoked History
                        if !revokedConsents.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                SectionHeader(title: "Revoked Access", icon: "clock.arrow.circlepath")
                                    .padding(.horizontal, 20)

                                ForEach(Array(revokedConsents.prefix(5).enumerated()), id: \.element.id) { index, consent in
                                    consentCard(consent, isActive: false)
                                        .animateOnAppear(delay: 0.15 + Double(index) * 0.05)
                                }
                            }
                        }

                        // MARK: - Emergency Access
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader(title: "Emergency Access", icon: "cross.circle.fill")
                                .padding(.horizontal, 20)

                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 10) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .font(.title3)
                                        .foregroundStyle(.orange.gradient)
                                        .accessibilityHidden(true)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Emergency Share")
                                            .font(.subheadline.bold())
                                        Text("Grant temporary full access (24 hours) to a doctor for emergencies. Access auto-revokes after the time window.")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }

                                Button {
                                    showEmergencySheet = true
                                } label: {
                                    HStack {
                                        Image(systemName: "bolt.shield.fill")
                                        Text("Grant Emergency Access")
                                            .font(.subheadline.bold())
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                }
                                .buttonStyle(.bordered)
                                .tint(.orange)
                            }
                            .padding(16)
                            .glassCard()
                            .padding(.horizontal, 20)
                        }
                        .animateOnAppear(delay: 0.2)

                        Spacer(minLength: 40)
                    }
                    .padding(.top, 10)
                }

                // Success banner
                if showSuccess {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.white)
                        Text(successMessage)
                            .font(.subheadline.bold())
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                    .background(.green.gradient, in: .rect(cornerRadius: 14))
                    .padding(.horizontal, 20)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(10)
                }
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
            .navigationTitle("Data Access")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showGrantSheet = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                            .foregroundStyle(accentColor.gradient)
                    }
                }
            }
            .sheet(isPresented: $showGrantSheet) {
                GrantConsentSheet()
            }
            .sheet(isPresented: $showEmergencySheet) {
                EmergencyAccessSheet()
            }
            .confirmationDialog(
                "Revoke Access",
                isPresented: $showRevokeConfirmation,
                titleVisibility: .visible
            ) {
                Button("Revoke Access", role: .destructive) {
                    if let consent = consentToRevoke {
                        revokeAccess(consent)
                    }
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("This doctor will immediately lose access to your encrypted data. This action is logged in the audit trail.")
            }
            .task {
                await consentService.loadConsents(
                    for: currentPatientId,
                    accessToken: auth.currentAccessToken
                )
            }
        }
        .task {
            await loadPendingRequests()
        }
    }

    private var doctorRequestsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(title: "Doctor Requests", icon: "envelope.badge.fill")
                Spacer()
                Text("\(pendingDoctorRequests.count)")
                    .font(.caption.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.orange.gradient, in: .capsule)
            }
            .padding(.horizontal, 20)

            ForEach(pendingDoctorRequests) { request in
                doctorRequestCard(request)
            }
        }
    }

    // MARK: - Consent Card

    @ViewBuilder
    private func consentCard(_ consent: ConsentGrant, isActive: Bool) -> some View {
        let doctor = dataStore.doctor(for: consent.doctorId)
        let dept = doctor.flatMap { dataStore.department(for: $0.departmentId) }

        VStack(spacing: 0) {
            HStack(spacing: 14) {
                ProfileAvatarView(
                    initials: doctor?.initials ?? "?",
                    size: 48,
                    color: isActive ? .teal : .gray
                )

                VStack(alignment: .leading, spacing: 4) {
                    Text("Dr. \(doctor?.name ?? "Unknown")")
                        .font(.headline)
                    if let dept {
                        Text(dept.name)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 4) {
                        Image(systemName: "clock")
                            .font(.caption2)
                        Text("Granted \(consent.grantedAt.relativeDateString)")
                            .font(.caption)
                    }
                    .foregroundStyle(.secondary)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 4) {
                    if isActive {
                        Image(systemName: "checkmark.shield.fill")
                            .font(.title3)
                            .foregroundStyle(.green.gradient)
                    } else {
                        Image(systemName: "xmark.shield.fill")
                            .font(.title3)
                            .foregroundStyle(.red.gradient)
                        if let revoked = consent.revokedAt {
                            Text(revoked.relativeDateString)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding(16)

            // Scope badges
            Divider()
            HStack(spacing: 8) {
                ForEach(consent.scope, id: \.rawValue) { scope in
                    scopeBadge(scope, isActive: isActive)
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            // Revoke button for active consents
            if isActive {
                Divider()
                Button(role: .destructive) {
                    consentToRevoke = consent
                    showRevokeConfirmation = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "xmark.circle.fill")
                        Text("Revoke Access")
                    }
                    .font(.caption.bold())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.bordered)
                .tint(.red)
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
        }
        .glassCard()
        .padding(.horizontal, 20)
    }

    @ViewBuilder
    private func scopeBadge(_ scope: ConsentScope, isActive: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: scopeIcon(scope))
                .font(.caption2)
            Text(scopeLabel(scope))
                .font(.caption2.bold())
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .foregroundStyle(isActive ? scopeColor(scope) : .secondary)
        .background(
            Capsule().fill((isActive ? scopeColor(scope) : .gray).opacity(0.15))
        )
    }

    private func scopeIcon(_ scope: ConsentScope) -> String {
        switch scope {
        case .medicalHistory: "heart.text.clipboard"
        case .prescriptions: "doc.text.fill"
        case .testResults: "flask.fill"
        }
    }

    private func scopeLabel(_ scope: ConsentScope) -> String {
        switch scope {
        case .medicalHistory: "Medical History"
        case .prescriptions: "Prescriptions"
        case .testResults: "Test Results"
        }
    }

    private func scopeColor(_ scope: ConsentScope) -> Color {
        switch scope {
        case .medicalHistory: .pink
        case .prescriptions: .blue
        case .testResults: .purple
        }
    }

    @ViewBuilder
    private func doctorRequestCard(_ request: MedicalHistoryAccessRequest) -> some View {
        let doctor = dataStore.doctor(for: request.doctorId)
        let department = doctor.flatMap { dataStore.department(for: $0.departmentId) }
        let isProcessing = processingRequestIDs.contains(request.id)

        VStack(spacing: 0) {
            HStack(spacing: 12) {
                ProfileAvatarView(initials: doctor?.initials ?? "?", size: 44, color: .orange)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Dr. \(doctor?.name ?? "Unknown")")
                        .font(.headline)
                    if let department {
                        Text(department.name)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text("Requested \(request.requestedAt.relativeDateString)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "clock.badge.questionmark.fill")
                    .foregroundStyle(.orange.gradient)
                    .font(.title3)
            }
            .padding(16)

            if let reason = request.reason, !reason.isEmpty {
                Divider()
                Text(reason)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
            }

            Divider()
            HStack(spacing: 8) {
                ForEach(request.scopes, id: \.rawValue) { scope in
                    scopeBadge(scope, isActive: true)
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider()
            HStack(spacing: 10) {
                Button(role: .destructive) {
                    rejectDoctorRequest(request)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "xmark.circle.fill")
                        Text("Reject")
                    }
                    .font(.caption.bold())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.bordered)
                .tint(.red)
                .disabled(isProcessing)

                Button {
                    approveDoctorRequest(request)
                } label: {
                    HStack(spacing: 6) {
                        if isProcessing {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(.white)
                        } else {
                            Image(systemName: "checkmark.shield.fill")
                        }
                        Text(isProcessing ? "Approving..." : "Approve")
                    }
                    .font(.caption.bold())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .disabled(isProcessing)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .glassCard()
        .padding(.horizontal, 20)
    }

    // MARK: - Actions

    private func revokeAccess(_ consent: ConsentGrant) {
        Task {
            do {
                try await consentService.revokeConsent(
                    consentId: consent.id,
                    patientId: currentPatientId,
                    doctorId: consent.doctorId,
                    accessToken: auth.currentAccessToken
                )
                dataStore.revokeLocalConsent(consent.id)
                HapticService.warning()
                showSuccessBanner("Access revoked successfully")
            } catch {
                HapticService.error()
                errorMessage = error.localizedDescription
            }
        }
    }

    private func approveDoctorRequest(_ request: MedicalHistoryAccessRequest) {
        guard !processingRequestIDs.contains(request.id) else { return }
        processingRequestIDs.insert(request.id)

        Task {
            defer { processingRequestIDs.remove(request.id) }
            do {
                let existing = dataStore.activeConsent(patientId: request.patientId, doctorId: request.doctorId)
                let mergedScopes: [ConsentScope]
                if let existing, existing.level == .fullAccess {
                    mergedScopes = ConsentScope.allCases
                } else {
                    let baseScopes = existing?.scope ?? []
                    mergedScopes = ConsentScope.allCases.filter { Set(baseScopes + request.scopes).contains($0) }
                }

                do {
                    try await consentService.grantConsent(
                        patientId: request.patientId,
                        doctorId: request.doctorId,
                        appointmentId: request.appointmentId,
                        scopes: mergedScopes,
                        accessToken: auth.currentAccessToken
                    )
                } catch ConsentError.alreadyGranted {
                    // Backend already has an active grant; continue local resolution.
                }

                if let accessToken = auth.currentAccessToken {
                    try await consentService.respondToMedicalHistoryRequest(
                        requestId: request.id,
                        approved: true,
                        responseNote: "Approved by patient",
                        accessToken: accessToken
                    )
                }

                dataStore.resolveMedicalHistoryRequest(
                    request.id,
                    approved: true,
                    responseNote: "Approved by patient"
                )
                await consentService.loadConsents(
                    for: currentPatientId,
                    accessToken: auth.currentAccessToken
                )
                await markRequestNotificationHandled(request.id)
                showSuccessBanner("Access request approved")
            } catch {
                HapticService.error()
                errorMessage = error.localizedDescription
            }
        }
    }

    private func rejectDoctorRequest(_ request: MedicalHistoryAccessRequest) {
        guard !processingRequestIDs.contains(request.id) else { return }
        processingRequestIDs.insert(request.id)
        Task {
            defer { processingRequestIDs.remove(request.id) }
            do {
                if let accessToken = auth.currentAccessToken {
                    try await consentService.respondToMedicalHistoryRequest(
                        requestId: request.id,
                        approved: false,
                        responseNote: "Rejected by patient",
                        accessToken: accessToken
                    )
                }
                dataStore.resolveMedicalHistoryRequest(
                    request.id,
                    approved: false,
                    responseNote: "Rejected by patient"
                )
                await markRequestNotificationHandled(request.id)
                showSuccessBanner("Request declined")
            } catch {
                HapticService.error()
                errorMessage = error.localizedDescription
            }
        }
    }

    private func showSuccessBanner(_ message: String) {
        successMessage = message
        HapticService.success()
        withAnimation(.spring(response: 0.4)) {
            showSuccess = true
        }
        Task {
            try? await Task.sleep(for: .seconds(3))
            withAnimation(.spring(response: 0.4)) {
                showSuccess = false
            }
        }
    }

    @MainActor
    private func loadPendingRequests() async {
        guard let accessToken = auth.currentAccessToken else { return }

        do {
            let requests = try await consentService.loadMedicalHistoryRequests(
                patientId: currentPatientId,
                accessToken: accessToken
            )
            for request in requests {
                dataStore.upsertAccessRequest(request)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func makeAccessRequest(from notification: InAppNotification) -> MedicalHistoryAccessRequest? {
        guard let payload = notification.payload,
              let patientId = UUID(uuidString: payload["patient_id"] ?? ""),
              let doctorId = UUID(uuidString: payload["doctor_id"] ?? ""),
              patientId == currentPatientId else { return nil }

        let scopes = (payload["scopes"] ?? ConsentScope.medicalHistory.rawValue)
            .split(separator: ",")
            .compactMap { ConsentScope(rawValue: String($0)) }
        let appointmentId = payload["appointment_id"].flatMap(UUID.init)

        return MedicalHistoryAccessRequest(
            id: notification.id,
            patientId: patientId,
            doctorId: doctorId,
            appointmentId: appointmentId,
            scopes: scopes.isEmpty ? [.medicalHistory] : scopes,
            reason: payload["reason"].flatMap { $0.isEmpty ? nil : $0 },
            status: .pending,
            requestedAt: notification.createdAt,
            respondedAt: nil,
            responseNote: nil
        )
    }

    private func markRequestNotificationHandled(_ requestId: UUID) async {
        guard let accessToken = auth.currentAccessToken,
              let baseURL = SupabaseConfig.url else { return }

        var selectComponents = URLComponents(
            url: baseURL
                .appendingPathComponent("rest")
                .appendingPathComponent("v1")
                .appendingPathComponent("in_app_notifications"),
            resolvingAgainstBaseURL: false
        )
        selectComponents?.queryItems = [
            URLQueryItem(name: "select", value: "id,payload"),
            URLQueryItem(name: "user_id", value: "eq.\(currentPatientId.uuidString.lowercased())"),
            URLQueryItem(name: "type", value: "eq.\(NotificationType.recordAccessRequested.rawValue)"),
            URLQueryItem(name: "is_read", value: "eq.false")
        ]
        guard let selectURL = selectComponents?.url else { return }

        var selectRequest = URLRequest(url: selectURL)
        selectRequest.httpMethod = "GET"
        selectRequest.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        selectRequest.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        selectRequest.setValue("application/json", forHTTPHeaderField: "Accept")

        guard let (data, _) = try? await URLSession.shared.data(for: selectRequest),
              let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return }

        let matchingIDs = rows.compactMap { row -> String? in
            guard let id = row["id"] as? String,
                  let payload = row["payload"] as? [String: Any],
                  let payloadRequestId = payload["request_id"] as? String,
                  payloadRequestId.lowercased() == requestId.uuidString.lowercased() else {
                return nil
            }
            return id
        }

        for notificationID in matchingIDs {
            var patchComponents = URLComponents(
                url: baseURL
                    .appendingPathComponent("rest")
                    .appendingPathComponent("v1")
                    .appendingPathComponent("in_app_notifications"),
                resolvingAgainstBaseURL: false
            )
            patchComponents?.queryItems = [
                URLQueryItem(name: "id", value: "eq.\(notificationID)")
            ]
            guard let patchURL = patchComponents?.url else { continue }

            var patchRequest = URLRequest(url: patchURL)
            patchRequest.httpMethod = "PATCH"
            patchRequest.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
            patchRequest.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            patchRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
            patchRequest.setValue("application/json", forHTTPHeaderField: "Accept")
            patchRequest.httpBody = try? JSONSerialization.data(withJSONObject: ["is_read": true])
            _ = try? await URLSession.shared.data(for: patchRequest)
        }
    }
}

// MARK: - Grant Consent Sheet

struct GrantConsentSheet: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var consentService: ConsentService
    @Environment(\.dismiss) private var dismiss

    @State private var selectedDoctor: HMSDoctor?
    @State private var selectedScopes: Set<ConsentScope> = []
    @State private var isSaving = false
    @State private var isSaved = false
    @State private var errorMessage: String?

    private let accentColor: Color = .blue

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    if isSaved {
                        grantConfirmationView
                    } else {
                        doctorSelectionSection
                        if selectedDoctor != nil {
                            scopeSelectionSection
                            grantButtonSection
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
            .navigationTitle("Grant Access")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(isSaved ? "Done" : "Cancel") { dismiss() }
                        .foregroundStyle(isSaved ? .blue : .red)
                }
            }
        }
    }

    private func scopeLabel(_ scope: ConsentScope) -> String {
        switch scope {
        case .medicalHistory: "Medical History"
        case .prescriptions: "Prescriptions"
        case .testResults: "Test Results"
        }
    }

    private func scopeDescription(_ scope: ConsentScope) -> String {
        switch scope {
        case .medicalHistory: "Access to your medical history, scanned documents, and health records."
        case .prescriptions: "Access to your prescription history and current medications."
        case .testResults: "Access to your lab test results and diagnostic reports."
        }
    }

    // MARK: - Extracted Sub-Views

    private var grantConfirmationView: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.shield.fill")
                .font(.system(size: 56))
                .foregroundStyle(Color.green.gradient)
                .symbolEffect(.bounce, value: isSaved)
            Text("Access Granted")
                .font(.title2.bold())
            Text("The selected doctor can now access your encrypted records for the chosen scopes.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(30)
        .glassCard()
        .padding(.horizontal, 20)
    }

    private var doctorSelectionSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Select Doctor", icon: "stethoscope")
                .padding(.horizontal, 20)

            ForEach(dataStore.doctors) { doctor in
                let dept = dataStore.department(for: doctor.departmentId)
                Button {
                    withAnimation(.spring(response: 0.3)) {
                        selectedDoctor = doctor
                    }
                } label: {
                    HStack(spacing: 12) {
                        ProfileAvatarView(initials: doctor.initials, size: 44, color: .teal)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Dr. \(doctor.name)")
                                .font(.subheadline.bold())
                            Text(dept?.name ?? doctor.specialization)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if selectedDoctor?.id == doctor.id {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(accentColor.gradient)
                        }
                    }
                    .foregroundStyle(.primary)
                }
                .padding(12)
                .glassCard()
                .padding(.horizontal, 20)
            }
        }
        .animateOnAppear(delay: 0)
    }

    private var scopeSelectionSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Access Scopes", icon: "lock.open.fill")
                .padding(.horizontal, 20)

            Text("Choose which types of data this doctor can access:")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 20)

            ForEach([ConsentScope.medicalHistory, .prescriptions, .testResults], id: \.rawValue) { scope in
                Button {
                    withAnimation(.spring(response: 0.3)) {
                        if selectedScopes.contains(scope) {
                            selectedScopes.remove(scope)
                        } else {
                            selectedScopes.insert(scope)
                        }
                    }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: selectedScopes.contains(scope) ? "checkmark.square.fill" : "square")
                            .foregroundStyle(selectedScopes.contains(scope) ? accentColor.gradient : Color.gray.gradient)
                            .font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(scopeLabel(scope))
                                .font(.subheadline.bold())
                            Text(scopeDescription(scope))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .foregroundStyle(.primary)
                }
                .padding(12)
                .glassCard()
                .padding(.horizontal, 20)
            }
        }
        .animateOnAppear(delay: 0.1)
    }

    @ViewBuilder
    private var grantButtonSection: some View {
        if !selectedScopes.isEmpty {
            if let error = errorMessage {
                ErrorTextView(message: error)
                    .padding(.horizontal, 20)
            }

            Button {
                grantAccess()
            } label: {
                HStack {
                    if isSaving {
                        ProgressView()
                            .tint(.white)
                    }
                    Image(systemName: "checkmark.shield.fill")
                    Text(isSaving ? "Granting..." : "Grant Access")
                        .font(.headline.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .buttonStyle(.glassProminent)
            .tint(Color.green)
            .disabled(isSaving)
            .padding(.horizontal, 20)
            .animateOnAppear(delay: 0.15)
        }
    }

    private func grantAccess() {
        guard let doctor = selectedDoctor else { return }
        isSaving = true
        errorMessage = nil

        Task {
            do {
                let patientId = auth.currentUserId ?? dataStore.currentPatient.id
                try await consentService.grantConsent(
                    patientId: patientId,
                    doctorId: doctor.id,
                    scopes: Array(selectedScopes),
                    accessToken: auth.currentAccessToken
                )
                dataStore.upsertLocalConsentGrant(
                    patientId: patientId,
                    doctorId: doctor.id,
                    scopes: Array(selectedScopes),
                    level: .selected
                )
                withAnimation(.spring(response: 0.4)) {
                    isSaved = true
                    isSaving = false
                }
            } catch {
                errorMessage = error.localizedDescription
                isSaving = false
            }
        }
    }
}

// MARK: - Emergency Access Sheet

struct EmergencyAccessSheet: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var consentService: ConsentService
    @Environment(\.dismiss) private var dismiss

    @State private var selectedDoctor: HMSDoctor?
    @State private var durationHours = 24
    @State private var confirmationText = ""
    @State private var isSaving = false
    @State private var isSaved = false
    @State private var errorMessage: String?

    private let accentColor: Color = .orange
    private let confirmationPhrase = "EMERGENCY"

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    if isSaved {
                        emergencyConfirmationView
                    } else {
                        emergencyWarningBanner
                        emergencyDoctorSelection
                        if selectedDoctor != nil {
                            emergencyDurationPicker
                            emergencyConfirmationField
                            emergencyGrantButton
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
            .navigationTitle("Emergency Access")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(isSaved ? "Done" : "Cancel") { dismiss() }
                        .foregroundStyle(isSaved ? .blue : .red)
                }
            }
        }
    }

    // MARK: - Extracted Sub-Views

    private var emergencyConfirmationView: some View {
        VStack(spacing: 16) {
            Image(systemName: "bolt.shield.fill")
                .font(.system(size: 56))
                .foregroundStyle(Color.orange.gradient)
                .symbolEffect(.bounce, value: isSaved)
            Text("Emergency Access Granted")
                .font(.title2.bold())
            Text("Full access granted for \(durationHours) hours. Access will auto-revoke after the time window expires.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(30)
        .glassCard()
        .padding(.horizontal, 20)
    }

    private var emergencyWarningBanner: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title2)
                    .foregroundStyle(Color.red.gradient)
                Text("Emergency Access")
                    .font(.headline)
                    .foregroundStyle(.red)
            }
            Text("This grants FULL access to ALL your medical data including medical history, prescriptions, and test results. Only use this in genuine emergencies.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .glassCard()
        .padding(.horizontal, 20)
        .animateOnAppear(delay: 0)
    }

    private var emergencyDoctorSelection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Emergency Doctor", icon: "stethoscope")
                .padding(.horizontal, 20)

            ForEach(dataStore.doctors) { doctor in
                let dept = dataStore.department(for: doctor.departmentId)
                Button {
                    withAnimation(.spring(response: 0.3)) {
                        selectedDoctor = doctor
                    }
                } label: {
                    HStack(spacing: 12) {
                        ProfileAvatarView(initials: doctor.initials, size: 44, color: .teal)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Dr. \(doctor.name)")
                                .font(.subheadline.bold())
                            Text(dept?.name ?? doctor.specialization)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if selectedDoctor?.id == doctor.id {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(accentColor.gradient)
                        }
                    }
                    .foregroundStyle(.primary)
                }
                .padding(12)
                .glassCard()
                .padding(.horizontal, 20)
            }
        }
        .animateOnAppear(delay: 0.05)
    }

    private var emergencyDurationPicker: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Access Duration", icon: "clock.fill")
                .padding(.horizontal, 20)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach([6, 12, 24, 48], id: \.self) { hours in
                        Button {
                            withAnimation(.spring(response: 0.3)) {
                                durationHours = hours
                            }
                        } label: {
                            Text("\(hours)h")
                                .font(.caption.bold())
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .foregroundStyle(durationHours == hours ? .white : .primary)
                                .background {
                                    if durationHours == hours {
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
        .animateOnAppear(delay: 0.1)
    }

    private var emergencyConfirmationField: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Confirm", icon: "exclamationmark.lock.fill")
                .padding(.horizontal, 20)

            Text("Type \"\(confirmationPhrase)\" to confirm emergency access:")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 20)

            FloatingTextField(
                icon: "exclamationmark.triangle",
                placeholder: "Confirmation",
                text: $confirmationText,
                accentColor: accentColor
            )
            .textInputAutocapitalization(.characters)
            .padding(.horizontal, 20)
        }
        .animateOnAppear(delay: 0.15)
    }

    @ViewBuilder
    private var emergencyGrantButton: some View {
        if let error = errorMessage {
            ErrorTextView(message: error)
                .padding(.horizontal, 20)
        }

        Button {
            grantEmergency()
        } label: {
            HStack {
                if isSaving {
                    ProgressView()
                        .tint(.white)
                }
                Image(systemName: "bolt.shield.fill")
                Text(isSaving ? "Granting..." : "Grant Emergency Access")
                    .font(.headline.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
        }
        .controlSize(.large)
        .buttonStyle(.glassProminent)
        .tint(Color.red)
        .disabled(isSaving || confirmationText != confirmationPhrase)
        .padding(.horizontal, 20)
        .animateOnAppear(delay: 0.2)
    }

    private func grantEmergency() {
        guard let doctor = selectedDoctor else { return }
        guard confirmationText == confirmationPhrase else {
            errorMessage = "Please type \"\(confirmationPhrase)\" to confirm."
            return
        }

        isSaving = true
        errorMessage = nil

        Task {
            do {
                let patientId = auth.currentUserId ?? dataStore.currentPatient.id
                try await consentService.grantEmergencyAccess(
                    patientId: patientId,
                    doctorId: doctor.id,
                    durationHours: durationHours,
                    accessToken: auth.currentAccessToken
                )
                dataStore.upsertLocalConsentGrant(
                    patientId: patientId,
                    doctorId: doctor.id,
                    scopes: ConsentScope.allCases,
                    level: .fullAccess
                )
                withAnimation(.spring(response: 0.4)) {
                    isSaved = true
                    isSaving = false
                }
            } catch {
                errorMessage = error.localizedDescription
                isSaving = false
            }
        }
    }
}

#Preview {
    ConsentManagementView()
        .environmentObject(HMSDataStore())
        .environmentObject(AuthService())
        .environmentObject(ConsentService(
            database: MockDatabaseService(),
            cryptoService: CryptoService()
        ))
}
