//
//  AdminContentView.swift
//  HMS
//
//  Hospital Management System — Admin TabView Shell
//

import SwiftUI
import Combine

// MARK: - Admin Content View

struct AdminContentView: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var dataStore: HMSDataStore

    @State private var selectedTab: AdminTab = .overview

    @StateObject private var notifService = NotificationService()
    @Environment(\.scenePhase) private var scenePhase

    enum AdminTab: String {
        case overview, staff, patients, billing, search

        var title: String {
            switch self {
            case .overview: "Overview"
            case .staff: "Staff"
            case .patients: "Patients"
            case .billing: "Bills"
            case .search: "Search"
            }
        }

        var icon: String {
            switch self {
            case .overview: "chart.bar.fill"
            case .staff: "person.3.fill"
            case .patients: "cross.case.fill"
            case .billing: "creditcard.fill"
            case .search: "magnifyingglass"
            }
        }
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab(AdminTab.overview.title, systemImage: AdminTab.overview.icon, value: AdminTab.overview) {
                AdminOverviewView(selectedTab: $selectedTab)
            }

            Tab(AdminTab.staff.title, systemImage: AdminTab.staff.icon, value: AdminTab.staff) {
                AdminStaffHubView()
            }

            Tab(AdminTab.patients.title, systemImage: AdminTab.patients.icon, value: AdminTab.patients) {
                AdminUserManagementView()
            }

            Tab(AdminTab.billing.title, systemImage: AdminTab.billing.icon, value: AdminTab.billing) {
                AdminBillingView()
            }

            Tab(value: AdminTab.search, role: .search) {
                AdminSearchView()
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tint(.teal)
        .environmentObject(notifService)
        .task(id: auth.currentUserId) {
            await refreshNotificationsLoop()
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active else { return }
            Task { await loadNotificationsOnce() }
        }
    }

    private func refreshNotificationsLoop() async {
        while !Task.isCancelled {
            await loadNotificationsOnce()
            try? await Task.sleep(for: .seconds(20))
        }
    }

    private func loadNotificationsOnce() async {
        guard let userId = auth.currentUserId,
              let token = auth.currentAccessToken else { return }
        await notifService.load(userId: userId, accessToken: token)
    }
}

// MARK: - Admin Overview View

