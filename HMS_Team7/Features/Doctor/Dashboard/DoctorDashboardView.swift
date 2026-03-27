//
//  DoctorDashboardView.swift
//  HMS
//
//  Hospital Management System — Doctor Dashboard
//

import SwiftUI
import Combine

@MainActor
final class NurseBedAvailabilityViewModel: ObservableObject {
    struct BedRow: Decodable, Identifiable, Hashable {
        let id: UUID
        let bedNumber: String
        let ward: String?
        let room: String?
        let status: String
        let currentPatientId: UUID?
        let assignedNurseId: UUID?
        let notes: String?

        enum CodingKeys: String, CodingKey {
            case id
            case bedNumber = "bed_number"
            case ward
            case room
            case status
            case currentPatientId = "current_patient_id"
            case assignedNurseId = "assigned_nurse_id"
            case notes
        }

        var statusBadgeTitle: String {
            switch status.lowercased() {
            case "available", "free":
                return "Free"
            case "occupied":
                return "Occupied"
            case "under_cleaning", "cleaning", "under cleaning", "maintenance":
                return "Under Cleaning"
            case "reserved":
                return "Reserved"
            default:
                return status.replacingOccurrences(of: "_", with: " ").capitalized
            }
        }

        var statusColor: Color {
            .teal
        }

        var locationLabel: String {
            let trimmedWard = ward?.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedRoom = room?.trimmingCharacters(in: .whitespacesAndNewlines)
            let components: [String] = [trimmedWard, trimmedRoom].compactMap { value in
                guard let value, !value.isEmpty else { return nil }
                return value
            }
            return components.isEmpty ? "Location unavailable" : components.joined(separator: " • ")
        }
    }

    struct PatientOption: Decodable, Identifiable, Hashable {
        let id: UUID
        let email: String
        let fullName: String?

        enum CodingKeys: String, CodingKey {
            case id
            case email
            case fullName = "full_name"
        }

        var displayName: String {
            let trimmed = fullName?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (trimmed?.isEmpty == false ? trimmed! : email)
        }
    }

    enum BedStatusOption: String, CaseIterable, Identifiable {
        case occupied
        case underCleaning = "under_cleaning"
        case available

        var id: String { rawValue }

        var title: String {
            switch self {
            case .occupied: "Occupied"
            case .underCleaning: "Under Cleaning"
            case .available: "Free"
            }
        }

        var color: Color {
            .teal
        }

        var backendCandidates: [String] {
            switch self {
            case .occupied:
                return ["occupied"]
            case .available:
                return ["available", "free"]
            case .underCleaning:
                return ["maintenance", "under_cleaning", "cleaning", "under cleaning"]
            }
        }
    }

    @Published private(set) var beds: [BedRow] = []
    @Published private(set) var patients: [PatientOption] = []
    @Published var isLoading = false
    @Published var isUpdating = false
    @Published var errorMessage: String?
    @Published var successMessage: String?

    func loadHandlingExpiredSession(auth: AuthService) async {
        guard let token = auth.currentAccessToken else {
            errorMessage = "Sign in again to load bed availability."
            return
        }

        await load(accessToken: token)

        if let errorMessage, isExpiredTokenError(errorMessage) {
            await auth.refreshSession()
            guard let refreshedToken = auth.currentAccessToken else {
                self.errorMessage = "Session expired. Please sign in again."
                return
            }

            await load(accessToken: refreshedToken)

            if let retryError = self.errorMessage, isExpiredTokenError(retryError) {
                self.errorMessage = "Session expired. Please sign in again."
            }
        }
    }

    func load(accessToken: String) async {
        isLoading = true
        errorMessage = nil
        successMessage = nil

        do {
            async let bedsTask = fetchBeds(accessToken: accessToken)
            async let patientsTask = fetchPatients(accessToken: accessToken)
            let (beds, patients) = try await (bedsTask, patientsTask)
            self.beds = beds
            self.patients = patients
            errorMessage = nil
        } catch {
            if !shouldIgnore(error) {
                errorMessage = userFacingMessage(for: error)
            }
        }

        isLoading = false
    }

    func patientName(for patientId: UUID?) -> String? {
        guard let patientId else { return nil }
        return patients.first(where: { $0.id == patientId })?.displayName
    }

