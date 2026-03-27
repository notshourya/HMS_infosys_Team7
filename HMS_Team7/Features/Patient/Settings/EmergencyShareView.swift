//
//  EmergencyShareView.swift
//  HMS
//
//  Hospital Management System — Emergency Medical Share
//  Phase 6: Patient grants temporary, time-limited full access
//  to their medical history for emergency room visits or second opinions.
//  Creates a consent_grant with scope=all, auto-expires after configurable duration.
//

import SwiftUI

struct EmergencyShareView: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var consentService: ConsentService

    @State private var selectedDoctor: HMSDoctor?
    @State private var durationHours: Int = 24
    @State private var isGranting = false
    @State private var showConfirmation = false
    @State private var showSuccess = false
    @State private var searchText = ""
    @State private var errorMessage: String?

    @Environment(\.dismiss) private var dismiss

    private let accentColor: Color = .red

    private let durationOptions = [
        (1, "1 hour"),
        (6, "6 hours"),
        (12, "12 hours"),
        (24, "24 hours"),
        (48, "48 hours"),
        (72, "72 hours")
    ]

    private var filteredDoctors: [HMSDoctor] {
        if searchText.isEmpty {
            return dataStore.doctors
        }
        return dataStore.doctors.filter {
            $0.fullName.localizedCaseInsensitiveContains(searchText) ||
            $0.specialization.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    emergencyBanner
                    activeSharesSection
                    doctorSelectionSection
                    durationSelector
                    grantButton
                    privacyNote
                    Spacer(minLength: 40)
                }
                .padding(.top, 10)
            }
            .background {
                RadialGradient(
                    colors: [accentColor.opacity(0.15), Color(.systemGroupedBackground)],
                    center: .top,
                    startRadius: 10,
                    endRadius: 1000
                )
                .ignoresSafeArea()
            }
            .navigationTitle("Emergency Share")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(.headline)
                }
            }
            .alert("Confirm Emergency Share", isPresented: $showConfirmation) {
                Button("Grant Access", role: .destructive) {
                    Task { await grantEmergencyAccess() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                if let doctor = selectedDoctor {
                    Text("Grant \(doctor.fullName) full access to your medical history, prescriptions, and test results for \(durationOptions.first { $0.0 == durationHours }?.1 ?? "\(durationHours)h"). Access will auto-expire. You can revoke at any time.")
                }
            }
            .alert("Access Granted", isPresented: $showSuccess) {
                Button("OK") { dismiss() }
            } message: {
                Text("Emergency access has been granted. It will automatically expire after the selected duration.")
            }
            .task {
                guard let patientId = auth.currentUserId else { return }
                await consentService.loadConsents(
                    for: patientId,
                    accessToken: auth.currentAccessToken
                )
            }
        }
    }

    // MARK: - Emergency Banner

    private var emergencyBanner: some View {
        HStack(spacing: 14) {
            Image(systemName: "cross.circle.fill")
                .font(.largeTitle)
                .foregroundStyle(accentColor.gradient)
                .symbolEffect(.pulse, options: .repeating)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text("Emergency Medical Access")
                    .font(.headline.bold())
                Text("Share your full medical history with a doctor for a limited time. Ideal for ER visits or urgent consultations.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .glassCard()
        .padding(.horizontal, 20)
        .animateOnAppear(delay: 0)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Emergency Medical Access. Share your full medical history with a doctor for a limited time.")
    }

    // MARK: - Active Emergency Shares

    private var activeSharesSection: some View {
        let emergencyGrants = consentService.activeConsents.filter {
            $0.scope.count == 3 && $0.isActive
        }

        return Group {
            if !emergencyGrants.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(title: "Active Emergency Shares", icon: "shield.fill")
                        .padding(.horizontal, 20)

                    ForEach(emergencyGrants) { grant in
                        activeShareCard(grant)
                    }
                }
                .animateOnAppear(delay: 0.05)
            }
        }
    }

    @ViewBuilder
    private func activeShareCard(_ grant: ConsentGrant) -> some View {
        let doctor = dataStore.doctor(for: grant.doctorId)

        HStack(spacing: 14) {
            Image(systemName: "person.badge.shield.checkmark.fill")
                .font(.title2)
                .foregroundStyle(.green.gradient)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(doctor?.fullName ?? "Doctor")
                    .font(.headline)
                Text("Granted \(grant.grantedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 4) {
                    ForEach(grant.scope, id: \.self) { scope in
                        Text(scope.rawValue.capitalized)
                            .font(.system(size: 9).bold())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.green.opacity(0.15)))
                    }
                }
            }

            Spacer()

            Button {
                Task {
                    try? await consentService.revokeConsent(
                        consentId: grant.id,
                        patientId: grant.patientId,
                        doctorId: grant.doctorId,
                        accessToken: auth.currentAccessToken
                    )
                }
            } label: {
                Text("Revoke")
                    .font(.caption.bold())
                    .foregroundStyle(.red)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.red.opacity(0.12)))
            }
        }
        .padding(14)
        .glassCard()
        .padding(.horizontal, 20)
    }

    // MARK: - Doctor Selection

    private var doctorSelectionSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Select Doctor", icon: "stethoscope")
                .padding(.horizontal, 20)

            // Search bar
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search by name or specialty...", text: $searchText)
                    .textFieldStyle(.plain)
                if !searchText.isEmpty {
                    Button { searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(12)
            .glassCard()
            .padding(.horizontal, 20)

            // Doctor list
            ForEach(filteredDoctors.prefix(6)) { doctor in
                Button {
                    withAnimation(.spring(response: 0.3)) {
                        selectedDoctor = doctor
                    }
                } label: {
                    doctorRow(doctor)
                }
                .buttonStyle(.plain)
            }
        }
        .animateOnAppear(delay: 0.1)
    }

    @ViewBuilder
    private func doctorRow(_ doctor: HMSDoctor) -> some View {
        let isSelected = selectedDoctor?.id == doctor.id
        let dept = dataStore.department(for: doctor.departmentId)

        HStack(spacing: 14) {
            Circle()
                .fill(isSelected ? accentColor.gradient : Color.gray.gradient)
                .frame(width: 40, height: 40)
                .overlay {
                    Image(systemName: "stethoscope")
                        .font(.body)
                        .foregroundStyle(.white)
                }

            VStack(alignment: .leading, spacing: 2) {
                Text(doctor.fullName)
                    .font(.headline)
                Text("\(doctor.specialization) • \(dept?.name ?? "General")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(accentColor.gradient)
            }
        }
        .padding(14)
        .glassCard()
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 20)
                    .stroke(accentColor, lineWidth: 2)
            }
        }
        .padding(.horizontal, 20)
    }

    // MARK: - Duration Selector

    private var durationSelector: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Access Duration", icon: "clock.fill")
                .padding(.horizontal, 20)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(durationOptions, id: \.0) { hours, label in
                        Button {
                            withAnimation(.spring(response: 0.3)) {
                                durationHours = hours
                            }
                        } label: {
                            Text(label)
                                .font(.subheadline.bold())
                                .foregroundStyle(durationHours == hours ? .white : .primary)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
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

            HStack(spacing: 8) {
                Image(systemName: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("Access automatically expires after the selected duration. You can revoke access at any time before expiry.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20)
        }
        .animateOnAppear(delay: 0.15)
    }

    // MARK: - Grant Button

    private var grantButton: some View {
        VStack(spacing: 8) {
            Button {
                showConfirmation = true
            } label: {
                HStack {
                    if isGranting {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: "shield.checkered")
                        Text("Grant Emergency Access")
                            .font(.headline.weight(.semibold))
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .buttonStyle(.glassProminent)
            .disabled(selectedDoctor == nil || isGranting)
            .padding(.horizontal, 20)

            if let error = errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 20)
            }
        }
        .animateOnAppear(delay: 0.2)
    }

    // MARK: - Privacy Note

    private var privacyNote: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.shield.fill")
                .font(.caption)
                .foregroundStyle(.green)
            VStack(alignment: .leading, spacing: 2) {
                Text("Privacy Protected")
                    .font(.caption.bold())
                Text("Access is crypto-enforced using E2EE. When revoked, the doctor can no longer decrypt your data even if cached.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 20)
        .animateOnAppear(delay: 0.25)
    }

    // MARK: - Actions

    private func grantEmergencyAccess() async {
        guard let doctor = selectedDoctor, let patientId = auth.currentUserId else { return }

        isGranting = true
        errorMessage = nil

        do {
            try await consentService.grantEmergencyAccess(
                patientId: patientId,
                doctorId: doctor.id,
                durationHours: durationHours,
                accessToken: auth.currentAccessToken
            )
            HapticService.success()
            showSuccess = true
        } catch {
            HapticService.error()
            errorMessage = error.localizedDescription
        }

        isGranting = false
    }
}

#Preview {
    EmergencyShareView()
        .environmentObject(AuthService())
        .environmentObject(HMSDataStore())
        .environmentObject(ConsentService(database: MockDatabaseService(), cryptoService: CryptoService()))
}