struct AdminOverviewView: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var notifService: NotificationService

    @Binding var selectedTab: AdminContentView.AdminTab
    @State private var showProfileSheet = false
    @State private var showAnalyticsSheet = false
    @State private var showInventorySheet = false
    @State private var showAddStaffSheet = false
    @StateObject private var staffVM = StaffManagementViewModel()

    private let accentColor: Color = .teal

    private var greetingPeriod: String {
        let hour = Calendar.current.component(.hour, from: Date())
        if hour < 12 { return "Morning" }
        else if hour < 17 { return "Afternoon" }
        else { return "Evening" }
    }

    private func inrFormatted(_ value: Decimal) -> String {
        let fmt = NumberFormatter()
        fmt.numberStyle = .currency
        fmt.currencySymbol = "₹"
        fmt.maximumFractionDigits = 0
        return fmt.string(from: value as NSDecimalNumber) ?? "₹0"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {

                    // MARK: Greeting Header
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Good \(greetingPeriod),")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        Text(auth.currentUserName)
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
                    .animateOnAppear(delay: 0)

                    // MARK: KPI Stat Pills
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            DashboardStatPill(
                                icon: "person.2.fill",
                                label: "Patients",
                                value: "\(dataStore.patients.count)",
                                color: .blue
                            )
                            DashboardStatPill(
                                icon: "stethoscope",
                                label: "Doctors",
                                value: "\(dataStore.doctors.count)",
                                color: .teal
                            )
                            DashboardStatPill(
                                icon: "calendar",
                                label: "Appointments",
                                value: "\(dataStore.appointments.count)",
                                color: .orange
                            )
                            DashboardStatPill(
                                icon: "dollarsign.circle.fill",
                                label: "Revenue",
                                value: inrFormatted(dataStore.totalRevenue),
                                color: .green
                            )
                        }
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.1)

                    // MARK: Analytics
                    AdminAnalyticsWidget()
                        .animateOnAppear(delay: 0.2)

                    // MARK: Quick Actions
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: "Quick Actions", icon: "bolt.fill")
                            .padding(.horizontal, 20)

                        LazyVGrid(
                            columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                            spacing: 12
                        ) {
                            AdminQuickActionCard(icon: "person.badge.plus", title: "Add Staff", color: .teal) {
                                showAddStaffSheet = true
                            }
                            AdminQuickActionCard(icon: "person.badge.plus", title: "Patient Statistic", color: .blue) {
                                selectedTab = .patients
                            }
                            AdminQuickActionCard(icon: "chart.xyaxis.line", title: "View Reports", color: .purple) {
                                showAnalyticsSheet = true
                            }
                            AdminQuickActionCard(icon: "shippingbox.fill", title: "Inventory", color: .orange) {
                                showInventorySheet = true
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.3)

//                    // MARK: Inventory Alerts
//                    AdminInventoryAlertsSection()
//                        .animateOnAppear(delay: 0.4)

//                    // MARK: Recent Activity
//                    AdminRecentActivitySection()
//                        .animateOnAppear(delay: 0.5)

                    Spacer(minLength: 40)
                }
                .padding(.top, 4)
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
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 16) {
                        NotificationBellButton(accentColor: .teal)
                        
                        Button {
                            showProfileSheet = true
                        } label: {
                            ProfileAvatarView(
                                initials: String(auth.currentUserName.prefix(2)).uppercased(),
                                size: 32,
                                color: .teal
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .sheet(isPresented: $showProfileSheet) {
                AdminProfileSheet()
            }
            .sheet(isPresented: $showAnalyticsSheet) {
                NavigationStack { AdminAnalyticsDashboardView() }
            }
            .sheet(isPresented: $showInventorySheet) {
                NavigationStack { AdminInventoryView() }
            }
            .sheet(isPresented: $showAddStaffSheet) {
                AddStaffSheet(vm: staffVM) {
                    Task { await staffVM.reload() }
                }
            }
            .task {
                await dataStore.refreshAdminAnalyticsData(accessToken: auth.currentAccessToken ?? "")
                
                staffVM.authService = auth
                if let token = auth.currentAccessToken {
                    await staffVM.load(accessToken: token)
                }
            }
        }
    }
}

// MARK: - Admin Quick Action Card

private struct AdminQuickActionCard: View {
    let icon: String
    let title: String
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(color.gradient)
                Text(title)
                    .font(.caption.bold())
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            .glassCard()
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Admin Analytics Widget

private struct AdminAnalyticsWidget: View {
    @EnvironmentObject var dataStore: HMSDataStore

    @State private var selectedRange: TimeRange = .sevenDays
    @State private var animateBars = false

    private func inrFormatted(_ value: Decimal) -> String {
        let fmt = NumberFormatter()
        fmt.numberStyle = .currency
        fmt.currencySymbol = "₹"
        fmt.maximumFractionDigits = 0
        return fmt.string(from: value as NSDecimalNumber) ?? "₹0"
    }

    enum TimeRange: String, CaseIterable {
        case sevenDays = "7D"
        case thirtyDays = "30D"
        case ninetyDays = "90D"
    }

    private var calendar: Calendar { Calendar.current }

    private var rangeDays: Int {
        switch selectedRange {
        case .sevenDays: return 7
        case .thirtyDays: return 30
        case .ninetyDays: return 90
        }
    }

    private var appointmentsInRange: [HMSAppointment] {
        let cutoff = calendar.date(byAdding: .day, value: -rangeDays, to: Date()) ?? Date()
        return dataStore.appointments.filter { $0.scheduledDate >= cutoff }
    }

    private var completionRate: Double {
        let total = appointmentsInRange.count
        guard total > 0 else { return 0 }
        let completed = appointmentsInRange.filter { $0.status == .completed }.count
        return Double(completed) / Double(total) * 100
    }

    private var avgPerDay: Double {
        guard rangeDays > 0 else { return 0 }
        return Double(appointmentsInRange.count) / Double(rangeDays)
    }

    // Last 7 days bar data (always 7 bars for chart)
    private var barData: [Int] {
        (0..<7).map { offset -> Int in
            guard let day = calendar.date(byAdding: .day, value: -(6 - offset), to: Date()) else { return 0 }
            return dataStore.appointments.filter {
                calendar.isDate($0.scheduledDate, inSameDayAs: day)
            }.count
        }
    }

