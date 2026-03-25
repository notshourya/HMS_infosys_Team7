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
        }
    }
}

#Preview {
    DoctorPatientsHubView()
        .environmentObject(AuthService())
        .environmentObject(HMSDataStore())
}

