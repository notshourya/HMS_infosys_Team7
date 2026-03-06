//
//  AdminUserManagementView.swift
//  HMS
//
//  Hospital Management System — Admin User/Patient Management
//

import SwiftUI

struct AdminUserManagementView: View {
    @EnvironmentObject var dataStore: HMSDataStore

    @State private var searchText = ""
    private let accentColor: Color = .red

    private var filteredPatients: [HMSPatient] {
        if searchText.isEmpty { return dataStore.patients }
        return dataStore.patients.filter {
            $0.name.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // Stats
                    HStack(spacing: 12) {
                        DashboardStatPill(icon: "person.2.fill", label: "Patients", value: "\(dataStore.patients.count)", color: .blue)
                        DashboardStatPill(icon: "calendar", label: "Appointments", value: "\(dataStore.appointments.count)", color: .orange)
                    }
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0)

                    // Patient list
                    LazyVStack(spacing: 12) {
                        ForEach(Array(filteredPatients.enumerated()), id: \.element.id) { index, patient in
                            patientCard(patient)
                                .animateOnAppear(delay: 0.1 + Double(index) * 0.04)
                        }
                    }
                    .padding(.horizontal, 20)

                    if filteredPatients.isEmpty {
                        EmptyStateView(
                            icon: "person.2",
                            title: "No Patients Found",
                            message: "No patients match your search query."
                        )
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
            .navigationTitle("User Management")
            .searchable(text: $searchText, prompt: "Search patients")
        }
    }

    @ViewBuilder
    private func patientCard(_ patient: HMSPatient) -> some View {
        let apptCount = dataStore.appointmentsForPatient(patient.id).count
        let rxCount = dataStore.prescriptionsForPatient(patient.id).count

        HStack(spacing: 14) {
            ProfileAvatarView(
                initials: String(patient.name.prefix(2)).uppercased(),
                size: 50,
                color: .blue
            )

            VStack(alignment: .leading, spacing: 4) {
                Text(patient.name)
                    .font(.headline)
                Text("ID: \(patient.id.uuidString.prefix(8))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    Label("\(patient.age)y", systemImage: "person.fill")
                    Label(patient.bloodType ?? "N/A", systemImage: "drop.fill")
                    Label(patient.gender, systemImage: patient.gender == "Male" ? "figure.stand" : "figure.stand.dress")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 4) {
                HStack(spacing: 4) {
                    Text("\(apptCount)")
                        .font(.caption.bold().monospacedDigit())
                    Image(systemName: "calendar")
                        .font(.caption2)
                }
                .foregroundStyle(.blue)
                HStack(spacing: 4) {
                    Text("\(rxCount)")
                        .font(.caption.bold().monospacedDigit())
                    Image(systemName: "doc.text.fill")
                        .font(.caption2)
                }
                .foregroundStyle(.teal)
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(14)
        .glassCard()
    }
}

#Preview {
    AdminUserManagementView()
        .environmentObject(HMSDataStore())
}