    private var maxBar: Int { max(barData.max() ?? 1, 1) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionHeader(title: "Analytics", icon: "chart.bar.fill")
                .padding(.horizontal, 20)

            VStack(spacing: 16) {
                // Time range picker
                Picker("Range", selection: $selectedRange) {
                    ForEach(TimeRange.allCases, id: \.self) { range in
                        Text(range.rawValue).tag(range)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: selectedRange) {
                    animateBars = false
                    withAnimation(.easeOut(duration: 0.6)) {
                        animateBars = true
                    }
                }

                // KPI row
                HStack(spacing: 12) {
                    analyticsKPI(label: "Total Appts", value: "\(appointmentsInRange.count)", color: .orange)
                    analyticsKPI(label: "Completion", value: String(format: "%.0f%%", completionRate), color: .green)
                    analyticsKPI(label: "Avg / Day", value: String(format: "%.1f", avgPerDay), color: .blue)
                }

                // Bar chart — last 7 days
                VStack(alignment: .leading, spacing: 8) {
                    Text("Last 7 Days")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)

                    HStack(alignment: .bottom, spacing: 8) {
                        ForEach(0..<7, id: \.self) { index in
                            let count = barData[index]
                            let heightFraction = maxBar > 0 ? Double(count) / Double(maxBar) : 0
                            let barHeight = max(CGFloat(heightFraction) * 80, 4)
                            let dayLabel: String = {
                                guard let day = Calendar.current.date(byAdding: .day, value: -(6 - index), to: Date()) else { return "" }
                                let formatter = DateFormatter()
                                formatter.dateFormat = "EEE"
                                return formatter.string(from: day)
                            }()

                            VStack(spacing: 4) {
                                if count > 0 {
                                    Text("\(count)")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(.secondary)
                                }
                                Rectangle()
                                    .fill(Color.orange.gradient)
                                    .frame(height: animateBars ? barHeight : 4)
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                                    .animation(.spring(response: 0.5, dampingFraction: 0.7).delay(Double(index) * 0.05), value: animateBars)
                                Text(dayLabel)
                                    .font(.system(size: 9))
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(height: 110)
                }

                // Revenue trend
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Total Revenue")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(inrFormatted(dataStore.totalRevenue))
                            .font(.headline.bold())
                    }
                    Spacer()
                    Label("Trending Up", systemImage: "arrow.up.right.circle.fill")
                        .font(.caption.bold())
                        .foregroundStyle(.green)
                }
            }
            .padding(16)
            .glassCard()
            .padding(.horizontal, 20)
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.6).delay(0.3)) {
                animateBars = true
            }
        }
    }

    @ViewBuilder
    private func analyticsKPI(label: String, value: String, color: Color) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.headline.bold())
                .foregroundStyle(color)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .glassEffect(in: .capsule)
    }
}

// MARK: - Admin Inventory Alerts Section

private struct AdminInventoryAlertsSection: View {
    @EnvironmentObject var dataStore: HMSDataStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Inventory Alerts", icon: "exclamationmark.triangle.fill")
                .padding(.horizontal, 20)

            if dataStore.lowStockItems.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green.gradient)
                        .font(.title3)
                    Text("All stock levels healthy")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(14)
                .glassCard()
                .padding(.horizontal, 20)
            } else {
                ForEach(dataStore.lowStockItems) { item in
                    HStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange.gradient)
                            .font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.medicationName)
                                .font(.headline)
                            Text("\(item.stockQuantity) \(item.unit) remaining · Threshold: \(item.reorderThreshold)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Reorder") {
                            // Opens inventory management for this item
                            // Full reorder flow is handled via Inventory tab
                        }
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.orange))
                    }
                    .padding(14)
                    .glassCard()
                    .padding(.horizontal, 20)
                }
            }
        }
    }
}

// MARK: - Admin Recent Activity Section

private struct AdminRecentActivitySection: View {
    @EnvironmentObject var dataStore: HMSDataStore

