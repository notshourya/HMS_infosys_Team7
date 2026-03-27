//
//  AdminUserManagementView.swift
//  HMS
//
//  Hospital Management System — Admin Patient Management & Statistics
//

import SwiftUI
import Combine
import Charts

@MainActor
final class AdminPatientStatisticsViewModel: ObservableObject {
    enum Period: String, CaseIterable, Identifiable {
        case last7Days
        case last30Days
        case last90Days
        case lastYear

        var id: String { rawValue }

        var title: String {
            switch self {
            case .last7Days: "7D"
            case .last30Days: "30D"
            case .last90Days: "90D"
            case .lastYear: "1Y"
            }
        }

        var days: Int {
            switch self {
            case .last7Days: 7
            case .last30Days: 30
            case .last90Days: 90
            case .lastYear: 365
            }
        }

        var subtitle: String {
            switch self {
            case .last7Days: "Last 7 days"
            case .last30Days: "Last 30 days"
            case .last90Days: "Last 90 days"
            case .lastYear: "Last 12 months"
            }
        }
    }

    struct PatientRow: Identifiable {
        let id: UUID
        let name: String
        let email: String
        let bloodType: String?
        let gender: String?
        let age: Int?
        let totalVisits: Int
        let visitsInPeriod: Int
        let latestVisit: Date?
    }

    struct SummaryReport {
        let totalRegisteredPatients: Int
        let totalVisitsInPeriod: Int
        let activePatientsInPeriod: Int
        let newRegistrationsInPeriod: Int
        let periodLabel: String
    }

    struct VisitTrendPoint: Identifiable {
        let id = UUID()
        let label: String
        let visits: Int
    }

    struct RegistrationTrendPoint: Identifiable {
        let id = UUID()
        let label: String
        let registrations: Int
    }

    @Published var selectedPeriod: Period = .last30Days
    @Published var patients: [PatientRow] = []
    @Published var visitTrend: [VisitTrendPoint] = []
    @Published var registrationTrend: [RegistrationTrendPoint] = []
    @Published var summary: SummaryReport = .init(
        totalRegisteredPatients: 0,
        totalVisitsInPeriod: 0,
        activePatientsInPeriod: 0,
        newRegistrationsInPeriod: 0,
        periodLabel: Period.last30Days.subtitle
    )
    @Published var isLoading = false
    @Published var errorMessage: String?

    weak var authService: AuthService?
    private var accessToken = ""
    private let countedVisitStatuses: Set<String> = [
        "booked",
        "pending",
        "confirmed",
        "in_progress",
        "completed",
        "follow_up_pending"
    ]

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
            async let profilesFetch = fetchPatientProfiles()
            async let patientAccountsFetch = fetchPatientAccounts()
            async let visitsFetch = fetchAppointments()

            let (profiles, accounts, appointments) = try await (profilesFetch, patientAccountsFetch, visitsFetch)
            let accountMap = Dictionary(uniqueKeysWithValues: accounts.map { ($0.userId, $0) })
            let cutoff = Calendar.current.date(byAdding: .day, value: -selectedPeriod.days, to: Date()) ?? .distantPast
            let countedAppointments = appointments.filter { countedVisitStatuses.contains($0.status) }

            let rows = profiles.map { profile -> PatientRow in
                let account = accountMap[profile.id]
                let patientAppointments = countedAppointments
                    .filter { $0.patientId == profile.id }
                    .sorted { $0.startsAt > $1.startsAt }

                let visitsInPeriod = patientAppointments.filter { $0.startsAt >= cutoff }.count
                let age = account?.dob.flatMap { dob in
                    Calendar.current.dateComponents([.year], from: dob, to: Date()).year
                }

                return PatientRow(
                    id: profile.id,
                    name: profile.fullName ?? profile.email,
                    email: profile.email,
                    bloodType: account?.bloodType,
                    gender: account?.gender,
                    age: age,
                    totalVisits: patientAppointments.count,
                    visitsInPeriod: visitsInPeriod,
                    latestVisit: patientAppointments.first?.startsAt
                )
            }
            .sorted { lhs, rhs in
                if lhs.visitsInPeriod == rhs.visitsInPeriod {
                    return lhs.name < rhs.name
                }
                return lhs.visitsInPeriod > rhs.visitsInPeriod
            }

            let totalVisitsInPeriod = countedAppointments.filter { $0.startsAt >= cutoff }.count
            let visitsInPeriod = countedAppointments.filter { $0.startsAt >= cutoff }
            let activePatientsInPeriod = Set(visitsInPeriod.map(\.patientId)).count
            let newRegistrationsInPeriod = profiles.filter { profile in
                guard let createdAt = profile.createdAt else { return false }
                return createdAt >= cutoff
            }.count

