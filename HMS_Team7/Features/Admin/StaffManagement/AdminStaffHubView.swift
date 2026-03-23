//
//  AdminStaffHubView.swift
//  HMS
//
//  Admin staff hub and analytics powered by live Supabase data.
//

import SwiftUI
import Combine

@MainActor
final class AdminStaffHubViewModel: ObservableObject {
    struct SummarySnapshot {
        var totalStaffCount: Int = 0
        var departmentCount: Int = 0
        var doctorCount: Int = 0
        var assignedAppointmentCount: Int = 0
    }

    struct DoctorWorkloadSummary: Identifiable {
        let id: UUID
        let fullName: String
        let specialization: String
        let departmentName: String
        let assignedCount: Int
        let completedCount: Int
        let upcomingCount: Int
        let cancelledCount: Int

        var completionRate: Double {
            guard assignedCount > 0 else { return 0 }
            return Double(completedCount) / Double(assignedCount)
        }
    }

    @Published var summary = SummarySnapshot()
    @Published var analyticsRows: [DoctorWorkloadSummary] = []
    @Published var isLoading = false
    @Published var errorMessage: String?

    weak var authService: AuthService?
    private var accessToken = ""
    private let iso8601Parser = ISO8601DateFormatter()

    init() {
        iso8601Parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    }

    func updateToken(_ token: String) {
        accessToken = token
    }

    func load(accessToken: String) async {
        self.accessToken = accessToken
        await refresh()
    }

    func refresh() async {
        guard !accessToken.isEmpty else { return }
        isLoading = true
        errorMessage = nil

        await authService?.refreshSession()
        if let fresh = authService?.currentAccessToken, !fresh.isEmpty {
            accessToken = fresh
        }

        do {
            async let departmentsFetch = fetchDepartments()
            async let doctorsFetch = fetchDoctors()
            async let staffFetch = fetchStaffCount()
            async let appointmentsFetch = fetchAppointments()

            let (departments, doctors, totalStaff, appointments) = try await (
                departmentsFetch,
                doctorsFetch,
                staffFetch,
                appointmentsFetch
            )

            let deptMap = Dictionary(uniqueKeysWithValues: departments.map { ($0.id, $0.name) })
            let rows = buildAnalyticsRows(doctors: doctors, appointments: appointments, departments: deptMap)

            summary = SummarySnapshot(
                totalStaffCount: totalStaff,
                departmentCount: departments.count,
                doctorCount: doctors.count,
                assignedAppointmentCount: appointments.count
            )
            analyticsRows = rows
        } catch {
            errorMessage = error.localizedDescription
        }

        isLoading = false
    }

    private func makeRequest(path: String, queryItems: [URLQueryItem]) throws -> URLRequest {
        guard let base = SupabaseConfig.url else {
            throw URLError(.badURL)
        }

        var comps = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        comps.queryItems = queryItems

        var request = URLRequest(url: comps.url!)
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        return request
    }

    private func fetchDepartments() async throws -> [(id: UUID, name: String)] {
        struct DepartmentRow: Decodable {
            let id: UUID
            let name: String
        }

        let request = try makeRequest(
            path: "rest/v1/departments",
            queryItems: [
                URLQueryItem(name: "select", value: "id,name"),
                URLQueryItem(name: "is_active", value: "eq.true"),
                URLQueryItem(name: "order", value: "name.asc"),
            ]
        )

        let (data, _) = try await URLSession.shared.data(for: request)
        let rows = try JSONDecoder().decode([DepartmentRow].self, from: data)
        return rows.map { ($0.id, $0.name) }
    }

    private func fetchDoctors() async throws -> [DoctorDirectoryRow] {
        struct ProfileRow: Decodable {
            let id: UUID
            let full_name: String?
        }

        struct DoctorAccountRow: Decodable {
            let user_id: UUID
            let department_id: UUID?
            let designation: String?
            let specialization: String?
        }

        let profilesRequest = try makeRequest(
            path: "rest/v1/profiles",
            queryItems: [
                URLQueryItem(name: "select", value: "id,full_name"),
                URLQueryItem(name: "role", value: "eq.doctor"),
                URLQueryItem(name: "is_active", value: "eq.true"),
                URLQueryItem(name: "order", value: "full_name.asc"),
            ]
        )

        let accountsRequest = try makeRequest(
            path: "rest/v1/doctor_accounts",
            queryItems: [
                URLQueryItem(name: "select", value: "user_id,department_id,designation,specialization"),
            ]
        )

        async let profilesFetch = URLSession.shared.data(for: profilesRequest)
        async let accountsFetch = URLSession.shared.data(for: accountsRequest)

        let (profilesData, _) = try await profilesFetch
        let (accountsData, _) = try await accountsFetch

        let profiles = try JSONDecoder().decode([ProfileRow].self, from: profilesData)
        let accounts = try JSONDecoder().decode([DoctorAccountRow].self, from: accountsData)
        let accountsByUser = Dictionary(uniqueKeysWithValues: accounts.map { ($0.user_id, $0) })

        return profiles.map { profile in
            let account = accountsByUser[profile.id]
            return DoctorDirectoryRow(
                id: profile.id,
                fullName: profile.full_name ?? "Doctor",
                departmentId: account?.department_id,
                specialization: account?.specialization ?? account?.designation ?? "General"
            )
        }
    }