    private var recentAppointments: [HMSAppointment] {
        dataStore.appointments
            .sorted { $0.scheduledDate > $1.scheduledDate }
            .prefix(5)
            .map { $0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Recent Activity", icon: "clock.fill")
                .padding(.horizontal, 20)

            if recentAppointments.isEmpty {
                HStack {
                    Image(systemName: "calendar.badge.exclamationmark")
                        .foregroundStyle(.secondary)
                    Text("No recent appointments")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(14)
                .glassCard()
                .padding(.horizontal, 20)
            } else {
                ForEach(recentAppointments) { appointment in
                    AdminActivityRow(appointment: appointment)
                        .padding(.horizontal, 20)
                }
            }
        }
    }
}

private struct AdminActivityRow: View {
    @EnvironmentObject var dataStore: HMSDataStore
    let appointment: HMSAppointment

    private var patientName: String {
        dataStore.patient(for: appointment.patientId)?.name ?? "Unknown Patient"
    }

    private var doctorName: String {
        dataStore.doctor(for: appointment.doctorId)?.name ?? "Unknown Doctor"
    }

    private var statusColor: Color {
        switch appointment.status {
        case .completed: return .green
        case .cancelled, .declined: return .red
        case .inProgress: return .blue
        case .pending: return .orange
        case .confirmed: return .teal
        default: return .secondary
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            ProfileAvatarView(
                initials: String(patientName.prefix(2)).uppercased(),
                size: 40,
                color: .blue
            )
            VStack(alignment: .leading, spacing: 2) {
                Text(patientName)
                    .font(.headline)
                Text("Dr. \(doctorName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(appointment.status.displayName)
                .font(.caption.bold())
                .foregroundStyle(statusColor)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Capsule().fill(statusColor.opacity(0.15)))
        }
        .padding(14)
        .glassCard()
    }
}

// MARK: - Admin Profile Sheet

struct AdminProfileSheet: View {
    @EnvironmentObject var auth: AuthService
    @Environment(\.dismiss) private var dismiss

    @State private var showSignOutConfirmation = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    // Profile Header
                    VStack(spacing: 12) {
                        ProfileAvatarView(
                            initials: String(auth.currentUserName.prefix(2)).uppercased(),
                            size: 80,
                            color: .teal
                        )
                        Text(auth.currentUserName)
                            .font(.title2.bold())
                        if !auth.currentUserEmail.isEmpty {
                            Text(auth.currentUserEmail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Text("Administrator")
                            .font(.caption.bold())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(Color.teal.gradient))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 20)

                    // Sign Out
                    Button {
                        showSignOutConfirmation = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "rectangle.portrait.and.arrow.right")
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(.red)
                            Text("Sign Out")
                                .font(.subheadline.bold())
                                .foregroundStyle(.red)
                            Spacer()
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 16)
                        .glassCard()
                        .padding(.horizontal, 20)
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 40)
                }
            }
            .navigationTitle("Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .alert("Sign Out", isPresented: $showSignOutConfirmation) {
                Button("Sign Out", role: .destructive) {
                    dismiss()
                    auth.triggerSignOut()
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("Are you sure you want to sign out?")
            }
        }
    }
}

// MARK: - Admin Search ViewModel

@MainActor
final class AdminSearchViewModel: ObservableObject {
    @Published var profiles: [SupabaseProfileRecord] = []
    @Published var departments: [Department] = []
    @Published var isLoading = false

    var patients:       [SupabaseProfileRecord] { profiles.filter { $0.role == "patient" } }
    var doctors:        [SupabaseProfileRecord] { profiles.filter { $0.role == "doctor" } }
    var nurses:         [SupabaseProfileRecord] { profiles.filter { $0.role == "nurse" } }
    var labStaff:       [SupabaseProfileRecord] { profiles.filter { $0.role == "lab_staff" } }
    var pharmacyStaff:  [SupabaseProfileRecord] { profiles.filter { $0.role == "pharmacy_staff" } }

    func load(token: String) async {
        guard !token.isEmpty, let baseURL = SupabaseConfig.url else { return }
        isLoading = true
        defer { isLoading = false }
        async let profilesResult = fetchProfiles(baseURL: baseURL, token: token)
        async let deptsResult    = fetchDepartments(baseURL: baseURL, token: token)
        profiles    = (try? await profilesResult) ?? profiles
        departments = (try? await deptsResult)    ?? departments
    }

