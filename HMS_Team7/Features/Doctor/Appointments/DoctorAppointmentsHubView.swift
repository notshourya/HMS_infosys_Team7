//
//  DoctorAppointmentsHubView.swift
//  HMS
//
//  Hospital Management System — Doctor Appointments Hub
//  NavigationStack with toolbar links to Schedule & Follow-Ups
//

import SwiftUI

struct DoctorAppointmentsHubView: View {
    private let accentColor: Color = .teal

    var body: some View {
        NavigationStack {
            DoctorAppointmentsView(embedded: true)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        HStack(spacing: 16) {
                            NavigationLink {
                                DoctorScheduleView(embedded: true)
                            } label: {
                                Image(systemName: "calendar")
                                    .font(.body)
                                    .foregroundStyle(accentColor)
                            }
                            .accessibilityLabel("Schedule")

                            NavigationLink {
                                DoctorFollowUpsView(embedded: true)
                            } label: {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                    .font(.body)
                                    .foregroundStyle(accentColor)
                            }
                            .accessibilityLabel("Follow-Ups")
                        }
                    }
                }
        }
    }
}

#Preview {
    DoctorAppointmentsHubView()
        .environmentObject(AuthService())
        .environmentObject(HMSDataStore())
}