    func updateBed(
        bedId: UUID,
        nurseId: UUID?,
        status: BedStatusOption,
        patientId: UUID?,
        accessToken: String
    ) async -> Bool {
        isUpdating = true
        errorMessage = nil
        successMessage = nil

        let resolvedPatientId = status == .occupied ? patientId : nil

        do {
            try await patchBedWithFallback(
                bedId: bedId,
                nurseId: nurseId,
                status: status,
                patientId: resolvedPatientId,
                accessToken: accessToken
            )

            if status == .occupied, let resolvedPatientId {
                try? await insertBedAssignment(
                    bedId: bedId,
                    patientId: resolvedPatientId,
                    nurseId: nurseId,
                    accessToken: accessToken
                )
            } else {
                try? await releaseOpenAssignments(
                    bedId: bedId,
                    accessToken: accessToken
                )
            }

            let refreshedBeds = try await fetchBeds(accessToken: accessToken)
            beds = refreshedBeds
            successMessage = "Bed status updated successfully."
            isUpdating = false
            return true
        } catch {
            if !shouldIgnore(error) {
                errorMessage = userFacingMessage(for: error)
            }
            isUpdating = false
            return false
        }
    }

    private func fetchBeds(accessToken: String) async throws -> [BedRow] {
        let request = try makeRequest(
            path: "rest/v1/beds",
            queryItems: [
                URLQueryItem(name: "select", value: "id,bed_number,ward,room,status,current_patient_id,assigned_nurse_id,notes"),
                URLQueryItem(name: "order", value: "ward.asc.nullslast,room.asc.nullslast,bed_number.asc"),
            ],
            accessToken: accessToken
        )
        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
        return try JSONDecoder().decode([BedRow].self, from: data)
    }

    private func fetchPatients(accessToken: String) async throws -> [PatientOption] {
        let request = try makeRequest(
            path: "rest/v1/profiles",
            queryItems: [
                URLQueryItem(name: "select", value: "id,email,full_name"),
                URLQueryItem(name: "role", value: "eq.patient"),
                URLQueryItem(name: "is_active", value: "eq.true"),
                URLQueryItem(name: "order", value: "full_name.asc.nullslast"),
            ],
            accessToken: accessToken
        )
        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
        return try JSONDecoder().decode([PatientOption].self, from: data)
    }

    private func patchBed(
        bedId: UUID,
        nurseId: UUID?,
        statusValue: String,
        status: BedStatusOption,
        patientId: UUID?,
        accessToken: String
    ) async throws {
        var request = try makeRequest(
            path: "rest/v1/beds",
            queryItems: [
                URLQueryItem(name: "id", value: "eq.\(bedId.uuidString.lowercased())"),
            ],
            accessToken: accessToken,
            method: "PATCH"
        )
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let assignedNurseId: UUID?
        switch status {
        case .occupied, .underCleaning:
            assignedNurseId = nurseId
        case .available:
            assignedNurseId = nil
        }

        let payload: [String: Any?] = [
            "status": statusValue,
            "current_patient_id": patientId?.uuidString.lowercased(),
            "assigned_nurse_id": assignedNurseId?.uuidString.lowercased(),
            "updated_at": Self.iso8601.string(from: Date()),
        ]

        request.httpBody = try JSONSerialization.data(withJSONObject: payload.mapValues { $0 ?? NSNull() })
        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
    }

    private func patchBedWithFallback(
        bedId: UUID,
        nurseId: UUID?,
        status: BedStatusOption,
        patientId: UUID?,
        accessToken: String
    ) async throws {
        var lastError: Error?

        for candidate in status.backendCandidates {
            do {
                try await patchBed(
                    bedId: bedId,
                    nurseId: nurseId,
                    statusValue: candidate,
                    status: status,
                    patientId: patientId,
                    accessToken: accessToken
                )
                return
            } catch {
                lastError = error
                let message = (error as NSError).localizedDescription.lowercased()
                let isEnumError = message.contains("22p02") || message.contains("invalid input value for enum")
                if !isEnumError {
                    throw error
                }
            }
        }

        if status == .underCleaning {
            throw NSError(domain: "NurseBeds", code: 22, userInfo: [
                NSLocalizedDescriptionKey: "Cleaning status is not configured in the database yet."
            ])
        }

        throw lastError ?? NSError(domain: "NurseBeds", code: -1, userInfo: [
            NSLocalizedDescriptionKey: "Unable to update bed status."
        ])
    }