    private func fetchProfiles(baseURL: URL, token: String) async throws -> [SupabaseProfileRecord] {
        var comps = URLComponents(
            url: baseURL.appendingPathComponent("rest").appendingPathComponent("v1").appendingPathComponent("profiles"),
            resolvingAgainstBaseURL: false
        )
        comps?.queryItems = [
            URLQueryItem(name: "role", value: "in.(patient,doctor,nurse,lab_staff,pharmacy_staff)"),
            URLQueryItem(name: "select", value: "id,email,role,full_name,is_active"),
            URLQueryItem(name: "is_active", value: "eq.true"),
            URLQueryItem(name: "limit", value: "1000")
        ]
        guard let url = comps?.url else { return [] }
        var req = URLRequest(url: url)
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, _) = try await URLSession.shared.data(for: req)
        return (try? JSONDecoder().decode([SupabaseProfileRecord].self, from: data)) ?? []
    }

    private func fetchDepartments(baseURL: URL, token: String) async throws -> [Department] {
        var comps = URLComponents(
            url: baseURL.appendingPathComponent("rest").appendingPathComponent("v1").appendingPathComponent("departments"),
            resolvingAgainstBaseURL: false
        )
        comps?.queryItems = [
            URLQueryItem(name: "is_active", value: "eq.true"),
            URLQueryItem(name: "select", value: "id,name,description,department_type,is_active,symptom_keywords,created_at,updated_at"),
            URLQueryItem(name: "limit", value: "200")
        ]
        guard let url = comps?.url else { return [] }
        var req = URLRequest(url: url)
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, _) = try await URLSession.shared.data(for: req)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([Department].self, from: data)) ?? []
    }
}

// MARK: - Admin Search View

struct AdminSearchView: View {
    @EnvironmentObject var auth: AuthService
    @StateObject private var searchVM = AdminSearchViewModel()

    @State private var searchText = ""
    @AppStorage("adminRecentSearches") private var recentSearchesData: Data = Data()

    private let accentColor: Color = .teal

    private var query: String { searchText.trimmingCharacters(in: .whitespaces).lowercased() }

    // MARK: Scoring

    private func score(_ target: String) -> Int {
        let t = target.lowercased()
        let q = query
        guard !q.isEmpty, !t.isEmpty else { return 0 }
        if t == q { return 6 }
        if t.hasPrefix(q) { return 4 }
        if t.contains(q) { return 3 }
        if q.count >= 3 && t.split(separator: " ").contains(where: { $0.hasPrefix(q) }) { return 2 }
        return 0
    }

    private struct Hit<T>: Identifiable {
        let id = UUID(); let item: T; let rank: Int
    }

    // MARK: Results — all sourced from searchVM (fetched directly from Supabase)

    private var patients: [Hit<SupabaseProfileRecord>] {
        guard !query.isEmpty else { return [] }
        return searchVM.patients.compactMap {
            let r = score($0.fullName ?? "") * 3 + score($0.email ?? "")
            return r > 0 ? Hit(item: $0, rank: r) : nil
        }.sorted { $0.rank > $1.rank }
    }

    private var doctors: [Hit<SupabaseProfileRecord>] {
        guard !query.isEmpty else { return [] }
        return searchVM.doctors.compactMap {
            let r = score($0.fullName ?? "") * 3 + score($0.email ?? "")
            return r > 0 ? Hit(item: $0, rank: r) : nil
        }.sorted { $0.rank > $1.rank }
    }

    private var nurses: [Hit<SupabaseProfileRecord>] {
        guard !query.isEmpty else { return [] }
        return searchVM.nurses.compactMap {
            let r = score($0.fullName ?? "") * 3 + score($0.email ?? "")
            return r > 0 ? Hit(item: $0, rank: r) : nil
        }.sorted { $0.rank > $1.rank }
    }

    private var labStaff: [Hit<SupabaseProfileRecord>] {
        guard !query.isEmpty else { return [] }
        return searchVM.labStaff.compactMap {
            let r = score($0.fullName ?? "") * 3 + score($0.email ?? "")
            return r > 0 ? Hit(item: $0, rank: r) : nil
        }.sorted { $0.rank > $1.rank }
    }

