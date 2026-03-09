//
//  DoctorPatientsView.swift
//  HMS
//
//  Hospital Management System — Doctor Patients List
//

import SwiftUI

struct DoctorPatientsView: View {
    @EnvironmentObject var dataStore: HMSDataStore

    @State private var searchText = ""
    @State private var hasAppeared = false

    private let accentColor: Color = .teal

    private var filteredPatients: [HMSPatient] {
        if searchText.isEmpty {
            return dataStore.patients
        }
        return dataStore.patients.filter {
            $0.fullName.localizedCaseInsensitiveContains(searchText)
        }
    }

    var embedded: Bool = false

    var body: some View {
        if embedded { innerContent } else { NavigationStack { innerContent } }
    }

    @ViewBuilder
    private var innerContent: some View {
            ScrollView {
                VStack(spacing: 16) {
                    if filteredPatients.isEmpty {
                        EmptyStateView(
                            icon: "person.2.slash",
                            title: "No Patients Found",
                            message: searchText.isEmpty ? "No patients assigned yet." : "No results for \"\(searchText)\"."
                        )
                        .padding(.top, 40)
                    } else {
                        LazyVStack(spacing: 10) {
                            ForEach(Array(filteredPatients.enumerated()), id: \.element.id) { index, patient in
                                NavigationLink(value: patient) {
                                    patientRow(patient)
                                }
                                .buttonStyle(.plain)
                                .animateOnAppear(delay: Double(index) * 0.04)
                            }
                        }
                        .padding(.horizontal, 20)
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
            .navigationTitle("Patients")
            .searchable(text: $searchText, prompt: "Search patients")
            .navigationDestination(for: HMSPatient.self) { patient in
                DoctorPatientRecordsView(patient: patient)
            }
    }

    @ViewBuilder
    private func patientRow(_ patient: HMSPatient) -> some View {
        HStack(spacing: 14) {
            ProfileAvatarView(initials: patient.initials, size: 48, color: .blue)

            VStack(alignment: .leading, spacing: 4) {
                Text(patient.fullName)
                    .font(.headline)

                HStack(spacing: 8) {
                    Label("\(patient.age)y", systemImage: "calendar")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let blood = patient.bloodType {
                        Label(blood, systemImage: "drop.fill")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(14)
        .glassCard()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(patient.fullName), age \(patient.age)\(patient.bloodType.map { ", blood type \($0)" } ?? "")")
    }
}

#Preview {
    DoctorPatientsView()
        .environmentObject(HMSDataStore())
}