    private func insertBedAssignment(
        bedId: UUID,
        patientId: UUID,
        nurseId: UUID?,
        accessToken: String
    ) async throws {
        var request = try makeRequest(
            path: "rest/v1/bed_assignments",
            queryItems: [],
            accessToken: accessToken,
            method: "POST"
        )
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("return=representation", forHTTPHeaderField: "Prefer")

        let payload: [String: Any?] = [
            "bed_id": bedId.uuidString.lowercased(),
            "patient_id": patientId.uuidString.lowercased(),
            "assigned_by": nurseId?.uuidString.lowercased(),
            "assigned_at": Self.iso8601.string(from: Date()),
        ]

        request.httpBody = try JSONSerialization.data(withJSONObject: payload.mapValues { $0 ?? NSNull() })
        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
    }

    private func releaseOpenAssignments(
        bedId: UUID,
        accessToken: String
    ) async throws {
        var request = try makeRequest(
            path: "rest/v1/bed_assignments",
            queryItems: [
                URLQueryItem(name: "bed_id", value: "eq.\(bedId.uuidString.lowercased())"),
                URLQueryItem(name: "released_at", value: "is.null"),
            ],
            accessToken: accessToken,
            method: "PATCH"
        )
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "released_at": Self.iso8601.string(from: Date())
        ])
        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
    }

    private func makeRequest(
        path: String,
        queryItems: [URLQueryItem],
        accessToken: String,
        method: String = "GET"
    ) throws -> URLRequest {
        guard let baseURL = SupabaseConfig.url else {
            throw URLError(.badURL)
        }

        var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)
        components?.queryItems = queryItems

        guard let url = components?.url else {
            throw URLError(.badURL)
        }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        return request
    }

    private func validate(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse, 200..<300 ~= http.statusCode else {
            let message = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw NSError(domain: "NurseBeds", code: (response as? HTTPURLResponse)?.statusCode ?? -1, userInfo: [
                NSLocalizedDescriptionKey: message
            ])
        }
    }

    private func isExpiredTokenError(_ message: String) -> Bool {
        let normalized = message.lowercased()
        return normalized.contains("jwt expired") || normalized.contains("pgrst303")
    }

    private func shouldIgnore(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return true }
        return nsError.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "cancelled"
    }

    private func userFacingMessage(for error: Error) -> String {
        let nsError = error as NSError
        let message = nsError.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        if isExpiredTokenError(message) {
            return "Session expired. Please sign in again."
        }
        if message.contains("22P02"), message.lowercased().contains("bed_status") {
            return "This bed status is not configured in the database yet."
        }
        return message.isEmpty ? "Something went wrong. Please try again." : message
    }

    private static let iso8601: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
}