            patients = rows
            visitTrend = makeVisitTrend(from: visitsInPeriod)
            registrationTrend = makeRegistrationTrend(from: profiles, cutoff: cutoff)
            summary = SummaryReport(
                totalRegisteredPatients: profiles.count,
                totalVisitsInPeriod: totalVisitsInPeriod,
                activePatientsInPeriod: activePatientsInPeriod,
                newRegistrationsInPeriod: newRegistrationsInPeriod,
                periodLabel: selectedPeriod.subtitle
            )
        } catch {
            errorMessage = error.localizedDescription
        }

        isLoading = false
    }

    private func makeVisitTrend(from visits: [PatientVisit]) -> [VisitTrendPoint] {
        let formatter = DateFormatter()
        formatter.dateFormat = selectedPeriod.days <= 30 ? "dd MMM" : "MMM"

        let grouped = Dictionary(grouping: visits) { visit in
            if selectedPeriod.days <= 30 {
                return Calendar.current.startOfDay(for: visit.startsAt)
            } else {
                let comps = Calendar.current.dateComponents([.year, .month], from: visit.startsAt)
                return Calendar.current.date(from: comps) ?? Calendar.current.startOfDay(for: visit.startsAt)
            }
        }

        return grouped.keys
            .sorted()
            .map { date in
                VisitTrendPoint(label: formatter.string(from: date), visits: grouped[date]?.count ?? 0)
            }
    }

    private func makeRegistrationTrend(from profiles: [PatientProfile], cutoff: Date) -> [RegistrationTrendPoint] {
        let formatter = DateFormatter()
        formatter.dateFormat = selectedPeriod.days <= 30 ? "dd MMM" : "MMM"

        let grouped = Dictionary(grouping: profiles.compactMap { profile -> Date? in
            guard let createdAt = profile.createdAt, createdAt >= cutoff else { return nil }
            if selectedPeriod.days <= 30 {
                return Calendar.current.startOfDay(for: createdAt)
            } else {
                let comps = Calendar.current.dateComponents([.year, .month], from: createdAt)
                return Calendar.current.date(from: comps)
            }
        }) { $0 }

        return grouped.keys
            .sorted()
            .map { date in
                RegistrationTrendPoint(label: formatter.string(from: date), registrations: grouped[date]?.count ?? 0)
            }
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

    private func fetchPatientProfiles() async throws -> [PatientProfile] {
        let request = try makeRequest(
            path: "rest/v1/profiles",
            queryItems: [
                URLQueryItem(name: "select", value: "id,email,full_name,created_at"),
                URLQueryItem(name: "role", value: "eq.patient"),
                URLQueryItem(name: "is_active", value: "eq.true"),
                URLQueryItem(name: "order", value: "created_at.desc"),
            ]
        )

        let (data, _) = try await URLSession.shared.data(for: request)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let value = try container.decode(String.self)
            if let date = Self.timestampFormatter.date(from: value) ?? Self.fallbackTimestampFormatter.date(from: value) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid profiles.created_at: \(value)")
        }
        return try decoder.decode([PatientProfile].self, from: data)
    }

    private func fetchPatientAccounts() async throws -> [PatientAccount] {
        let request = try makeRequest(
            path: "rest/v1/patient_accounts",
            queryItems: [
                URLQueryItem(name: "select", value: "user_id,dob,gender,blood_type"),
            ]
        )

        let (data, _) = try await URLSession.shared.data(for: request)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let value = try container.decode(String.self)
            guard let date = Self.dateFormatter.date(from: value) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid patient_accounts.dob: \(value)")
            }
            return date
        }
        return try decoder.decode([PatientAccount].self, from: data)
    }

    private func fetchAppointments() async throws -> [PatientVisit] {
        let request = try makeRequest(
            path: "rest/v1/appointments",
            queryItems: [
                URLQueryItem(name: "select", value: "patient_id,starts_at,status"),
                URLQueryItem(name: "order", value: "starts_at.desc"),
            ]
        )

        let (data, _) = try await URLSession.shared.data(for: request)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let value = try container.decode(String.self)
            if let date = Self.timestampFormatter.date(from: value) ?? Self.fallbackTimestampFormatter.date(from: value) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid appointments.starts_at: \(value)")
        }
        return try decoder.decode([PatientVisit].self, from: data)
    }

    nonisolated private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter
    }()

    nonisolated(unsafe) private static let timestampFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    nonisolated(unsafe) private static let fallbackTimestampFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private struct PatientProfile: Decodable {
        let id: UUID
        let email: String
        let fullName: String?
        let createdAt: Date?

        enum CodingKeys: String, CodingKey {
            case id
            case email
            case fullName = "full_name"
            case createdAt = "created_at"
        }
    }

    private struct PatientAccount: Decodable {
        let userId: UUID
        let dob: Date?
        let gender: String?
        let bloodType: String?

        enum CodingKeys: String, CodingKey {
            case userId = "user_id"
            case dob
            case gender
            case bloodType = "blood_type"
        }
    }

    private struct PatientVisit: Decodable {
        let patientId: UUID
        let startsAt: Date
        let status: String

        enum CodingKeys: String, CodingKey {
            case patientId = "patient_id"
            case startsAt = "starts_at"
            case status
        }
    }
}