    private func fetchStaffCount() async throws -> Int {
        struct ProfileRow: Decodable {
            let id: UUID
        }

        let request = try makeRequest(
            path: "rest/v1/profiles",
            queryItems: [
                URLQueryItem(name: "select", value: "id"),
                URLQueryItem(name: "role", value: "in.(doctor,nurse,lab_staff,pharmacy_staff)"),
                URLQueryItem(name: "is_active", value: "eq.true"),
            ]
        )

        let (data, _) = try await URLSession.shared.data(for: request)
        return try JSONDecoder().decode([ProfileRow].self, from: data).count
    }

    private func fetchAppointments() async throws -> [AppointmentRow] {
        struct RawAppointmentRow: Decodable {
            let doctor_id: UUID
            let starts_at: String
            let status: String
        }

        let request = try makeRequest(
            path: "rest/v1/appointments",
            queryItems: [
                URLQueryItem(name: "select", value: "doctor_id,starts_at,status"),
                URLQueryItem(name: "order", value: "starts_at.desc"),
            ]
        )

        let (data, _) = try await URLSession.shared.data(for: request)
        let rows = try JSONDecoder().decode([RawAppointmentRow].self, from: data)

        return rows.compactMap { row in
            guard let startsAt = parseDate(row.starts_at) else { return nil }
            return AppointmentRow(doctorId: row.doctor_id, startsAt: startsAt, status: row.status)
        }
    }

    private func parseDate(_ value: String) -> Date? {
        if let date = iso8601Parser.date(from: value) {
            return date
        }

        let fallback = ISO8601DateFormatter()
        fallback.formatOptions = [.withInternetDateTime]
        return fallback.date(from: value)
    }

    private func buildAnalyticsRows(
        doctors: [DoctorDirectoryRow],
        appointments: [AppointmentRow],
        departments: [UUID: String]
    ) -> [DoctorWorkloadSummary] {
        let upcomingStatuses = ["booked", "pending", "confirmed", "follow_up_pending"]
        let terminalCancelledStatuses = ["cancelled", "declined", "rescheduled"]
        let now = Date()

        return doctors.map { doctor in
            let doctorAppointments = appointments.filter { $0.doctorId == doctor.id }
            let completed = doctorAppointments.filter { $0.status == "completed" }.count
            let upcoming = doctorAppointments.filter { appointment in
                appointment.startsAt >= now &&
                upcomingStatuses.contains(appointment.status)
            }.count
            let cancelled = doctorAppointments.filter { terminalCancelledStatuses.contains($0.status) }.count

            return DoctorWorkloadSummary(
                id: doctor.id,
                fullName: doctor.fullName,
                specialization: doctor.specialization,
                departmentName: doctor.departmentId.flatMap { departments[$0] } ?? "Unassigned",
                assignedCount: doctorAppointments.count,
                completedCount: completed,
                upcomingCount: upcoming,
                cancelledCount: cancelled
            )
        }
        .sorted { lhs, rhs in
            if lhs.assignedCount == rhs.assignedCount {
                return lhs.fullName < rhs.fullName
            }
            return lhs.assignedCount > rhs.assignedCount
        }
    }

    private struct DoctorDirectoryRow {
        let id: UUID
        let fullName: String
        let departmentId: UUID?
        let specialization: String
    }

    private struct AppointmentRow {
        let doctorId: UUID
        let startsAt: Date
        let status: String
    }
}

struct AdminStaffHubView: View {
    @EnvironmentObject var auth: AuthService

    @StateObject private var vm = AdminStaffHubViewModel()
    @State private var refreshTimer = Timer.publish(every: 20, on: .main, in: .common).autoconnect()

    private let accentColor: Color = .teal

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Staff")
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .padding(.horizontal, 20)
                        .padding(.top, 12)

                    SectionHeader(title: "Workspace", icon: "square.grid.2x2.fill")
                        .padding(.horizontal, 20)