struct DoctorDashboardView: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var dataStore: HMSDataStore
    @Binding var selectedTab: DoctorContentView.DoctorTab

    private let accentColor: Color = .teal
    @EnvironmentObject var notifService: NotificationService
    @StateObject private var bedVM = NurseBedAvailabilityViewModel()
    @State private var showProfile = false
    @State private var selectedBed: NurseBedAvailabilityViewModel.BedRow?
    @State private var loadErrorMessage: String?

    private var isNurseDashboard: Bool { auth.userRole == .nurse }

    private var doctorAppointments: [HMSAppointment] {
        guard let doctorId = auth.currentUserId else { return [] }
        return dataStore.appointmentsForDoctor(doctorId)
    }

    private var todayAppointments: [HMSAppointment] {
        doctorAppointments
            .filter { Calendar.current.isDateInToday($0.scheduledAt) }
            .sorted { $0.scheduledAt < $1.scheduledAt }
    }

    private var upcomingAppointments: [HMSAppointment] {
        doctorAppointments
            .filter {
                $0.scheduledDate > Date()
                    && [.confirmed, .inProgress, .followUpPending, .rescheduled].contains($0.status)
            }
            .sorted { $0.scheduledDate < $1.scheduledDate }
    }

    private var completedCount: Int {
        doctorAppointments.filter { $0.status == .completed }.count
    }

    private var followUpCount: Int {
        doctorAppointments.filter { $0.status == .followUpPending }.count
    }

    private var pendingFollowUps: [HMSAppointment] {
        doctorAppointments
            .filter { $0.status == .followUpPending }
            .sorted { $0.scheduledDate < $1.scheduledDate }
    }

    private var greetingSubtitle: String {
        let count = todayAppointments.count
        if isNurseDashboard {
            let free = freeBedCount
            return free == 0 ? "All beds are currently occupied" : "\(free) bed\(free == 1 ? "" : "s") available right now"
        }
        if count == 0 { return "Your schedule is clear for today" }
        return "You have \(count) patient\(count == 1 ? "" : "s") today"
    }

    private var freeBedCount: Int {
        bedVM.beds.filter { ["available", "free"].contains($0.status.lowercased()) }.count
    }

    private var occupiedBedCount: Int {
        bedVM.beds.filter { $0.status.lowercased() == "occupied" }.count
    }

    private var cleaningBedCount: Int {
        bedVM.beds.filter { ["under_cleaning", "cleaning", "under cleaning", "maintenance"].contains($0.status.lowercased()) }.count
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    // MARK: - Greeting
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Good \(greetingPeriod),")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        Text(isNurseDashboard ? "Nurse \(auth.currentUserName)" : "Dr. \(auth.currentUserName)")
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                        Text(greetingSubtitle)
                            .font(.subheadline)
                            .foregroundStyle(accentColor.opacity(0.8))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
                    .animateOnAppear(delay: 0)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Good \(greetingPeriod), Dr. \(auth.currentUserName). \(greetingSubtitle)")

                    // MARK: - Stats Row
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            if isNurseDashboard {
                                DashboardStatPill(icon: "bed.double.fill", label: "Free Beds", value: "\(freeBedCount)", color: .teal)
                                DashboardStatPill(icon: "person.fill.checkmark", label: "Occupied", value: "\(occupiedBedCount)", color: .teal)
                                DashboardStatPill(icon: "sparkles", label: "Cleaning", value: "\(cleaningBedCount)", color: .teal)
                            } else {
                                DashboardStatPill(icon: "person.2.fill", label: "Patients Today", value: "\(todayAppointments.count)", color: .teal)
                                DashboardStatPill(icon: "calendar.badge.clock", label: "Scheduled", value: "\(upcomingAppointments.count)", color: .blue)
                                DashboardStatPill(icon: "checkmark.circle.fill", label: "Completed", value: "\(completedCount)", color: .green)
                                DashboardStatPill(icon: "arrow.uturn.backward.circle.fill", label: "Follow-Ups", value: "\(followUpCount)", color: .orange)
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.1)

                    if isNurseDashboard {
                        nurseBedAvailabilitySection
                            .animateOnAppear(delay: 0.2)
                    } else {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader(title: "Today's Schedule", icon: "calendar")
                                .padding(.horizontal, 20)

                            if let loadErrorMessage {
                                Text(loadErrorMessage)
                                    .font(.footnote)
                                    .foregroundStyle(.red)
                                    .padding(.horizontal, 20)
                            }

                            if dataStore.isSyncingAppointments && todayAppointments.isEmpty {
                                ProgressView("Loading today's appointments...")
                                    .padding(.horizontal, 20)
                            } else if todayAppointments.isEmpty {
                                EmptyStateView(
                                    icon: "calendar.badge.checkmark",
                                    title: "No Appointments Today",
                                    message: "Your schedule is clear for today."
                                )
                            } else {
                                ForEach(Array(todayAppointments.enumerated()), id: \.element.id) { index, appointment in
                                    doctorAppointmentCard(appointment)
                                        .padding(.horizontal, 20)
                                        .animateOnAppear(delay: 0.15 + Double(index) * 0.06)
                                }
                            }
                        }
                        .animateOnAppear(delay: 0.2)
                    }

                    // MARK: - Pending Follow-Ups (Doctor only)
                    if !isNurseDashboard && !pendingFollowUps.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader(title: "Pending Follow-Ups", icon: "arrow.uturn.backward.circle.fill")
                                .padding(.horizontal, 20)

                            VStack(spacing: 0) {
                                ForEach(Array(pendingFollowUps.enumerated()), id: \.element.id) { index, appt in
                                    let patient = dataStore.patient(for: appt.patientId)
                                    if index > 0 { Divider().padding(.horizontal, 16) }
                                    HStack(spacing: 14) {
                                        ProfileAvatarView(
                                            initials: patient?.initials ?? "?",
                                            size: 40,
                                            color: .orange
                                        )
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(patient?.fullName ?? "Patient")
                                                .font(.subheadline.bold())
                                            if let reason = appt.followUpReason, !reason.isEmpty {
                                                Text(reason)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                            }
                                        }
                                        Spacer()
                                        Text("Book Follow-Up")
                                            .font(.caption.bold())
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 7)
                                            .background(Capsule().fill(Color.orange.gradient))
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 12)
                                }
                            }
                            .glassCard()
                            .padding(.horizontal, 20)
                        }
                        .animateOnAppear(delay: 0.27)
                    }

                    // MARK: - Quick Actions
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: "Quick Actions", icon: "bolt.fill")
                            .padding(.horizontal, 20)

                        LazyVGrid(columns: [
                            GridItem(.flexible(), spacing: 12),
                            GridItem(.flexible(), spacing: 12)
                        ], spacing: 12) {
                            if isNurseDashboard {
                                quickAction(icon: "person.crop.rectangle.fill", title: "Patient Records", color: .blue) {
                                    selectedTab = .patients
                                }
                                NavigationLink {
                                    NurseBedAvailabilityScreen(vm: bedVM, selectedBed: $selectedBed)
                                } label: {
                                    quickActionCard(icon: "bed.double.fill", title: "Bed Availability", color: .teal)
                                }
                                .buttonStyle(.plain)
                            } else {
                                quickAction(icon: "doc.text.fill", title: "Write Prescription", color: .teal) {
                                    selectedTab = .patients
                                }
                                quickAction(icon: "testtube.2", title: "Order Lab Test", color: .purple) {
                                    selectedTab = .patients
                                }
                                quickAction(icon: "calendar.badge.clock", title: "My Schedule", color: .pink) {
                                    selectedTab = .schedule
                                }
                                quickAction(icon: "person.crop.rectangle.fill", title: "Patient Records", color: .blue) {
                                    selectedTab = .patients
                                }
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.3)

                    Spacer(minLength: 40)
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
            .navigationTitle("Dashboard")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 14) {
                        NotificationBellButton(accentColor: accentColor)
                        Button {
                            showProfile = true
                        } label: {
                            ProfileAvatarView(
                                initials: String(auth.currentUserName.prefix(2)).uppercased(),
                                size: 32,
                                color: accentColor
                            )
                        }
                        .accessibilityLabel("Profile")
                    }
                }
            }
            .task(id: auth.currentUserId, priority: .background) {
                guard let userId = auth.currentUserId,
                      let token = auth.currentAccessToken else { return }
                await notifService.load(userId: userId, accessToken: token)
            }
            .task(id: auth.currentUserId) {
                guard isNurseDashboard else { return }
                await bedVM.loadHandlingExpiredSession(auth: auth)
            }
            .sheet(isPresented: $showProfile) {
                DoctorProfileSheet()
            }
            .task(id: auth.currentUserId) {
                await refreshLoop()
            }
        }
    }

    @ViewBuilder
    private func doctorAppointmentCard(_ appointment: HMSAppointment) -> some View {
        let patient = dataStore.patient(for: appointment.patientId)

        HStack(spacing: 14) {
            ProfileAvatarView(
                initials: patient?.initials ?? "?",
                size: 48,
                color: .blue
            )

            VStack(alignment: .leading, spacing: 4) {
                Text(patient?.fullName ?? "Patient")
                    .font(.headline)
                Text(appointment.timeSlot)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let consultationType = consultationType(for: appointment) {
                    Text("Consultation: \(consultationType)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer()

            VStack(spacing: 4) {
                Image(systemName: appointment.status.icon)
                    .foregroundStyle(accentColor.gradient)
                Text(appointment.status.displayName)
                    .font(.caption2.bold())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .glassCard()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(patient?.fullName ?? "Patient") at \(appointment.timeSlot)\(consultationType(for: appointment).map { ", consultation type: \($0)" } ?? ""). Status: \(appointment.status.displayName)")
    }

    @ViewBuilder
    private func quickAction(icon: String, title: String, color: Color, action: @escaping () -> Void = {}) -> some View {
        Button {
            HapticService.selection()
            action()
        } label: {
            quickActionCard(icon: icon, title: title, color: color)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private func quickActionCard(icon: String, title: String, color: Color) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(color.gradient)
                .accessibilityHidden(true)
            Text(title)
                .font(.caption.bold())
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        .glassCard()
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var greetingPeriod: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 0..<12: return "Morning"
        case 12..<17: return "Afternoon"
        default: return "Evening"
        }
    }

    private func consultationType(for appointment: HMSAppointment) -> String? {
        let trimmed = appointment.reasonText?.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed?.isEmpty == false ? trimmed : nil
    }

    @ViewBuilder
    private var nurseBedAvailabilitySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Bed Availability", icon: "bed.double.fill")
                .padding(.horizontal, 20)

            if let error = bedVM.errorMessage {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 20)
            }

            if bedVM.isLoading && bedVM.beds.isEmpty {
                ProgressView("Loading bed availability...")
                    .padding(.horizontal, 20)
            } else if bedVM.beds.isEmpty {
                EmptyStateView(
                    icon: "bed.double",
                    title: "No Beds Available",
                    message: ""
                )
            } else {
                VStack(spacing: 0) {
                    HStack(spacing: 12) {
                        Text("Bed")
                            .frame(width: 92, alignment: .leading)
                        Text("Location")
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text("Status")
                            .frame(width: 120, alignment: .trailing)
                    }
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)

                    ForEach(Array(bedVM.beds.enumerated()), id: \.element.id) { index, bed in
                        VStack(spacing: 0) {
                            HStack(spacing: 12) {
                                Text(bed.bedNumber)
                                    .font(.subheadline.weight(.semibold))
                                    .frame(width: 92, alignment: .leading)
                                Text(bed.locationLabel)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(bed.statusBadgeTitle)
                                    .font(.caption.bold())
                                    .foregroundStyle(bed.statusColor)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        Capsule()
                                            .fill(bed.statusColor.opacity(0.14))
                                    )
                                    .frame(width: 120, alignment: .trailing)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)

                            if index < bedVM.beds.count - 1 {
                                Divider()
                                    .padding(.leading, 16)
                            }
                        }
                    }
                }
                .glassCard()
                .padding(.horizontal, 20)
            }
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
            if isNurseDashboard {
                await bedVM.loadHandlingExpiredSession(auth: auth)
                loadErrorMessage = nil
                return
            } else {
                try await dataStore.refreshDoctorAppointmentsData(
                    accessToken: accessToken,
                    doctorId: doctorId
                )
            }
            loadErrorMessage = nil
        } catch {
            loadErrorMessage = error.localizedDescription
        }
    }
}