struct AdminUserManagementView: View {
    @EnvironmentObject var auth: AuthService

    @StateObject private var vm = AdminPatientStatisticsViewModel()
    @State private var refreshTimer = Timer.publish(every: 20, on: .main, in: .common).autoconnect()
    @State private var searchText = ""

    private let accentColor: Color = .teal

    private var filteredPatients: [AdminPatientStatisticsViewModel.PatientRow] {
        guard !searchText.isEmpty else { return vm.patients }
        return vm.patients.filter { patient in
            patient.name.localizedCaseInsensitiveContains(searchText) ||
            patient.email.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {

                            HStack(spacing: 4) {
                                Image(systemName: "person.2.fill")
                                    .font(.caption2.bold())
                                Text("\(vm.summary.totalRegisteredPatients)")
                                    .font(.caption2.bold().monospacedDigit())
                                Text("Registered")
                                    .font(.caption2)
                                    .opacity(0.8)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .foregroundStyle(Color.blue)
                            .glassCard()
                            .clipShape(Capsule())

                            HStack(spacing: 4) {
                                Image(systemName: "calendar.badge.clock")
                                    .font(.caption2.bold())
                                Text("\(vm.summary.totalVisitsInPeriod)")
                                    .font(.caption2.bold().monospacedDigit())
                                Text("Visits")
                                    .font(.caption2)
                                    .opacity(0.8)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .foregroundStyle(Color.orange)
                            .glassCard()
                            .clipShape(Capsule())

                            HStack(spacing: 4) {
                                Image(systemName: "waveform.path.ecg")
                                    .font(.caption2.bold())
                                Text("\(vm.summary.activePatientsInPeriod)")
                                    .font(.caption2.bold().monospacedDigit())
                                Text("Active")
                                    .font(.caption2)
                                    .opacity(0.8)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .foregroundStyle(Color.teal)
                            .glassCard()
                            .clipShape(Capsule())

                        }
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0)

                    patientActivitySummary
                        .padding(.horizontal, 20)
                        .animateOnAppear(delay: 0.05)

                    if vm.isLoading && filteredPatients.isEmpty {
                        ProgressView("Loading patient statistics...")
                            .padding(.top, 60)
                    } else {
                        LazyVStack(spacing: 12) {
                            ForEach(Array(filteredPatients.enumerated()), id: \.element.id) { index, patient in
                                NavigationLink {
                                    AdminPatientDetailView(patient: patient, periodLabel: vm.summary.periodLabel)
                                } label: {
                                    patientCard(patient)
                                }
                                .buttonStyle(.plain)
                                    .animateOnAppear(delay: 0.1 + Double(index) * 0.03)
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

                    if !vm.isLoading && filteredPatients.isEmpty {
                        EmptyStateView(
                            icon: "person.2",
                            title: "No Patient Activity",
                            message: searchText.isEmpty
                                ? "No registered patients or visits match the selected period."
                                : "No patients match your search query."
                        )
                    }

                    Spacer(minLength: 40)
                }
                .padding(.top, 2)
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
            .navigationTitle("Patient Statistics")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ForEach(AdminPatientStatisticsViewModel.Period.allCases) { period in
                            Button {
                                vm.selectedPeriod = period
                            } label: {
                                HStack {
                                    Text(period.subtitle)
                                    if vm.selectedPeriod == period {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text(vm.selectedPeriod.title)
                                .font(.caption.bold())
                            Image(systemName: "chevron.down")
                                .font(.caption2)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                    }
                }
            }
            .searchable(text: $searchText, prompt: "Search patients")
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
            .onChange(of: vm.selectedPeriod) { _, _ in
                Task { await vm.refresh() }
            }
            .onReceive(refreshTimer) { _ in
                Task { await vm.refresh() }
            }
            .refreshable {
                await vm.refresh()
            }
        }
    }

    private var patientActivitySummary: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                HStack(alignment: .center, spacing: 9) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 30, height: 30)
                        .background(Color.white.opacity(0.72), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Patient Activity")
                            .font(.headline.weight(.bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        Text(vm.summary.periodLabel)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 4)

                NavigationLink {
                    AdminPatientGraphsView(vm: vm)
                } label: {
                    HStack(spacing: 6) {
                        Text("View")
                        Image(systemName: "arrow.right")
                            .font(.caption2.weight(.bold))
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.red)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color.red.opacity(0.12), in: Capsule())
                }
                .fixedSize()
            }

            HStack(spacing: 8) {
                summaryMetric(
                    title: "New Registrations",
                    value: "\(vm.summary.newRegistrationsInPeriod)",
                    color: .purple
                )
                summaryMetric(
                    title: "Patients Seen",
                    value: "\(vm.summary.activePatientsInPeriod)",
                    color: .teal
                )
            }
        }
        .padding(14)
        .glassCard()
    }

    @ViewBuilder
    private func summaryMetric(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
                .font(.system(size: 25, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(color.gradient)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(minHeight: 72, alignment: .topLeading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white.opacity(0.56))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.45), lineWidth: 1)
        )
    }

    @ViewBuilder
    private func patientCard(_ patient: AdminPatientStatisticsViewModel.PatientRow) -> some View {
        HStack(spacing: 14) {
            ProfileAvatarView(
                initials: String(patient.name.prefix(2)).uppercased(),
                size: 50,
                color: .blue
            )

            VStack(alignment: .leading, spacing: 4) {
                Text(patient.name)
                    .font(.headline)
                Text(patient.email)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: 10) {
                    if let age = patient.age {
                        Label("\(age)y", systemImage: "person.fill")
                    }
                    if let bloodType = patient.bloodType, !bloodType.isEmpty {
                        Label(bloodType, systemImage: "drop.fill")
                    }
                    if let gender = patient.gender, !gender.isEmpty {
                        Label(gender, systemImage: "figure.stand")
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 6) {
                Text("\(patient.visitsInPeriod)")
                    .font(.headline.bold().monospacedDigit())
                    .foregroundStyle(.orange)
                Text("Visits in Period")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text("Total \(patient.totalVisits)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(14)
        .glassCard()
    }
}

private struct AdminPatientGraphsView: View {
    @ObservedObject var vm: AdminPatientStatisticsViewModel
    private let accentColor: Color = .teal

    private var topPatient: AdminPatientStatisticsViewModel.PatientRow? {
        vm.patients.max { $0.visitsInPeriod < $1.visitsInPeriod }
    }

    private var busiestBucket: AdminPatientStatisticsViewModel.VisitTrendPoint? {
        vm.visitTrend.max { $0.visits < $1.visits }
    }

    private var inactivePatients: Int {
        max(vm.summary.totalRegisteredPatients - vm.summary.activePatientsInPeriod, 0)
    }

    private var peakVisits: Int {
        busiestBucket?.visits ?? 0
    }

    private var registrationTotal: Int {
        vm.registrationTrend.reduce(0) { $0 + $1.registrations }
    }

    private var activeRateText: String {
        guard vm.summary.totalRegisteredPatients > 0 else { return "0%" }
        let rate = Double(vm.summary.activePatientsInPeriod) / Double(vm.summary.totalRegisteredPatients)
        return rate.formatted(.percent.precision(.fractionLength(0)))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                overviewHero

                graphCard(title: "Key Insights", subtitle: vm.summary.periodLabel) {
                    HStack(spacing: 12) {
                        insightMetric(
                            title: "Busiest Window",
                            value: busiestBucket?.label ?? "N/A",
                            detail: busiestBucket.map { "\($0.visits) visits" } ?? "No visits",
                            color: .teal
                        )
                        insightMetric(
                            title: "Inactive Patients",
                            value: "\(inactivePatients)",
                            detail: "No visits in period",
                            color: .indigo
                        )
                        insightMetric(
                            title: "Active Rate",
                            value: activeRateText,
                            detail: "\(vm.summary.activePatientsInPeriod) active patients",
                            color: .mint
                        )
                    }
                }

                graphCard(title: "Visits Trend", subtitle: vm.summary.periodLabel) {
                    Chart(vm.visitTrend) { item in
                        LineMark(
                            x: .value("Period", item.label),
                            y: .value("Visits", item.visits)
                        )
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(accentColor.gradient)
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))

                        AreaMark(
                            x: .value("Period", item.label),
                            y: .value("Visits", item.visits)
                        )
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(accentColor.opacity(0.16))

                        PointMark(
                            x: .value("Period", item.label),
                            y: .value("Visits", item.visits)
                        )
                        .foregroundStyle(accentColor)
                    }
                    .chartXAxis {
                        AxisMarks(values: .automatic(desiredCount: 5))
                    }
                    .chartYAxis {
                        AxisMarks(position: .trailing)
                    }
                    .frame(height: 220)
                }

                graphCard(title: "New Registrations Trend", subtitle: vm.summary.periodLabel) {
                    Chart(vm.registrationTrend) { item in
                        LineMark(
                            x: .value("Period", item.label),
                            y: .value("Registrations", item.registrations)
                        )
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(Color.indigo.gradient)
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))

                        AreaMark(
                            x: .value("Period", item.label),
                            y: .value("Registrations", item.registrations)
                        )
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(Color.indigo.opacity(0.14))

                        PointMark(
                            x: .value("Period", item.label),
                            y: .value("Registrations", item.registrations)
                        )
                        .foregroundStyle(Color.indigo)
                    }
                    .chartXAxis {
                        AxisMarks(values: .automatic(desiredCount: 5))
                    }
                    .chartYAxis {
                        AxisMarks(position: .trailing)
                    }
                    .frame(height: 220)
                }

                graphCard(title: "Most Active Patients", subtitle: "Live visit counts") {
                    VStack(spacing: 10) {
                        ForEach(Array(vm.patients.prefix(5).enumerated()), id: \.element.id) { index, patient in
                            HStack(spacing: 12) {
                                Text("\(index + 1)")
                                    .font(.caption.bold().monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 18)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(patient.name)
                                        .font(.subheadline.bold())
                                    Text(patient.email)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("\(patient.visitsInPeriod)")
                                        .font(.headline.bold().monospacedDigit())
                                        .foregroundStyle(accentColor)
                                    Text("Visits")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(12)
                            .background(Color.white.opacity(0.55), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }
                }

            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 32)
        }
        .background {
            RadialGradient(
                colors: [accentColor.opacity(0.14), Color(.systemGroupedBackground)],
                center: .top,
                startRadius: 10,
                endRadius: 1000
            )
            .ignoresSafeArea()
        }
        .navigationTitle("Patient Graphs")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var overviewHero: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Patient Activity Overview")
                        .font(.title3.bold())
                    Text(vm.summary.periodLabel)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 4) {
                    Text("\(vm.summary.totalVisitsInPeriod)")
                        .font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(accentColor)
                    Text("Visits Logged")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 10) {
                heroMetric(label: "Registered", value: "\(vm.summary.totalRegisteredPatients)", color: accentColor)
                heroMetric(label: "Active", value: "\(vm.summary.activePatientsInPeriod)", color: .mint)
                heroMetric(label: "New", value: "\(registrationTotal)", color: .indigo)
            }

            if let topPatient {
                HStack(spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.caption.bold())
                        .foregroundStyle(accentColor)
                        .frame(width: 28, height: 28)
                        .background(accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    Text("\(topPatient.name) leads this period with \(topPatient.visitsInPeriod) visits.")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            } else if peakVisits > 0 {
                HStack(spacing: 10) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.caption.bold())
                        .foregroundStyle(accentColor)
                        .frame(width: 28, height: 28)
                        .background(accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    Text("Peak activity reached \(peakVisits) visits in the busiest window.")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }
        }
        .padding(18)
        .glassCard()
    }

    @ViewBuilder
    private func graphCard(title: String, subtitle: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.headline.bold())
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            content()
        }
        .padding(18)
        .glassCard()
    }

    @ViewBuilder
    private func heroMetric(label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(value)
                .font(.headline.bold().monospacedDigit())
                .foregroundStyle(color)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.white.opacity(0.56), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    @ViewBuilder
    private func insightMetric(title: String, value: String, detail: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(value)
                .font(.title3.bold())
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(detail)
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.white.opacity(0.55), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

@MainActor
private final class AdminPatientDetailViewModel: ObservableObject {
    enum Filter: String, CaseIterable, Identifiable {
        case overview
        case appointments
        case medicationOrders
        case bills

        var id: String { rawValue }

        var title: String {
            switch self {
            case .overview: "Overview"
            case .appointments: "Appointments"
            case .medicationOrders: "Medication Orders"
            case .bills: "Bills"
            }
        }

        var icon: String {
            switch self {
            case .overview: "square.grid.2x2.fill"
            case .appointments: "calendar.badge.clock"
            case .medicationOrders: "pills.fill"
            case .bills: "creditcard.fill"
            }
        }
    }

    @Published var appointments: [SupabaseAppointmentRecord] = []
    @Published var medicationOrders: [MedicationOrder] = []
    @Published var bills: [ConsultationBill] = []
    @Published var doctorNames: [UUID: String] = [:]
    @Published var billTotals: [UUID: Decimal] = [:]
    @Published var isLoading = false
    @Published var errorMessage: String?

    func load(patientId: UUID, accessToken: String?) async {
        guard !isLoading else { return }
        guard let accessToken, !accessToken.isEmpty else {
            appointments = []
            medicationOrders = []
            bills = []
            doctorNames = [:]
            billTotals = [:]
            errorMessage = "Sign in again to view patient records."
            return
        }

        isLoading = true
        defer { isLoading = false }

        do {
            async let appointmentRows = SupabaseAppointmentService.shared.fetchPatientAppointments(
                accessToken: accessToken,
                patientId: patientId
            )
            async let doctors = SupabaseAppointmentService.shared.fetchDoctors(accessToken: accessToken)
            async let billingSnapshot = fetchBillingSnapshot(patientId: patientId, accessToken: accessToken)

            let (fetchedAppointments, fetchedDoctors, fetchedBilling) = try await (
                appointmentRows,
                doctors,
                billingSnapshot
            )
            let fetchedMedicationOrders = (try? await fetchMedicationOrders(patientId: patientId, accessToken: accessToken)) ?? []

            appointments = fetchedAppointments.sorted { $0.startsAt > $1.startsAt }
            medicationOrders = fetchedMedicationOrders.sorted { $0.createdAt > $1.createdAt }
            bills = fetchedBilling.bills.sorted { $0.createdAt > $1.createdAt }
            billTotals = fetchedBilling.totals
            doctorNames = Dictionary(uniqueKeysWithValues: fetchedDoctors.map { ($0.id, $0.name) })
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func fetchMedicationOrders(patientId: UUID, accessToken: String) async throws -> [MedicationOrder] {
        guard let base = SupabaseConfig.url else {
            throw URLError(.badURL)
        }

        var comps = URLComponents(url: base.appendingPathComponent("rest/v1/medication_orders"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [
            URLQueryItem(name: "select", value: "id,prescription_id,patient_id,medication_name,quantity_ordered,payment_status,order_status,created_at,updated_at"),
            URLQueryItem(name: "patient_id", value: "eq.\(patientId.uuidString.lowercased())"),
            URLQueryItem(name: "order", value: "created_at.desc")
        ]

        var request = URLRequest(url: comps.url!)
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        let (data, _) = try await URLSession.shared.data(for: request)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            let withFractional = ISO8601DateFormatter()
            withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = withFractional.date(from: raw) {
                return date
            }
            let fallback = ISO8601DateFormatter()
            fallback.formatOptions = [.withInternetDateTime]
            if let date = fallback.date(from: raw) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid medication order timestamp: \(raw)")
        }
        return try decoder.decode([MedicationOrder].self, from: data)
    }

    private func fetchBillingSnapshot(patientId: UUID, accessToken: String) async throws -> (bills: [ConsultationBill], totals: [UUID: Decimal]) {
        let service = try SupabaseBillingService(accessTokenProvider: { accessToken })
        async let allBills = service.fetchAllBillsAdmin()
        async let invoiceTotals = service.fetchInvoiceTotals()

        let (bills, totals) = try await (allBills, invoiceTotals)
        let patientBills = bills.filter { $0.patientId == patientId }
        let totalsByBill = Dictionary(uniqueKeysWithValues: totals.map { ($0.billId, $0.finalAmount) })
        return (patientBills, totalsByBill)
    }
}

private struct AdminPatientDetailView: View {
    @EnvironmentObject var auth: AuthService

    let patient: AdminPatientStatisticsViewModel.PatientRow
    let periodLabel: String

    @StateObject private var vm = AdminPatientDetailViewModel()
    @State private var selectedFilter: AdminPatientDetailViewModel.Filter = .overview
    private let accentColor: Color = .teal

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                VStack(spacing: 10) {
                    ProfileAvatarView(
                        initials: String(patient.name.prefix(2)).uppercased(),
                        size: 72,
                        color: accentColor
                    )

                    Text(patient.name)
                        .font(.title2.bold())
                    Text(patient.email)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 12)

                summaryStrip

                if vm.isLoading && isCurrentFilterEmpty {
                    ProgressView("Loading \(selectedFilter.title.lowercased())...")
                        .padding(.top, 24)
                } else {
                    contentForSelectedFilter
                }

                if let errorMessage = vm.errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
        .background {
            RadialGradient(
                colors: [accentColor.opacity(0.14), Color(.systemGroupedBackground)],
                center: .top,
                startRadius: 10,
                endRadius: 1000
            )
            .ignoresSafeArea()
        }
        .navigationTitle("Patient Details")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    ForEach(AdminPatientDetailViewModel.Filter.allCases) { filter in
                        Button {
                            selectedFilter = filter
                        } label: {
                            Label(filter.title, systemImage: filter.icon)
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: selectedFilter.icon)
                        Text(selectedFilter.title)
                            .font(.caption.bold())
                        Image(systemName: "chevron.down")
                            .font(.caption2)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .foregroundStyle(accentColor)
                    .background(accentColor.opacity(0.12), in: Capsule())
                }
            }
        }
        .task(id: auth.currentAccessToken) {
            await vm.load(patientId: patient.id, accessToken: auth.currentAccessToken)
        }
        .refreshable {
            await vm.load(patientId: patient.id, accessToken: auth.currentAccessToken)
        }
    }

    private var summaryStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                summaryPill(icon: "calendar.badge.clock", label: "Appointments", value: "\(vm.appointments.count)", color: accentColor)
                summaryPill(icon: "pills.fill", label: "Medication Orders", value: "\(vm.medicationOrders.count)", color: accentColor)
                summaryPill(icon: "creditcard.fill", label: "Bills", value: "\(vm.bills.count)", color: accentColor)
            }
        }
    }

    @ViewBuilder
    private var contentForSelectedFilter: some View {
        switch selectedFilter {
        case .overview:
            overviewSection
        case .appointments:
            appointmentsSection
        case .medicationOrders:
            medicationOrdersSection
        case .bills:
            billsSection
        }
    }

    private var isCurrentFilterEmpty: Bool {
        switch selectedFilter {
        case .overview:
            false
        case .appointments:
            vm.appointments.isEmpty
        case .medicationOrders:
            vm.medicationOrders.isEmpty
        case .bills:
            vm.bills.isEmpty
        }
    }

    private var overviewSection: some View {
        VStack(spacing: 14) {
            detailCard(title: "Patient Overview") {
                detailRow(label: "Visits in \(periodLabel)", value: "\(patient.visitsInPeriod)")
                detailRow(label: "Total Visits", value: "\(patient.totalVisits)")
                detailRow(label: "Age", value: patient.age.map { "\($0)" } ?? "N/A")
                detailRow(label: "Gender", value: patient.gender ?? "N/A")
                detailRow(label: "Blood Type", value: patient.bloodType ?? "N/A")
                detailRow(
                    label: "Latest Visit",
                    value: patient.latestVisit?.formatted(date: .abbreviated, time: .shortened) ?? "No visits yet"
                )
            }

            detailCard(title: "Record Snapshot") {
                detailRow(label: "Appointments", value: "\(vm.appointments.count)")
                detailRow(label: "Medication Orders", value: "\(vm.medicationOrders.count)")
                detailRow(label: "Bills", value: "\(vm.bills.count)")
            }
        }
    }

    private var appointmentsSection: some View {
        detailCard(title: "Appointments") {
            if vm.appointments.isEmpty {
                filterEmptyState(
                    title: "No Appointments",
                    message: "This patient has no appointments available for admin review."
                )
            } else {
                ForEach(vm.appointments, id: \.id) { appointment in
                    recordRow(
                        icon: appointmentStatusIcon(appointment.status),
                        iconColor: appointmentStatusColor(appointment.status),
                        title: appointment.startsAt.formatted(date: .abbreviated, time: .shortened),
                        subtitle: doctorLabel(for: appointment.doctorId),
                        trailing: appointmentStatusText(appointment.status),
                        trailingColor: appointmentStatusColor(appointment.status),
                        footnote: appointment.reason
                    )
                }
            }
        }
    }

    private var medicationOrdersSection: some View {
        detailCard(title: "Medication Orders") {
            if vm.medicationOrders.isEmpty {
                filterEmptyState(
                    title: "No Medication Orders",
                    message: "No medication orders are available for this patient yet."
                )
            } else {
                ForEach(vm.medicationOrders, id: \.id) { order in
                    recordRow(
                        icon: "pills.fill",
                        iconColor: orderStatusColor(order.orderStatus),
                        title: order.medicationName,
                        subtitle: "Quantity \(order.quantityOrdered)",
                        trailing: orderStatusText(order.orderStatus),
                        trailingColor: orderStatusColor(order.orderStatus),
                        footnote: "Payment \(order.paymentStatus.displayName) • \(order.createdAt.formatted(date: .abbreviated, time: .shortened))"
                    )
                }
            }
        }
    }

    private var billsSection: some View {
        detailCard(title: "Bills") {
            if vm.bills.isEmpty {
                filterEmptyState(
                    title: "No Bills",
                    message: "No billing records are available for this patient yet."
                )
            } else {
                ForEach(vm.bills, id: \.id) { bill in
                    recordRow(
                        icon: "creditcard.fill",
                        iconColor: billStatusColor(bill.status),
                        title: bill.createdAt.formatted(date: .abbreviated, time: .shortened),
                        subtitle: "Bill ID \(bill.id.uuidString.prefix(8))",
                        trailing: billStatusText(bill.status),
                        trailingColor: billStatusColor(bill.status),
                        footnote: billAmountText(for: bill)
                    )
                }
            }
        }
    }

    @ViewBuilder
    private func detailCard(title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.headline.bold())
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .glassCard()
    }

    @ViewBuilder
    private func detailRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.subheadline.bold())
                .foregroundStyle(.primary)
                .multilineTextAlignment(.trailing)
        }
    }

    @ViewBuilder
    private func summaryPill(icon: String, label: String, value: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.caption.bold())
            Text(value)
                .font(.caption.bold().monospacedDigit())
            Text(label)
                .font(.caption)
                .opacity(0.8)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .foregroundStyle(color)
        .glassCard()
        .clipShape(Capsule())
    }

    @ViewBuilder
    private func recordRow(
        icon: String,
        iconColor: Color,
        title: String,
        subtitle: String,
        trailing: String,
        trailingColor: Color,
        footnote: String? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icon)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(iconColor)
                    .frame(width: 34, height: 34)
                    .background(iconColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.subheadline.bold())
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 10)

                Text(trailing)
                    .font(.caption2.bold())
                    .foregroundStyle(trailingColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(trailingColor.opacity(0.12), in: Capsule())
            }

            if let footnote, !footnote.isEmpty {
                Text(footnote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func filterEmptyState(title: String, message: String) -> some View {
        EmptyStateView(icon: selectedFilter.icon, title: title, message: message)
            .padding(.vertical, 12)
    }

    private func doctorLabel(for id: UUID) -> String {
        vm.doctorNames[id] ?? "Doctor \(id.uuidString.prefix(6))"
    }

    private func appointmentStatusText(_ rawStatus: String) -> String {
        AppointmentStatus(rawValue: rawStatus)?.displayName ?? rawStatus.replacingOccurrences(of: "_", with: " ").capitalized
    }

    private func appointmentStatusIcon(_ rawStatus: String) -> String {
        AppointmentStatus(rawValue: rawStatus)?.icon ?? "calendar"
    }

    private func appointmentStatusColor(_ rawStatus: String) -> Color {
        switch AppointmentStatus(rawValue: rawStatus) {
        case .pending: .orange
        case .confirmed: accentColor
        case .declined: .red
        case .inProgress: accentColor
        case .completed: .mint
        case .followUpPending: .purple
        case .cancelled: .gray
        case .rescheduled: .indigo
        case nil: .secondary
        }
    }

    private func orderStatusColor(_ status: OrderStatus) -> Color {
        switch status {
        case .placed: .orange
        case .processing: accentColor
        case .ready: .mint
        case .dispensed: .green
        case .cancelled: .gray
        }
    }

    private func orderStatusText(_ status: OrderStatus) -> String {
        switch status {
        case .placed: "Placed"
        case .processing: "Processing"
        case .ready: "Ready"
        case .dispensed: "Dispensed"
        case .cancelled: "Cancelled"
        }
    }

    private func billStatusText(_ status: ConsultationBill.Status) -> String {
        switch status {
        case .open: "Pending"
        case .locked: "Locked"
        case .paid: "Paid"
        case .cancelled: "Cancelled"
        }
    }

    private func billStatusColor(_ status: ConsultationBill.Status) -> Color {
        switch status {
        case .open: .orange
        case .locked: .blue
        case .paid: .green
        case .cancelled: .gray
        }
    }

    private func billAmountText(for bill: ConsultationBill) -> String {
        guard let total = vm.billTotals[bill.id] else {
            return "Awaiting invoice total"
        }
        return "Total \(currencyString(total))"
    }

    private func currencyString(_ amount: Decimal) -> String {
        let value = NSDecimalNumber(decimal: amount).doubleValue
        return value.formatted(.currency(code: "INR"))
    }
}

#Preview {
    AdminUserManagementView()
        .environmentObject(AuthService())
}
