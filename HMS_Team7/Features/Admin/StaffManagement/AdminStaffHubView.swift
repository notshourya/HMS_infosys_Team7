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
        var completedAppointmentCount: Int = 0
        var upcomingAppointmentCount: Int = 0
        var averageCompletionRate: Double = 0
        var averageCancellationRate: Double = 0
    }

    struct DoctorWorkloadSummary: Identifiable {
        let id: UUID
        let fullName: String
        let specialization: String
        let departmentName: String
        let weeklyMinHours: Int
        let assignedCount: Int
        let completedCount: Int
        let upcomingCount: Int
        let cancelledCount: Int
        let recent30DayCount: Int
        let next7DayCount: Int

        var completionRate: Double {
            guard assignedCount > 0 else { return 0 }
            return Double(completedCount) / Double(assignedCount)
        }

        var cancellationRate: Double {
            guard assignedCount > 0 else { return 0 }
            return Double(cancelledCount) / Double(assignedCount)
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
                assignedAppointmentCount: appointments.count,
                completedAppointmentCount: rows.reduce(0) { $0 + $1.completedCount },
                upcomingAppointmentCount: rows.reduce(0) { $0 + $1.upcomingCount },
                averageCompletionRate: rows.isEmpty ? 0 : rows.reduce(0) { $0 + $1.completionRate } / Double(rows.count),
                averageCancellationRate: rows.isEmpty ? 0 : rows.reduce(0) { $0 + $1.cancellationRate } / Double(rows.count)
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
            let weekly_min_hours: Int?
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
                URLQueryItem(name: "select", value: "user_id,department_id,designation,specialization,weekly_min_hours"),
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
                specialization: account?.specialization ?? account?.designation ?? "General",
                weeklyMinHours: account?.weekly_min_hours ?? 40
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
        let thirtyDaysAgo = Calendar.current.date(byAdding: .day, value: -30, to: now) ?? now
        let sevenDaysAhead = Calendar.current.date(byAdding: .day, value: 7, to: now) ?? now

        return doctors.map { doctor in
            let doctorAppointments = appointments.filter { $0.doctorId == doctor.id }
            let completed = doctorAppointments.filter { $0.status == "completed" }.count
            let upcoming = doctorAppointments.filter { appointment in
                appointment.startsAt >= now &&
                upcomingStatuses.contains(appointment.status)
            }.count
            let next7Days = doctorAppointments.filter { appointment in
                appointment.startsAt >= now &&
                appointment.startsAt <= sevenDaysAhead &&
                upcomingStatuses.contains(appointment.status)
            }.count
            let cancelled = doctorAppointments.filter { terminalCancelledStatuses.contains($0.status) }.count
            let recent30Days = doctorAppointments.filter { $0.startsAt >= thirtyDaysAgo }.count

            return DoctorWorkloadSummary(
                id: doctor.id,
                fullName: doctor.fullName,
                specialization: doctor.specialization,
                departmentName: doctor.departmentId.flatMap { departments[$0] } ?? "Unassigned",
                weeklyMinHours: doctor.weeklyMinHours,
                assignedCount: doctorAppointments.count,
                completedCount: completed,
                upcomingCount: upcoming,
                cancelledCount: cancelled,
                recent30DayCount: recent30Days,
                next7DayCount: next7Days
            )
        }
        .sorted { lhs, rhs in
            if lhs.recent30DayCount == rhs.recent30DayCount {
                return lhs.fullName < rhs.fullName
            }
            return lhs.recent30DayCount > rhs.recent30DayCount
        }
    }

    private struct DoctorDirectoryRow {
        let id: UUID
        let fullName: String
        let departmentId: UUID?
        let specialization: String
        let weeklyMinHours: Int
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
//                    SectionHeader(title: "Workspace", icon: "square.grid.2x2.fill")
//                        .padding(.horizontal, 20)

                    VStack(spacing: 14) {
                        NavigationLink {
                            AdminStaffManagementView(embedsInNavigationStack: false)
                        } label: {
                            AdminStaffHubCard(
                                title: "Staff Management",
                                subtitle: "Manage departments, staff roles, and access.",
                                icon: "person.badge.key.fill",
                                color: .red,
                                metrics: [
                                    ("Staff records", "\(vm.summary.totalStaffCount)"),
                                    ("Departments", "\(vm.summary.departmentCount)")
                                ]
                            )
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 8)

                        NavigationLink {
                            AdminStaffAnalyticsView(vm: vm)
                        } label: {
                            AdminStaffHubCard(
                                title: "Analytics",
                                subtitle: "Track doctor performance, pipeline, and capacity.",
                                icon: "chart.xyaxis.line",
                                color: .blue,
                                metrics: [
                                    ("Doctors", "\(vm.summary.doctorCount)"),
                                    ("Completed", "\(vm.summary.completedAppointmentCount)")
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
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(color.gradient)
                    .frame(width: 56, height: 56)
                    .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.title3.bold())
                        .foregroundStyle(.primary)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }

                Spacer(minLength: 0)

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }

            HStack(spacing: 4) {
                ForEach(metrics, id: \.0) { metric in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(metric.1)
                            .font(.title.bold().monospacedDigit())
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(metric.0)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .allowsTightening(true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(6)
                    .glassCard()
                }
            }
        }
        .padding(16)
        .glassCard()
    }
}

struct AdminStaffAnalyticsView: View {
    @ObservedObject var vm: AdminStaffHubViewModel

    private let accentColor: Color = .teal
    private let heroMetricColumns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    private var topDoctor: AdminStaffHubViewModel.DoctorWorkloadSummary? {
        vm.analyticsRows.max {
            if $0.recent30DayCount == $1.recent30DayCount {
                return $0.completionRate < $1.completionRate
            }
            return $0.recent30DayCount < $1.recent30DayCount
        }
    }

    private var highestCancellationDoctor: AdminStaffHubViewModel.DoctorWorkloadSummary? {
        vm.analyticsRows
            .filter { $0.assignedCount > 0 }
            .max { $0.cancellationRate < $1.cancellationRate }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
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
                    analyticsHero
                    insightsCard
                    doctorListSection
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
        .navigationTitle("Staff Analytics")
        .navigationBarTitleDisplayMode(.large)
        .refreshable {
            await vm.refresh()
        }
    }

    private var analyticsHero: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Doctor Analytics")
                        .font(.title3.bold())
                    Text("Simple live performance and workload snapshot.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 4) {
                    Text(rateText(vm.summary.averageCompletionRate))
                        .font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(accentColor)
                    Text("Avg Completion")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }

            LazyVGrid(columns: heroMetricColumns, spacing: 10) {
                analyticsMetric(label: "Doctors", value: "\(vm.summary.doctorCount)", color: accentColor)
                analyticsMetric(label: "Completed", value: "\(vm.summary.completedAppointmentCount)", color: .mint)
                analyticsMetric(label: "Upcoming", value: "\(vm.summary.upcomingAppointmentCount)", color: .indigo)
                analyticsMetric(label: "Cancel Rate", value: rateText(vm.summary.averageCancellationRate), color: .orange)
            }
        }
        .padding(18)
        .glassCard()
        .padding(.horizontal, 20)
    }

    @ViewBuilder
    private var insightsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Quick Insights")
                .font(.headline.bold())

            if let topDoctor {
                insightRow(
                    title: "Most Active Doctor",
                    detail: "\(topDoctor.fullName) handled \(topDoctor.recent30DayCount) visits in the last 30 days.",
                    color: accentColor
                )
            }

            if let highestCancellationDoctor, highestCancellationDoctor.cancellationRate > 0 {
                insightRow(
                    title: "Needs Attention",
                    detail: "\(highestCancellationDoctor.fullName) has the highest cancellation rate at \(rateText(highestCancellationDoctor.cancellationRate)).",
                    color: .orange
                )
            } else {
                insightRow(
                    title: "Scheduling Health",
                    detail: "Cancellation rates are currently low across doctors.",
                    color: .mint
                )
            }
        }
        .padding(18)
        .glassCard()
        .padding(.horizontal, 20)
    }

    @ViewBuilder
    private var doctorListSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Doctor Performance")
                .font(.headline.bold())
                .padding(.horizontal, 20)

            VStack(spacing: 12) {
                ForEach(Array(vm.analyticsRows.prefix(8).enumerated()), id: \.element.id) { index, summary in
                    DoctorAnalyticsCard(summary: summary, rank: index + 1, accentColor: accentColor)
                }
            }
            .padding(.horizontal, 20)
        }
    }

    @ViewBuilder
    private func analyticsMetric(label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(value)
                .font(.title3.bold().monospacedDigit())
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(minHeight: 68, alignment: .topLeading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.white.opacity(0.56), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    @ViewBuilder
    private func insightRow(title: String, detail: String, color: Color) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "sparkles")
                .font(.caption.bold())
                .foregroundStyle(color)
                .frame(width: 28, height: 28)
                .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.bold())
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private func rateText(_ value: Double) -> String {
        value.formatted(.percent.precision(.fractionLength(0)))
    }
}