struct NurseBedsHubView: View {
    @StateObject private var vm = NurseBedAvailabilityViewModel()
    @State private var selectedBed: NurseBedAvailabilityViewModel.BedRow?

    var body: some View {
        NavigationStack {
            NurseBedAvailabilityScreen(vm: vm, selectedBed: $selectedBed)
        }
    }
}

struct NurseBedAvailabilityScreen: View {
    private enum BedFilter: String, Identifiable {
        case free
        case occupied
        case cleaning

        var id: String { rawValue }
    }

    @EnvironmentObject var auth: AuthService
    @ObservedObject var vm: NurseBedAvailabilityViewModel
    @Binding var selectedBed: NurseBedAvailabilityViewModel.BedRow?

    private let accentColor: Color = .teal
    @State private var selectedFilter: BedFilter? = nil

    private var filteredBeds: [NurseBedAvailabilityViewModel.BedRow] {
        guard let selectedFilter else { return vm.beds }

        switch selectedFilter {
        case .free:
            return vm.beds.filter { ["available", "free"].contains($0.status.lowercased()) }
        case .occupied:
            return vm.beds.filter { $0.status.lowercased() == "occupied" }
        case .cleaning:
            return vm.beds.filter { ["under_cleaning", "cleaning", "under cleaning", "maintenance"].contains($0.status.lowercased()) }
        }
    }

