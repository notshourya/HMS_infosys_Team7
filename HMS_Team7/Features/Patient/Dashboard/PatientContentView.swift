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
    @StateObject private var readAloudService = PatientReadAloudService()
    @State private var selectedTab: PatientTab = .dashboard

    enum PatientTab: String, CaseIterable {
        case dashboard, appointments, bills, health, search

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
            Tab(tabTitle(.dashboard), systemImage: PatientTab.dashboard.icon, value: .dashboard) {
                PatientDashboardView(selectedTab: $selectedTab)
            }

            Tab(tabTitle(.appointments), systemImage: PatientTab.appointments.icon, value: .appointments) {
                PatientAppointmentsView()
            }

            Tab(tabTitle(.health), systemImage: PatientTab.health.icon, value: .health) {
                PatientHealthView()
            }
            
            Tab(tabTitle(.bills), systemImage: PatientTab.bills.icon, value: .bills) {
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
        .environmentObject(readAloudService)
        .environment(\.dynamicTypeSize, a11y.dynamicTypeSize)
        .environment(\.patientReduceMotionEnabled, a11y.reduceMotionEnabled)
        .environment(\.patientReduceTransparencyEnabled, a11y.reduceTransparencyEnabled)
        .environment(\.patientPlainLanguageEnabled, a11y.plainLanguageEnabled)
        .environment(\.patientLargeTouchTargetsEnabled, a11y.largerTouchTargetsEnabled)
        .environment(\.patientReadAloudEnabled, a11y.readAloudEnabled)
        .task(id: auth.currentUserId) {
            await refreshNotificationsLoop()
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active else { return }
            Task { await loadNotificationsOnce() }
        }
        .onChange(of: selectedTab) { _, _ in
            readAloudService.stop()
        }
    }

    private func tabTitle(_ tab: PatientTab) -> String {
        switch tab {
        case .dashboard:
            return a11y.copy("Dashboard", plain: "Home")
        case .appointments:
            return a11y.copy("Appointments", plain: "Visits")
        case .bills:
            return a11y.copy("Bills", plain: "Billing")
        case .health:
            return a11y.copy("Health", plain: "Care")
        case .search:
            return a11y.copy("Search", plain: "Find Care")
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
