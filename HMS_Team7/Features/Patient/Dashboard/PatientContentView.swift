//
//  PatientContentView.swift
//  HMS
//
//  Hospital Management System — Patient TabView Shell
//  3 tabs (Dashboard, Appointments, Health) + Search
//

import SwiftUI

struct PatientContentView: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var dataStore: HMSDataStore
    @Environment(\.scenePhase) private var scenePhase

    @StateObject private var notifService = NotificationService()
    @StateObject private var a11y = PatientAccessibilitySettings()
    @State private var selectedTab: PatientTab = .dashboard

    enum PatientTab: String, CaseIterable {
        case dashboard, appointments, bills, health, search

        var title: String {
            switch self {
            case .dashboard: "Dashboard"
            case .appointments: "Appointments"
            case .bills: "Bills"
            case .health: "Health"
            case .search: "Search"
            }
        }

        var icon: String {
            switch self {
            case .dashboard: "heart.text.clipboard"
            case .appointments: "calendar.badge.clock"
            case .bills: "creditcard.fill"
            case .health: "cross.case.fill"
            case .search: "magnifyingglass"
            }
        }
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab(PatientTab.dashboard.title, systemImage: PatientTab.dashboard.icon, value: .dashboard) {
                PatientDashboardView(selectedTab: $selectedTab)
            }

            Tab(PatientTab.appointments.title, systemImage: PatientTab.appointments.icon, value: .appointments) {
                PatientAppointmentsView()
            }

            Tab(PatientTab.health.title, systemImage: PatientTab.health.icon, value: .health) {
                PatientHealthView()
            }
            
            Tab(PatientTab.bills.title, systemImage: PatientTab.bills.icon, value: .bills) {
                PatientBillsView()
            }

            Tab(value: .search, role: .search) {
                if #available(iOS 26, *) {
                    AISymptomAssistantView()
                } else {
                    PatientSearchView()
                }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tint(.blue)
        .environmentObject(notifService)
        .environmentObject(a11y)
        .environment(\.dynamicTypeSize, a11y.dynamicTypeSize)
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
    PatientContentView()
        .environmentObject(AuthService())
        .environmentObject(HMSDataStore())
}
