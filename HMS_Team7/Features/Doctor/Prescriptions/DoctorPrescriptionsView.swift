//
//  DoctorPrescriptionsView.swift
//  HMS
//
//  Hospital Management System — Doctor Prescriptions Management
//

import SwiftUI

struct DoctorPrescriptionsView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService

    @State private var selectedFilter: PrescriptionFilter = .all
    @State private var showNewPrescription = false
    @State private var selectedPrescription: HMSPrescription?

    private let accentColor: Color = .teal

    enum PrescriptionFilter: String, CaseIterable {
        case all = "All"
        case active = "Active"
        case expired = "Expired"
    }

    private var filteredPrescriptions: [HMSPrescription] {
        let all = dataStore.prescriptions.sorted { $0.createdAt > $1.createdAt }
        switch selectedFilter {
        case .all: return all
        case .active: return all.filter { $0.status == .active }
        case .expired: return all.filter { $0.status == .expired }
        }
    }

    var embedded: Bool = false

    var body: some View {
        if embedded { innerContent } else { NavigationStack { innerContent } }
    }

    @ViewBuilder
    private var innerContent: some View {
            ScrollView {
                VStack(spacing: 20) {
                    // MARK: - Stats
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            DashboardStatPill(icon: "doc.text.fill", label: "Total", value: "\(dataStore.prescriptions.count)", color: .teal)
                            DashboardStatPill(icon: "checkmark.circle.fill", label: "Active", value: "\(dataStore.activePrescriptions.count)", color: .green)
                            DashboardStatPill(icon: "clock.badge.xmark", label: "Expired", value: "\(dataStore.prescriptions.filter { $0.status == .expired }.count)", color: .red)
                        }
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0)

                    // MARK: - Filters
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(PrescriptionFilter.allCases, id: \.self) { filter in
                                Button {
                                    withAnimation(.spring(response: 0.3)) { selectedFilter = filter }
                                } label: {
                                    Text(filter.rawValue)
                                        .font(.caption.bold())
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .foregroundStyle(selectedFilter == filter ? .white : .primary)
                                        .background {
                                            if selectedFilter == filter {
                                                Capsule().glassEffect(.clear.tint(accentColor), in: .capsule)
                                            } else {
                                                Capsule().glassEffect(in: .capsule)
                                            }
                                        }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.05)

                    // MARK: - Prescription List
                    if filteredPrescriptions.isEmpty {
                        EmptyStateView(
                            icon: "doc.text",
                            title: "No Prescriptions",
                            message: "You haven't written any \(selectedFilter.rawValue.lowercased()) prescriptions yet.",
                            actionTitle: "Write Prescription"
                        ) {
                            showNewPrescription = true
                        }
                        .padding(.top, 30)
                    } else {
                        LazyVStack(spacing: 12) {
                            ForEach(Array(filteredPrescriptions.enumerated()), id: \.element.id) { index, rx in
                                prescriptionCard(rx)
                                    .animateOnAppear(delay: 0.1 + Double(index) * 0.05)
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
            .navigationTitle("Prescriptions")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showNewPrescription = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                            .foregroundStyle(accentColor.gradient)
                    }
                }
            }
            .sheet(isPresented: $showNewPrescription) {
                NewPrescriptionSheet()
            }
            .sheet(item: $selectedPrescription) { rx in
                PrescriptionVersionHistoryView(prescription: rx)
            }
    }

    @ViewBuilder
    private func prescriptionCard(_ rx: HMSPrescription) -> some View {
        let patient = dataStore.patient(for: rx.patientId)

        HStack(spacing: 14) {
            VStack(spacing: 4) {
                Image(systemName: "doc.text.fill")
                    .font(.title2)
                    .foregroundStyle(rx.status == .active ? accentColor.gradient : Color.gray.gradient)
                if rx.version > 1 {
                    Text("v\(rx.version)")
                        .font(.caption2.bold())
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 44)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(patient?.fullName ?? "Patient")
                    .font(.headline)
                Text("Written \(rx.createdAt.relativeDateString)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 4) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.caption2)
                        .accessibilityHidden(true)
                    Text("Valid until \(rx.validUntil.mediumDateString)")
                        .font(.caption)
                }
                .foregroundStyle(rx.status == .expired ? .red : .secondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 4) {
                statusBadge(rx.status)
                if rx.version > 1 {
                    Text("v\(rx.version)")
                        .font(.caption2)
                        .foregroundStyle(.purple)
                }
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(16)
        .glassCard()
        .contentShape(.rect)
        .onTapGesture {
            selectedPrescription = rx
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Prescription for \(patient?.fullName ?? "Patient"), \(rx.createdAt.relativeDateString), valid until \(rx.validUntil.mediumDateString), status: \(rx.status.rawValue.capitalized)")
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private func statusBadge(_ status: PrescriptionStatus) -> some View {
        Text(status.rawValue.capitalized)
            .font(.caption2.bold())
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(statusColor(status))
            .background(
                Capsule().fill(statusColor(status).opacity(0.15))
            )
    }

    private func statusColor(_ status: PrescriptionStatus) -> Color {
        switch status {
        case .active: .green
        case .superseded: .orange
        case .expired: .red
        }
    }
}

// MARK: - New Prescription Sheet

struct NewPrescriptionSheet: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @Environment(\.dismiss) private var dismiss

    /// When set, skips the patient picker and goes straight to upload method.
    var preselectedPatient: HMSPatient? = nil

    @State private var selectedPatient: HMSPatient?
    @State private var showScanner = false
    @State private var showDigitalForm = false

    private let accentColor: Color = .teal

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    // Step 1: Select Patient (hidden when patient is pre-selected)
                    if preselectedPatient == nil {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader(title: "Select Patient", icon: "person.fill")
                                .padding(.horizontal, 20)

                            ForEach(dataStore.patients) { patient in
                                Button {
                                    withAnimation(.spring(response: 0.3)) {
                                        selectedPatient = patient
                                    }
                                } label: {
                                    HStack(spacing: 12) {
                                        ProfileAvatarView(initials: patient.initials, size: 40, color: .blue)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(patient.fullName)
                                                .font(.subheadline.bold())
                                            Text("\(patient.age)y • \(patient.gender)")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        if selectedPatient?.id == patient.id {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundStyle(accentColor.gradient)
                                                .accessibilityHidden(true)
                                        }
                                    }
                                    .foregroundStyle(.primary)
                                }
                                .padding(12)
                                .glassCard()
                                .padding(.horizontal, 20)
                            }
                        }
                        .animateOnAppear(delay: 0)
                    } // end if preselectedPatient == nil

                    // Step 2: Upload Method
                    if selectedPatient != nil {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader(title: "Upload Method", icon: "doc.viewfinder")
                                .padding(.horizontal, 20)

                            Button {
                                showScanner = true
                            } label: {
                                HStack(spacing: 14) {
                                    Image(systemName: "camera.viewfinder")
                                        .font(.title2)
                                        .foregroundStyle(accentColor.gradient)
                                        .frame(width: 44)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Scan Prescription")
                                            .font(.headline)
                                        Text("Use camera to scan and auto-extract data via OCR")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }
                                .foregroundStyle(.primary)
                                .padding(16)
                                .glassCard()
                                .padding(.horizontal, 20)
                            }

                            Button {
                                showDigitalForm = true
                            } label: {
                                HStack(spacing: 14) {
                                    Image(systemName: "rectangle.and.pencil.and.ellipsis")
                                        .font(.title2)
                                        .foregroundStyle(.blue.gradient)
                                        .frame(width: 44)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Digital Form")
                                            .font(.headline)
                                        Text("Fill in prescription details manually")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }
                                .foregroundStyle(.primary)
                                .padding(16)
                                .glassCard()
                                .padding(.horizontal, 20)
                            }
                        }
                        .animateOnAppear(delay: 0.1)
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
            .navigationTitle(preselectedPatient != nil ? "New Prescription" : "New Prescription")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(.red)
                }
            }
            .onAppear {
                if let preset = preselectedPatient {
                    selectedPatient = preset
                }
            }
            .sheet(isPresented: $showScanner) {
                if let patient = selectedPatient {
                    PrescriptionUploadView(patient: patient, initialMethod: .scan)
                }
            }
            .sheet(isPresented: $showDigitalForm) {
                if let patient = selectedPatient {
                    PrescriptionUploadView(patient: patient, initialMethod: .digital)
                }
            }
        }
    }
}

#Preview {
    DoctorPrescriptionsView()
        .environmentObject(HMSDataStore())
        .environmentObject(AuthService())
}
