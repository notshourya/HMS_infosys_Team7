//
//  DoctorPatientsHubView.swift
//  HMS
//
//  Hospital Management System — Doctor Patients Hub
//  NavigationStack with toolbar link to Prescriptions
//

import SwiftUI

struct DoctorPatientsHubView: View {
    private let accentColor: Color = .teal

    var body: some View {
        NavigationStack {
            DoctorPatientsView(embedded: true)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        NavigationLink {
                            DoctorPrescriptionsView(embedded: true)
                        } label: {
                            Image(systemName: "list.clipboard")
                                .font(.body)
                                .foregroundStyle(accentColor)
                        }
                        .accessibilityLabel("Prescriptions")
                    }
                }
        }
    }
}

#Preview {
    DoctorPatientsHubView()
        .environmentObject(AuthService())
        .environmentObject(HMSDataStore())
}

