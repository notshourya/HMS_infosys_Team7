//
//  DoctorContentView.swift
//  HMS
//
//  Hospital Management System — Doctor TabView Shell
//  3 tabs + Search: Dashboard | Appointments | Patients | Search
//

import SwiftUI

struct DoctorContentView: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var dataStore: HMSDataStore

    @StateObject private var notifService = NotificationService()
    @State private var selectedTab: DoctorTab = .schedule

    enum DoctorTab: String {
        case dashboard, schedule, patients, search

        var title: String {
            switch self {
            case .dashboard: "Dashboard"
            case .schedule:  "Schedule"
            case .patients:  "Patients"
            case .search:    "Search"
            }
        }

        var icon: String {
            switch self {
            case .dashboard: "stethoscope"
            case .schedule:  "calendar.badge.clock"
            case .patients:  "person.2.fill"
            case .search:    "magnifyingglass"
            }
        }
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab(DoctorTab.dashboard.title, systemImage: DoctorTab.dashboard.icon, value: .dashboard) {
                DoctorDashboardView(selectedTab: $selectedTab)
            }

            Tab(DoctorTab.schedule.title, systemImage: DoctorTab.schedule.icon, value: .schedule) {
                DoctorScheduleHubView()
            }

            Tab(DoctorTab.patients.title, systemImage: DoctorTab.patients.icon, value: .patients) {
                DoctorPatientsHubView()
            }

            Tab(value: .search, role: .search) {
                DoctorSearchView()
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tint(.teal)
        .environmentObject(notifService)
    }
}

#Preview {
    DoctorContentView()
        .environmentObject(AuthService())
        .environmentObject(HMSDataStore())
}