                    VStack(spacing: 14) {
                        NavigationLink {
                            AdminStaffManagementView(embedsInNavigationStack: false)
                        } label: {
                            AdminStaffHubCard(
                                title: "Staff Management",
                                subtitle: "Open the existing admin staff management workspace for departments, members, and provisioning.",
                                icon: "person.badge.key.fill",
                                color: .red,
                                metrics: [
                                    ("Staff records", "\(vm.summary.totalStaffCount)"),
                                    ("Departments", "\(vm.summary.departmentCount)")
                                ]
                            )
                        }
                        .buttonStyle(.plain)

                        NavigationLink {
                            AdminStaffAnalyticsView(vm: vm)
                        } label: {
                            AdminStaffHubCard(
                                title: "Analytics",
                                subtitle: "Review doctor assignment, completed appointments, and upcoming workload using live appointment data.",
                                icon: "chart.xyaxis.line",
                                color: .blue,
                                metrics: [
                                    ("Doctors", "\(vm.summary.doctorCount)"),
                                    ("Assigned", "\(vm.summary.assignedAppointmentCount)")
                                ]
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 20)

                    if let errorMessage = vm.errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .padding(.horizontal, 20)
                    }

                    Spacer(minLength: 24)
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
            .navigationTitle("Staff")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable {
                await vm.refresh()
            }
            .task {
                vm.authService = auth
                guard let token = auth.currentAccessToken else { return }
                await vm.load(accessToken: token)
            }
            .onChange(of: auth.currentAccessToken) { _, newToken in
                if let token = newToken {
                    vm.updateToken(token)
                }
            }
            .onReceive(refreshTimer) { _ in
                Task { await vm.refresh() }
            }
        }
    }
}

private struct AdminStaffHubCard: View {
    let title: String
    let subtitle: String
    let icon: String
    let color: Color
    let metrics: [(String, String)]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(color.gradient)
                    .frame(width: 42, height: 42)
                    .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.headline.bold())
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }

                Spacer(minLength: 0)

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 4)
            }

            HStack(spacing: 12) {
                ForEach(metrics, id: \.0) { metric in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(metric.1)
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(.primary)
                        Text(metric.0)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Color.white.opacity(0.55), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
        }
        .padding(18)
        .glassCard()
    }
}

struct AdminStaffAnalyticsView: View {
    @ObservedObject var vm: AdminStaffHubViewModel

    private let accentColor: Color = .teal

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Staff Analytics")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                .padding(.horizontal, 20)
                .padding(.top, 12)

                SectionHeader(title: "Doctor Workload", icon: "stethoscope")
                    .padding(.horizontal, 20)

                if vm.isLoading && vm.analyticsRows.isEmpty {
                    ProgressView("Loading analytics...")
                        .padding(.horizontal, 20)
                } else if vm.analyticsRows.isEmpty {
                    EmptyStateView(
                        icon: "stethoscope",
                        title: "No Doctor Analytics Yet",
                        message: "Doctor assignment and appointment workload will appear here once records are available."
                    )
                    .padding(.top, 20)
                } else {
                    VStack(spacing: 12) {
                        ForEach(vm.analyticsRows) { summary in
                            DoctorWorkloadCard(summary: summary)
                        }
                    }
                    .padding(.horizontal, 20)
                }

                if let errorMessage = vm.errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding(.horizontal, 20)
                }

                Spacer(minLength: 32)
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
        .navigationTitle("Analytics")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await vm.refresh()
        }
    }
}

private struct DoctorWorkloadCard: View {
    let summary: AdminStaffHubViewModel.DoctorWorkloadSummary

    private var rateText: String {
        "\(Int((summary.completionRate * 100).rounded()))%"
    }

    private var initials: String {
        let parts = summary.fullName.split(separator: " ")
        let first = parts.first?.prefix(1) ?? ""
        let last = parts.count > 1 ? parts.last?.prefix(1) ?? "" : ""
        return "\(first)\(last)".uppercased()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Circle()
                    .fill(Color.blue.gradient)
                    .frame(width: 44, height: 44)
                    .overlay {
                        Text(initials)
                            .font(.subheadline.bold())
                            .foregroundStyle(.white)
                    }

                VStack(alignment: .leading, spacing: 4) {
                    Text(summary.fullName)
                        .font(.headline.bold())
                    Text("\(summary.specialization) • \(summary.departmentName)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 4) {
                    Text(rateText)
                        .font(.title3.bold().monospacedDigit())
                    Text("Completion")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 12) {
                workloadMetric(label: "Assigned", value: summary.assignedCount, color: .orange)
                workloadMetric(label: "Completed", value: summary.completedCount, color: .green)
                workloadMetric(label: "Upcoming", value: summary.upcomingCount, color: .blue)
                workloadMetric(label: "Cancelled", value: summary.cancelledCount, color: .red)
            }

        }
        .padding(18)
        .glassCard()
    }

    @ViewBuilder
    private func workloadMetric(label: String, value: Int, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(value)")
                .font(.headline.monospacedDigit())
                .foregroundStyle(color)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview {
    AdminStaffHubView()
        .environmentObject(AuthService())
}
