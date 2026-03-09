//
//  DoctorSearchView.swift
//  HMS
//
//  Hospital Management System — Doctor Universal Search
//  iOS 26 Search Tab Role — searches patients, appointments, prescriptions, lab tests
//

import SwiftUI

struct DoctorSearchView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService

    @State private var searchText = ""
    @State private var selectedPatient: HMSPatient?
    @State private var selectedAppointment: HMSAppointment?

    private let accentColor: Color = .teal

    private var q: String { searchText.trimmingCharacters(in: .whitespaces).lowercased() }

    // MARK: - Filtered Results

    private var matchingPatients: [HMSPatient] {
        guard !q.isEmpty else { return [] }
        return dataStore.patients.filter {
            $0.fullName.lowercased().contains(q) ||
            ($0.bloodType?.lowercased().contains(q) == true) ||
            $0.gender.lowercased().contains(q)
        }
    }

    private var matchingAppointments: [HMSAppointment] {
        guard !q.isEmpty else { return [] }
        return dataStore.appointments.filter { appt in
            let patient = dataStore.patient(for: appt.patientId)
            return patient?.fullName.lowercased().contains(q) == true ||
                   appt.status.rawValue.lowercased().contains(q) ||
                   (appt.reasonText?.lowercased().contains(q) == true)
        }
    }

    private var matchingPrescriptions: [HMSPrescription] {
        guard !q.isEmpty else { return [] }
        return dataStore.prescriptions.filter { rx in
            let patient = dataStore.patient(for: rx.patientId)
            return patient?.fullName.lowercased().contains(q) == true ||
                   rx.status.rawValue.lowercased().contains(q)
        }
    }

    private var matchingLabTests: [HMSLabTest] {
        guard !q.isEmpty else { return [] }
        return dataStore.labTests.filter { test in
            guard test.sendToDoctor else { return false }
            let patient = dataStore.patient(for: test.patientId)
            return test.testName.lowercased().contains(q) ||
                   patient?.fullName.lowercased().contains(q) == true ||
                   test.status.rawValue.lowercased().contains(q)
        }
    }

    private var hasResults: Bool {
        !matchingPatients.isEmpty || !matchingAppointments.isEmpty ||
        !matchingPrescriptions.isEmpty || !matchingLabTests.isEmpty
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if q.isEmpty {
                        emptySearchState
                    } else if !hasResults {
                        noResultsState
                    } else {
                        searchResults
                    }
                    Spacer(minLength: 40)
                }
                .padding(.top, 10)
            }
            .background {
                RadialGradient(
                    colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                    center: .top, startRadius: 10, endRadius: 1000
                )
                .ignoresSafeArea()
            }
            .navigationTitle("Search")
            .searchable(text: $searchText, prompt: "Patients, appointments, prescriptions...")
            .navigationDestination(for: HMSPatient.self) { patient in
                DoctorPatientRecordsView(patient: patient)
            }
        }
        .sheet(item: $selectedAppointment) { appt in
            DoctorAppointmentDetailSheet(appointment: appt)
        }
    }

    // MARK: - Empty / No-Results States

    private var emptySearchState: some View {
        VStack(spacing: 16) {
            Spacer(minLength: 60)
            Image(systemName: "magnifyingglass")
                .font(.system(size: 48))
                .foregroundStyle(.tertiary)
            Text("Search your practice")
                .font(.headline)
                .foregroundStyle(.secondary)
            Text("Find patients, appointments, prescriptions, and lab tests")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            Spacer(minLength: 60)
        }
        .frame(maxWidth: .infinity)
    }

    private var noResultsState: some View {
        VStack(spacing: 16) {
            Spacer(minLength: 60)
            Image(systemName: "magnifyingglass")
                .font(.system(size: 48))
                .foregroundStyle(.tertiary)
            Text("No results for \"\(searchText)\"")
                .font(.headline)
                .foregroundStyle(.secondary)
            Text("Try a different search term")
                .font(.caption)
                .foregroundStyle(.tertiary)
            Spacer(minLength: 60)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Results

    private var searchResults: some View {
        VStack(alignment: .leading, spacing: 24) {

            // Patients
            if !matchingPatients.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(title: "Patients", icon: "person.2.fill")
                        .padding(.horizontal, 20)
                    ForEach(matchingPatients.prefix(5), id: \.id) { patient in
                        NavigationLink(value: patient) {
                            HStack(spacing: 14) {
                                ProfileAvatarView(initials: patient.initials, size: 44, color: .teal)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(patient.fullName)
                                        .font(.subheadline.bold())
                                    HStack(spacing: 6) {
                                        if let blood = patient.bloodType {
                                            Text(blood)
                                                .font(.caption)
                                                .foregroundStyle(.red)
                                        }
                                        Text("\(patient.age) yrs · \(patient.gender)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(14)
                            .glassCard()
                            .padding(.horizontal, 20)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .animateOnAppear(delay: 0)
            }

            // Appointments
            if !matchingAppointments.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(title: "Appointments", icon: "calendar.badge.clock")
                        .padding(.horizontal, 20)
                    ForEach(matchingAppointments.prefix(5), id: \.id) { appt in
                        let patient = dataStore.patient(for: appt.patientId)
                        Button { selectedAppointment = appt } label: {
                            HStack(spacing: 14) {
                                ZStack {
                                    Circle()
                                        .fill(Color.blue.opacity(0.15))
                                        .frame(width: 44, height: 44)
                                    Image(systemName: "calendar")
                                        .font(.body)
                                        .foregroundStyle(.blue.gradient)
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(patient?.fullName ?? "Patient")
                                        .font(.subheadline.bold())
                                    Text(appt.scheduledDate.mediumDateString)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    if let reason = appt.reasonText {
                                        Text(reason)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer()
                                Text(appt.status.displayName)
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .foregroundStyle(.blue)
                                    .background(Capsule().fill(Color.blue.opacity(0.15)))
                            }
                            .padding(14)
                            .glassCard()
                            .padding(.horizontal, 20)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .animateOnAppear(delay: 0.05)
            }

            // Prescriptions
            if !matchingPrescriptions.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(title: "Prescriptions", icon: "doc.text.fill")
                        .padding(.horizontal, 20)
                    ForEach(matchingPrescriptions.prefix(5), id: \.id) { rx in
                        let patient = dataStore.patient(for: rx.patientId)
                        HStack(spacing: 14) {
                            ZStack {
                                Circle()
                                    .fill(Color.teal.opacity(0.15))
                                    .frame(width: 44, height: 44)
                                Image(systemName: "doc.text.fill")
                                    .font(.body)
                                    .foregroundStyle(.teal.gradient)
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text(patient?.fullName ?? "Patient")
                                    .font(.subheadline.bold())
                                Text("Valid until \(rx.validUntil.mediumDateString)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(rx.status.rawValue.capitalized)
                                .font(.caption2.bold())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .foregroundStyle(.teal)
                                .background(Capsule().fill(Color.teal.opacity(0.15)))
                        }
                        .padding(14)
                        .glassCard()
                        .padding(.horizontal, 20)
                    }
                }
                .animateOnAppear(delay: 0.1)
            }

            // Lab Tests
            if !matchingLabTests.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(title: "Lab Tests", icon: "testtube.2")
                        .padding(.horizontal, 20)
                    ForEach(matchingLabTests.prefix(5), id: \.id) { test in
                        let patient = dataStore.patient(for: test.patientId)
                        HStack(spacing: 14) {
                            ZStack {
                                Circle()
                                    .fill(Color.purple.opacity(0.15))
                                    .frame(width: 44, height: 44)
                                Image(systemName: "testtube.2")
                                    .font(.body)
                                    .foregroundStyle(.purple.gradient)
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text(test.testName)
                                    .font(.subheadline.bold())
                                Text(patient?.fullName ?? "Patient")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(test.status.rawValue.replacingOccurrences(of: "_", with: " ").capitalized)
                                .font(.caption2.bold())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .foregroundStyle(.purple)
                                .background(Capsule().fill(Color.purple.opacity(0.15)))
                        }
                        .padding(14)
                        .glassCard()
                        .padding(.horizontal, 20)
                    }
                }
                .animateOnAppear(delay: 0.15)
            }
        }
    }
}

#Preview {
    DoctorSearchView()
        .environmentObject(HMSDataStore())
        .environmentObject(AuthService())
}