    private var emptyStateTitle: String {
        switch selectedFilter {
        case .free:
            return "No Free Beds"
        case .occupied:
            return "No Occupied Beds"
        case .cleaning:
            return "No Cleaning Beds"
        case .none:
            return "No Beds Available"
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if vm.successMessage != nil || vm.errorMessage != nil {
                    Color.clear
                        .frame(height: 0)
                        .onAppear {
                            vm.successMessage = nil
                            vm.errorMessage = nil
                        }
                }

                if let error = vm.errorMessage {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding(.horizontal, 20)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        filterPill(icon: "bed.double.fill", label: "Free Beds", value: "\(vm.beds.filter { ["available", "free"].contains($0.status.lowercased()) }.count)", color: .teal, filter: .free)
                        filterPill(icon: "person.fill.checkmark", label: "Occupied", value: "\(vm.beds.filter { $0.status.lowercased() == "occupied" }.count)", color: .teal, filter: .occupied)
                        filterPill(icon: "sparkles", label: "Cleaning", value: "\(vm.beds.filter { ["under_cleaning", "cleaning", "under cleaning", "maintenance"].contains($0.status.lowercased()) }.count)", color: .teal, filter: .cleaning)
                    }
                    .padding(.horizontal, 20)
                }

                if filteredBeds.isEmpty {
                    EmptyStateView(
                        icon: "bed.double",
                        title: emptyStateTitle,
                        message: ""
                    )
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(filteredBeds.enumerated()), id: \.element.id) { index, bed in
                            Button {
                                selectedBed = bed
                            } label: {
                                VStack(spacing: 0) {
                                    HStack(spacing: 14) {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(bed.bedNumber)
                                                .font(.headline)
                                                .foregroundStyle(.primary)
                                            Text(bed.locationLabel)
                                                .font(.subheadline)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(2)
                                                .fixedSize(horizontal: false, vertical: true)
                                            if let patientName = vm.patientName(for: bed.currentPatientId) {
                                                Text(patientName)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }

                                        Spacer()

                                        VStack(alignment: .trailing, spacing: 8) {
                                            Text(bed.statusBadgeTitle)
                                                .font(.caption.bold())
                                                .foregroundStyle(bed.statusColor)
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 6)
                                                .background(
                                                    Capsule()
                                                        .fill(bed.statusColor.opacity(0.14))
                                                )

                                            Image(systemName: "square.and.pencil")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(accentColor)
                                        }
                                    }
                                    .padding(16)

                                    if index < filteredBeds.count - 1 {
                                        Divider()
                                            .padding(.leading, 16)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .glassCard()
                    .padding(.horizontal, 20)
                }
            }
            .padding(.bottom, 24)
        }
        .background {
            RadialGradient(
                colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                center: .top,
                startRadius: 10,
                endRadius: 900
            )
            .ignoresSafeArea()
        }
        .navigationTitle("Bed Availability")
        .task {
            guard vm.beds.isEmpty else { return }
            await vm.loadHandlingExpiredSession(auth: auth)
        }
        .refreshable {
            await vm.loadHandlingExpiredSession(auth: auth)
        }
        .sheet(item: $selectedBed) { bed in
            NurseBedStatusEditorView(
                vm: vm,
                bed: bed
            )
            .environmentObject(auth)
        }
    }