    private var pharmacyStaff: [Hit<SupabaseProfileRecord>] {
        guard !query.isEmpty else { return [] }
        return searchVM.pharmacyStaff.compactMap {
            let r = score($0.fullName ?? "") * 3 + score($0.email ?? "")
            return r > 0 ? Hit(item: $0, rank: r) : nil
        }.sorted { $0.rank > $1.rank }
    }

    private var departments: [Hit<Department>] {
        guard !query.isEmpty else { return [] }
        return searchVM.departments.compactMap {
            let r = score($0.name) * 3 + score($0.description ?? "") * 2 +
                    $0.symptomKeywords.map { score($0) }.reduce(0, +)
            return r > 0 ? Hit(item: $0, rank: r) : nil
        }.sorted { $0.rank > $1.rank }
    }

    private var hasAnyResults: Bool {
        !patients.isEmpty || !doctors.isEmpty || !nurses.isEmpty ||
        !labStaff.isEmpty || !pharmacyStaff.isEmpty || !departments.isEmpty
    }

    // MARK: Recent Searches

    private var recentSearches: [String] {
        (try? JSONDecoder().decode([String].self, from: recentSearchesData)) ?? []
    }

    private func saveSearch(_ term: String) {
        let t = term.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        var list = recentSearches.filter { $0.lowercased() != t.lowercased() }
        list.insert(t, at: 0)
        recentSearchesData = (try? JSONEncoder().encode(Array(list.prefix(6)))) ?? Data()
    }

