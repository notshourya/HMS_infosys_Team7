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
    @Environment(\.scenePhase) private var scenePhase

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

            Tab(
                auth.userRole == .nurse ? "Beds" : DoctorTab.schedule.title,
                systemImage: auth.userRole == .nurse ? "bed.double.fill" : DoctorTab.schedule.icon,
                value: .schedule
            ) {
                if auth.userRole == .nurse {
                    NurseBedsHubView()
                } else {
                    DoctorScheduleHubView()
                }
            }

            Tab(DoctorTab.patients.title, systemImage: DoctorTab.patients.icon, value: .patients) {
                if auth.userRole == .nurse {
                    NursePatientsHubView()
                } else {
                    DoctorPatientsHubView()
                }
            }

            Tab(value: .search, role: .search) {
                DoctorSearchView()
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

#Preview {
    DoctorContentView()
        .environmentObject(AuthService())
        .environmentObject(HMSDataStore())
}
