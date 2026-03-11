//
//  AdminContentView.swift
//  HMS
//
//  Hospital Management System — Admin TabView Shell
//

import SwiftUI

struct AdminContentView: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var dataStore: HMSDataStore

    @State private var selectedTab: AdminTab = .dashboard

    enum AdminTab: String {
        case dashboard, staff, users, departments, billing, inventory, reports, settings

        var title: String {
            switch self {
            case .dashboard: "Overview"
            case .staff: "Staff"
            case .users: "Users"
            case .departments: "Departments"
            case .billing: "Billing"
            case .inventory: "Inventory"
            case .reports: "Reports"
            case .settings: "Settings"
            }
        }

        var icon: String {
            switch self {
            case .dashboard: "chart.bar.fill"
            case .staff: "person.3.fill"
            case .users: "person.2.fill"
            case .departments: "building.2.fill"
            case .billing: "creditcard.fill"
            case .inventory: "shippingbox.fill"
            case .reports: "chart.xyaxis.line"
            case .settings: "gearshape.fill"
            }
        }
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab(AdminTab.dashboard.title, systemImage: AdminTab.dashboard.icon, value: .dashboard) {
                AdminDashboardView()
            }

            Tab(AdminTab.staff.title, systemImage: AdminTab.staff.icon, value: .staff) {
                AdminStaffManagementView()
            }

            Tab(AdminTab.users.title, systemImage: AdminTab.users.icon, value: .users) {
                AdminUserManagementView()
            }

            Tab(AdminTab.departments.title, systemImage: AdminTab.departments.icon, value: .departments) {
                AdminDepartmentsView()
            }

            Tab(AdminTab.billing.title, systemImage: AdminTab.billing.icon, value: .billing) {
                AdminBillingView()
            }

            Tab(AdminTab.inventory.title, systemImage: AdminTab.inventory.icon, value: .inventory) {
                AdminInventoryView()
            }

            Tab(AdminTab.reports.title, systemImage: AdminTab.reports.icon, value: .reports) {
                AdminReportsView()
            }

            Tab(AdminTab.settings.title, systemImage: AdminTab.settings.icon, value: .settings) {
                AdminSettingsView()
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tint(.red)
    }
}

// MARK: - Admin Dashboard

struct AdminDashboardView: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var dataStore: HMSDataStore

    private let accentColor: Color = .red

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    // Greeting
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Admin Console")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        Text(auth.currentUserName)
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0)

                    // Stats
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            DashboardStatPill(icon: "person.2.fill", label: "Total Patients", value: "\(dataStore.patients.count)", color: .blue)
                            DashboardStatPill(icon: "stethoscope", label: "Doctors", value: "\(dataStore.doctors.count)", color: .teal)
                            DashboardStatPill(icon: "building.2.fill", label: "Departments", value: "\(dataStore.departments.count)", color: .purple)
                            DashboardStatPill(icon: "calendar", label: "Appointments", value: "\(dataStore.appointments.count)", color: .orange)
                        }
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.1)

                    // Quick Actions
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: "Administration", icon: "shield.fill")
                            .padding(.horizontal, 20)

                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                            adminAction(icon: "person.badge.plus", title: "Add Staff", color: .red)
                            adminAction(icon: "building.2.fill", title: "Manage Depts", color: .purple)
                            adminAction(icon: "doc.text.magnifyingglass", title: "Audit Logs", color: .orange)
                            adminAction(icon: "chart.bar.xaxis", title: "Analytics", color: .blue)
                        }
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.2)

                    // Inventory Alerts
                    if !dataStore.lowStockItems.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader(title: "Inventory Alerts", icon: "exclamationmark.triangle.fill")
                                .padding(.horizontal, 20)

                            ForEach(dataStore.lowStockItems) { item in
                                HStack(spacing: 12) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .foregroundStyle(.orange.gradient)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.name)
                                            .font(.headline)
                                        Text("Stock: \(item.currentStock) / Min: \(item.minimumStock)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                }
                                .padding(14)
                                .glassCard()
                                .padding(.horizontal, 20)
                            }
                        }
                        .animateOnAppear(delay: 0.3)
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
            .navigationTitle("Overview")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    @ViewBuilder
    private func adminAction(icon: String, title: String, color: Color) -> some View {
        Button { } label: {
            VStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(color.gradient)
                Text(title)
                    .font(.caption.bold())
                    .foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            .glassCard()
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Admin Staff View

struct AdminStaffView: View {
    @EnvironmentObject var dataStore: HMSDataStore

    private let accentColor: Color = .red

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // Doctors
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