    // MARK: Body

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if searchVM.isLoading && searchVM.profiles.isEmpty {
                        ProgressView("Loading…")
                            .padding(.top, 60)
                    } else if query.isEmpty {
                        emptyState
                    } else if !hasAnyResults {
                        noResults
                    } else {
                        resultsContent
                    }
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
            .navigationTitle("Search")
            .searchable(text: $searchText, prompt: "Patients, doctors, staff, departments…")
            .onSubmit(of: .search) { saveSearch(searchText) }
            .task {
                await searchVM.load(token: auth.currentAccessToken ?? "")
            }
        }
    }

    // MARK: Empty / No Results

    @ViewBuilder
    private var emptyState: some View {
        VStack(spacing: 20) {
            // Suggestion chips
            VStack(alignment: .leading, spacing: 10) {
                Text("Browse by category")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 20)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(["Patients", "Doctors", "Nurses", "Cardiology", "Pending bills", "Low stock"], id: \.self) { chip in
                            Button { searchText = chip } label: {
                                Text(chip)
                                    .font(.caption.bold())
                                    .padding(.horizontal, 14).padding(.vertical, 8)
                                    .foregroundStyle(accentColor)
                                    .background(Capsule().fill(accentColor.opacity(0.08)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }

            // Recent searches
            if !recentSearches.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeader(title: "Recent", icon: "clock.fill")
                        .padding(.horizontal, 20)
                    ForEach(recentSearches, id: \.self) { term in
                        Button { searchText = term } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "clock").foregroundStyle(.secondary).font(.subheadline)
                                Text(term).font(.subheadline).foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: "arrow.up.left").foregroundStyle(.tertiary).font(.caption)
                            }
                            .padding(.horizontal, 20).padding(.vertical, 10)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var noResults: some View {
        VStack(spacing: 12) {
            Image(systemName: "magnifyingglass").font(.system(size: 40)).foregroundStyle(.secondary)
            Text("No results for \"\(searchText)\"").font(.headline)
            Text("Try a different term — patient name, doctor, department, or bill ID.")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
        .padding(.top, 60)
    }

    // MARK: Results

    @ViewBuilder
    private var resultsContent: some View {
        if !patients.isEmpty {
            resultSection(title: "Patients", icon: "person.2.fill", color: .blue) {
                ForEach(patients.prefix(5)) { hit in
                    let name = hit.item.fullName ?? hit.item.email ?? "Unknown"
                    adminResultRow(
                        initials: initials(for: name), name: name,
                        subtitle: hit.item.email ?? "", color: .blue
                    )
                }
            }
        }
        if !doctors.isEmpty {
            resultSection(title: "Doctors", icon: "stethoscope", color: .teal) {
                ForEach(doctors.prefix(5)) { hit in
                    let name = hit.item.fullName ?? hit.item.email ?? "Unknown"
                    adminResultRow(
                        initials: initials(for: name), name: "Dr. \(name)",
                        subtitle: hit.item.email ?? "", color: .teal
                    )
                }
            }
        }
        if !nurses.isEmpty {
            resultSection(title: "Nurses", icon: "cross.case.fill", color: .blue) {
                ForEach(nurses.prefix(5)) { hit in
                    let name = hit.item.fullName ?? hit.item.email ?? "Unknown"
                    adminResultRow(
                        initials: initials(for: name), name: name,
                        subtitle: hit.item.email ?? "", color: .blue
                    )
                }
            }
        }
        if !labStaff.isEmpty {
            resultSection(title: "Lab Staff", icon: "testtube.2", color: .orange) {
                ForEach(labStaff.prefix(5)) { hit in
                    let name = hit.item.fullName ?? hit.item.email ?? "Unknown"
                    adminResultRow(
                        initials: initials(for: name), name: name,
                        subtitle: hit.item.email ?? "", color: .orange
                    )
                }
            }
        }
        if !pharmacyStaff.isEmpty {
            resultSection(title: "Pharmacy Staff", icon: "pills.fill", color: .indigo) {
                ForEach(pharmacyStaff.prefix(5)) { hit in
                    let name = hit.item.fullName ?? hit.item.email ?? "Unknown"
                    adminResultRow(
                        initials: initials(for: name), name: name,
                        subtitle: hit.item.email ?? "", color: .indigo
                    )
                }
            }
        }
        if !departments.isEmpty {
            resultSection(title: "Departments", icon: "building.2.fill", color: .purple) {
                ForEach(departments.prefix(5)) { hit in
                    adminResultRow(
                        icon: hit.item.departmentType == .medical ? "cross.case.fill" : "person.3.fill",
                        name: hit.item.name,
                        subtitle: hit.item.departmentType.displayName,
                        color: .purple
                    )
                }
            }
        }
    }

    private func initials(for name: String) -> String {
        let parts = name.split(separator: " ")
        let first = parts.first?.prefix(1) ?? ""
        let last = parts.count > 1 ? parts.last!.prefix(1) : ""
        return "\(first)\(last)".uppercased()
    }

    // MARK: Helpers

    @ViewBuilder
    private func resultSection<Content: View>(title: String, icon: String, color: Color, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: title, icon: icon)
                .padding(.horizontal, 20)
            LazyVStack(spacing: 8) {
                content()
            }
            .padding(.horizontal, 20)
        }
    }

    @ViewBuilder
    private func adminResultRow(
        initials: String? = nil,
        icon: String? = nil,
        name: String,
        subtitle: String,
        color: Color,
        badge: String? = nil,
        badgeColor: Color = .secondary
    ) -> some View {
        HStack(spacing: 12) {
            if let initials {
                ProfileAvatarView(initials: initials, size: 40, color: color)
            } else if let icon {
                ZStack {
                    Circle().fill(color.opacity(0.12)).frame(width: 40, height: 40)
                    Image(systemName: icon).font(.subheadline.bold()).foregroundStyle(color)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.subheadline.bold()).lineLimit(1)
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if let badge {
                Text(badge)
                    .font(.caption2.bold())
                    .foregroundStyle(badgeColor)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(badgeColor.opacity(0.12)))
            }
        }
        .padding(12)
        .glassCard()
    }

}

// MARK: - Admin Staff View (backwards compat)

struct AdminStaffView: View {
    @EnvironmentObject var dataStore: HMSDataStore

    private let accentColor: Color = .teal

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    SectionHeader(title: "Doctors (\(dataStore.doctors.count))", icon: "stethoscope")
                        .padding(.horizontal, 20)
                        .animateOnAppear(delay: 0)

                    ForEach(dataStore.doctors) { doctor in
                        HStack(spacing: 14) {
                            ProfileAvatarView(initials: doctor.initials, size: 44, color: .teal)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Dr. \(doctor.fullName)")
                                    .font(.headline)
                                Text(doctor.specialization)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(14)
                        .glassCard()
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.1)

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
            .navigationTitle("Staff")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        // Add staff - Phase 2+
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(accentColor.gradient)
                    }
                }
            }
        }
    }
}

#Preview {
    AdminContentView()
        .environmentObject(AuthService())
        .environmentObject(HMSDataStore())
}