private struct DoctorAnalyticsCard: View {
    let summary: AdminStaffHubViewModel.DoctorWorkloadSummary
    let rank: Int
    let accentColor: Color

    private var rateText: String {
        "\(Int((summary.completionRate * 100).rounded()))%"
    }

    private var cancellationText: String {
        "\(Int((summary.cancellationRate * 100).rounded()))%"
    }

    private var initials: String {
        let parts = summary.fullName.split(separator: " ")
        let first = parts.first?.prefix(1) ?? ""
        let last = parts.count > 1 ? parts.last?.prefix(1) ?? "" : ""
        return "\(first)\(last)".uppercased()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Circle()
                    .fill(accentColor.gradient)
                    .frame(width: 40, height: 40)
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
                    Text("#\(rank)")
                        .font(.caption.bold().monospacedDigit())
                        .foregroundStyle(accentColor)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(accentColor.opacity(0.12), in: Capsule())
                    Text(rateText)
                        .font(.title3.bold().monospacedDigit())
                    Text("Completion Rate")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 12) {
                workloadMetric(label: "30D Visits", value: "\(summary.recent30DayCount)", color: accentColor)
                workloadMetric(label: "Next 7D", value: "\(summary.next7DayCount)", color: .indigo)
                workloadMetric(label: "Completed", value: "\(summary.completedCount)", color: .mint)
                workloadMetric(label: "Cancelled", value: cancellationText, color: .orange)
            }

            Text("\(summary.assignedCount) assigned • \(summary.upcomingCount) upcoming • \(summary.weeklyMinHours)h weekly target")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .glassCard()
    }

    @ViewBuilder
    private func workloadMetric(label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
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
