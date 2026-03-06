//
//  DoctorContentView.swift
//  HMS
//
//  Hospital Management System — Doctor TabView Shell
//

import SwiftUI

struct DoctorContentView: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var dataStore: HMSDataStore

    @State private var selectedTab: DoctorTab = .dashboard

    enum DoctorTab: String {
        case dashboard, schedule, appointments, patients, prescriptions, followUps, settings

        var title: String {
            switch self {
            case .dashboard: "Dashboard"
            case .schedule: "Schedule"
            case .appointments: "Appointments"
            case .patients: "Patients"
            case .prescriptions: "Prescriptions"
            case .followUps: "Follow-Ups"
            case .settings: "Settings"
            }
        }

        var icon: String {
            switch self {
            case .dashboard: "stethoscope"
            case .schedule: "calendar.badge.clock"
            case .appointments: "list.clipboard.fill"
            case .patients: "person.2.fill"
            case .prescriptions: "doc.text.fill"
            case .followUps: "arrow.uturn.backward.circle.fill"
            case .settings: "gearshape.fill"
            }
        }
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab(DoctorTab.dashboard.title, systemImage: DoctorTab.dashboard.icon, value: .dashboard) {
                DoctorDashboardView()
            }

            Tab(DoctorTab.schedule.title, systemImage: DoctorTab.schedule.icon, value: .schedule) {
                DoctorScheduleView()
            }

            Tab(DoctorTab.appointments.title, systemImage: DoctorTab.appointments.icon, value: .appointments) {
                DoctorAppointmentsView()
            }

            Tab(DoctorTab.patients.title, systemImage: DoctorTab.patients.icon, value: .patients) {
                DoctorPatientsView()
            }

            Tab(DoctorTab.prescriptions.title, systemImage: DoctorTab.prescriptions.icon, value: .prescriptions) {
                DoctorPrescriptionsView()
            }

            Tab(DoctorTab.followUps.title, systemImage: DoctorTab.followUps.icon, value: .followUps) {
                DoctorFollowUpsView()
            }

            Tab(DoctorTab.settings.title, systemImage: DoctorTab.settings.icon, value: .settings) {
                DoctorSettingsView()
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tint(.teal)
    }
}

#Preview {
    DoctorContentView()
        .environmentObject(AuthService())
        .environmentObject(HMSDataStore())
}