    @ViewBuilder
    private func filterPill(
        icon: String,
        label: String,
        value: String,
        color: Color,
        filter: BedFilter
    ) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                selectedFilter = selectedFilter == filter ? nil : filter
            }
        } label: {
            DashboardStatPill(icon: icon, label: label, value: value, color: color)
                .overlay(
                    RoundedRectangle(cornerRadius: 999, style: .continuous)
                        .stroke(selectedFilter == filter ? color.opacity(0.6) : Color.clear, lineWidth: 2)
                )
                .opacity(selectedFilter == nil || selectedFilter == filter ? 1 : 0.72)
                .scaleEffect(selectedFilter == filter ? 1.02 : 1)
        }
        .buttonStyle(.plain)
    }
}

private struct NurseBedStatusEditorView: View {
    @EnvironmentObject var auth: AuthService
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var vm: NurseBedAvailabilityViewModel

    let bed: NurseBedAvailabilityViewModel.BedRow
    private let accentColor: Color = .teal

    @State private var selectedStatus: NurseBedAvailabilityViewModel.BedStatusOption
    @State private var selectedPatientId: UUID?

    init(vm: NurseBedAvailabilityViewModel, bed: NurseBedAvailabilityViewModel.BedRow) {
        self.vm = vm
        self.bed = bed

        let initialStatus = NurseBedAvailabilityViewModel.BedStatusOption(rawValue: bed.status.lowercased()) ??
            (["free", "available"].contains(bed.status.lowercased()) ? .available : .occupied)
        _selectedStatus = State(initialValue: initialStatus)
        _selectedPatientId = State(initialValue: bed.currentPatientId)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 14) {
                        ZStack {
                            Circle()
                                .fill(accentColor.opacity(0.14))
                                .frame(width: 54, height: 54)
                            Image(systemName: "bed.double.fill")
                                .font(.title3)
                                .foregroundStyle(accentColor)
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text(bed.bedNumber)
                                .font(.system(size: 28, weight: .bold, design: .rounded))
                            Text(bed.locationLabel)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()
                    }
                    .padding(18)
                    .glassCard()

                    VStack(alignment: .leading, spacing: 14) {
                        SectionHeader(title: "Bed Status", icon: "square.and.pencil")

                        HStack(spacing: 10) {
                            ForEach(NurseBedAvailabilityViewModel.BedStatusOption.allCases) { option in
                                Button {
                                    selectedStatus = option
                                } label: {
                                    Text(option.title)
                                        .font(.caption.bold())
                                        .foregroundStyle(selectedStatus == option ? Color.white : Color.primary)
                                        .multilineTextAlignment(.center)
                                        .frame(maxWidth: .infinity, minHeight: 56)
                                        .background(
                                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                                .fill(selectedStatus == option ? option.color : Color.white.opacity(0.72))
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                                .stroke(option.color.opacity(selectedStatus == option ? 0 : 0.28), lineWidth: 1)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if selectedStatus == .occupied {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Assign Patient")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)

                                Picker("Assign Patient", selection: $selectedPatientId) {
                                    Text("Select Patient").tag(UUID?.none)
                                    ForEach(vm.patients) { patient in
                                        Text(patient.displayName).tag(UUID?.some(patient.id))
                                    }
                                }
                                .pickerStyle(.menu)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                                .background(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(Color.white.opacity(0.7))
                                )
                            }
                        }

                        if let success = vm.successMessage {
                            Text(success)
                                .font(.footnote)
                                .foregroundStyle(.green)
                        }

                        if let error = vm.errorMessage {
                            Text(error)
                                .font(.footnote)
                                .foregroundStyle(.red)
                        }

                        Button {
                            Task {
                                let saved = await vm.updateBed(
                                    bedId: bed.id,
                                    nurseId: auth.currentUserId,
                                    status: selectedStatus,
                                    patientId: selectedStatus == .occupied ? selectedPatientId : nil,
                                    accessToken: auth.currentAccessToken ?? ""
                                )
                                if saved {
                                    dismiss()
                                }
                            }
                        } label: {
                            HStack {
                                if vm.isUpdating {
                                    ProgressView()
                                        .tint(.white)
                                }
                                Text(vm.isUpdating ? "Saving..." : "Save Bed Status")
                                    .fontWeight(.semibold)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(canSave ? Color.teal : Color.gray.opacity(0.2))
                            .foregroundColor(canSave ? .white : .secondary)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }
                        .disabled(!canSave || vm.isUpdating || auth.currentAccessToken == nil)
                    }
                    .padding(18)
                    .glassCard()
                }
                .padding(20)
            }
            .background {
                RadialGradient(
                    colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                    center: .top,
                    startRadius: 10,
                    endRadius: 900
                )
                .ignoresSafeArea()
            }
            .navigationTitle("Update Bed")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") {
                        dismiss()
                    }
                }
            }
        }
    }

    private var canSave: Bool {
        selectedStatus != .occupied || selectedPatientId != nil
    }
}

#Preview {
    DoctorDashboardView(selectedTab: .constant(.dashboard))
        .environmentObject(AuthService())
        .environmentObject(HMSDataStore())
        .environmentObject(NotificationService())
}
