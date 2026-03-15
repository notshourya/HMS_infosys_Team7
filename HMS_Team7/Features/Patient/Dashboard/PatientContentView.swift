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

    @StateObject private var notifService = NotificationService()
    @State private var selectedTab: PatientTab = .dashboard

    enum PatientTab: String, CaseIterable {
        case dashboard, appointments, health, search

        var title: String {
            switch self {
            case .dashboard: "Dashboard"
            case .appointments: "Appointments"
            case .health: "Health"
            case .search: "Search"
            }
        }

        var icon: String {
            switch self {
            case .dashboard: "heart.text.clipboard"
            case .appointments: "calendar.badge.clock"
            case .health: "cross.case.fill"
            case .search: "magnifyingglass"
            }
        }
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab(PatientTab.dashboard.title, systemImage: PatientTab.dashboard.icon, value: .dashboard) {
                PatientDashboardView()
            }

            Tab(PatientTab.appointments.title, systemImage: PatientTab.appointments.icon, value: .appointments) {
                PatientAppointmentsView()
            }

            Tab(PatientTab.health.title, systemImage: PatientTab.health.icon, value: .health) {
                PatientHealthView()
            }

            Tab(value: .search, role: .search) {
                PatientSearchView()
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tint(.blue)
        .environmentObject(notifService)
    }
}

#Preview {
    PatientContentView()
        .environmentObject(AuthService())
        .environmentObject(HMSDataStore())
}
