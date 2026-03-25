//
//  PrescriptionVersionHistoryView.swift
//  HMS
//
//  Hospital Management System — Prescription Versioning (Section 4.6)
//
//  Shows full version history of a prescription chain, diffs between
//  versions, and allows doctor to create amendments (new version).
//

import SwiftUI

// MARK: - Version History View

struct PrescriptionVersionHistoryView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService
    @Environment(\.dismiss) private var dismiss

    let prescription: HMSPrescription

    @State private var showAmendSheet = false

    private let accentColor: Color = .teal

    /// All versions in the chain (root → latest)
    private var versionChain: [HMSPrescription] {
        var chain: [HMSPrescription] = []
        var rootId = prescription.id

        // Walk up to root
        var current: HMSPrescription? = prescription
        while let parentId = current?.parentPrescriptionId,
              let parent = dataStore.prescriptions.first(where: { $0.id == parentId }) {
            current = parent
            rootId = parent.id
        }

        // Walk down from root
        func findChildren(of parentId: UUID) {
            if let p = dataStore.prescriptions.first(where: { $0.id == parentId }) {
                chain.append(p)
                if let child = dataStore.prescriptions.first(where: { $0.parentPrescriptionId == parentId }) {
                    findChildren(of: child.id)
                }
            }
        }
        findChildren(of: rootId)

        return chain
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // Patient info
                    if let patient = dataStore.patient(for: prescription.patientId) {
                        HStack(spacing: 14) {
                            ProfileAvatarView(initials: patient.initials, size: 48, color: .blue)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(patient.fullName)
                                    .font(.headline)
                                Text("\(versionChain.count) version\(versionChain.count == 1 ? "" : "s") in chain")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(16)
                        .glassCard()
                        .padding(.horizontal, 20)
                        .animateOnAppear(delay: 0)
                    }

                    // Prescription Details
                    let latest = versionChain.last ?? prescription
                    prescriptionDetailSection(for: latest)
                        .animateOnAppear(delay: 0.05)

                    // Version timeline
                    VStack(alignment: .leading, spacing: 0) {
                        SectionHeader(title: "Version History", icon: "clock.arrow.circlepath")
                            .padding(.horizontal, 20)
                            .padding(.bottom, 12)

                        ForEach(Array(versionChain.enumerated()), id: \.element.id) { index, version in
                            versionRow(version, index: index, isLatest: index == versionChain.count - 1)
                                .animateOnAppear(delay: 0.05 + Double(index) * 0.06)
                        }
                    }

                    // Diff view (if multiple versions)
                    if versionChain.count >= 2 {
                        let latest = versionChain.last!
                        let previous = versionChain[versionChain.count - 2]
                        diffSection(previous: previous, current: latest)
                            .animateOnAppear(delay: 0.2)
                    }

                    // Amend button (doctor only)
                    if prescription.status == .active {
                        Button {
                            showAmendSheet = true
                        } label: {
                            HStack {
                                Image(systemName: "doc.badge.arrow.up.fill")
                                Text("Create Amendment (v\(prescription.version + 1))")
                                    .font(.headline.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .controlSize(.large)
                        .buttonStyle(.glassProminent)
                        .tint(Color.orange.gradient)
                        .padding(.horizontal, 20)
                        .animateOnAppear(delay: 0.25)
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
            .navigationTitle("Version History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showAmendSheet) {
                if let patient = dataStore.patient(for: prescription.patientId) {
                    PrescriptionUploadView(
                        patient: patient,
                        parentPrescription: versionChain.last ?? prescription
                    )
                }
            }
        }
    }

    // MARK: - Prescription Detail Section

    @ViewBuilder
    private func prescriptionDetailSection(for rx: HMSPrescription) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Prescription Details", icon: "doc.text.fill")
                .padding(.horizontal, 20)

            // Diagnosis & Notes
            if let diagnosis = rx.diagnosis, !diagnosis.isEmpty {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "stethoscope")
                        .foregroundStyle(accentColor.gradient)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Diagnosis")
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                        Text(diagnosis)
                            .font(.subheadline)
                    }
                    Spacer()
                }
                .padding(14)
                .glassCard()
                .padding(.horizontal, 20)
            }

            if let notes = rx.doctorNotes, !notes.isEmpty {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "text.quote")
                        .foregroundStyle(Color.purple.gradient)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Doctor Notes")
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                        Text(notes)
                            .font(.subheadline)
                    }
                    Spacer()
                }
                .padding(14)
                .glassCard()
                .padding(.horizontal, 20)
            }

            // Medications
            if !rx.medications.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Image(systemName: "pills.fill")
                            .foregroundStyle(accentColor.gradient)
                        Text("Medications")
                            .font(.subheadline.bold())
                        Spacer()
                        Text("\(rx.medications.count)")
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)

                    Divider().padding(.leading, 14)

                    ForEach(Array(rx.medications.enumerated()), id: \.element.id) { idx, med in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(med.medicationName)
                                        .font(.subheadline.bold())
                                    Text("\(med.dosage) · \(med.frequency)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    if let days = med.durationDays {
                                        Text("\(days) days\(med.totalQuantity.map { " · \($0) units" } ?? "")")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    if let instr = med.instructions, !instr.isEmpty {
                                        Text(instr)
                                            .font(.caption)
                                            .foregroundStyle(.orange)
                                            .padding(.top, 2)
                                    }
                                }
                                Spacer()
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)

                        if idx < rx.medications.count - 1 {
                            Divider().padding(.leading, 14)
                        }
                    }
                }
                .glassCard()
                .padding(.horizontal, 20)
            }

            // Lab Tests
            if !rx.labTests.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Image(systemName: "testtube.2")
                            .foregroundStyle(Color.purple.gradient)
                        Text("Ordered Lab Tests")
                            .font(.subheadline.bold())
                        Spacer()
                        Text("\(rx.labTests.count)")
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)

                    Divider().padding(.leading, 14)

                    ForEach(Array(rx.labTests.enumerated()) as [(offset: Int, element: PrescriptionLabTest)], id: \.element.id) { idx, test in
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(test.testName)
                                    .font(.subheadline.bold())
                                if let instr = test.instructions, !instr.isEmpty {
                                    Text(instr)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)

                        if idx < rx.labTests.count - 1 {
                            Divider().padding(.leading, 14)
                        }
                    }
                }
                .glassCard()
                .padding(.horizontal, 20)
            }

            if rx.medications.isEmpty && rx.labTests.isEmpty && rx.diagnosis == nil && rx.doctorNotes == nil {
                HStack(spacing: 10) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .foregroundStyle(.secondary)
                    Text("No structured details available for this version.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(14)
                .glassCard()
                .padding(.horizontal, 20)
            }
        }
    }

    // MARK: - Version Row

    @ViewBuilder
    private func versionRow(_ version: HMSPrescription, index: Int, isLatest: Bool) -> some View {
        HStack(alignment: .top, spacing: 14) {
            // Timeline indicator
            VStack(spacing: 0) {
                Circle()
                    .fill(isLatest ? accentColor.gradient : Color.gray.gradient)
                    .frame(width: 12, height: 12)
                if !isLatest {
                    Rectangle()
                        .fill(.quaternary)
                        .frame(width: 2)
                        .frame(minHeight: 60)
                }
            }
            .frame(width: 12)

            // Version card
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("v\(version.version)")
                        .font(.headline.bold())
                    statusBadge(version.status)
                    Spacer()
                    Text(version.createdAt.relativeDateString)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let doctor = dataStore.doctor(for: version.doctorId) {
                    HStack(spacing: 6) {
                        Image(systemName: "stethoscope")
                            .font(.caption2)
                        Text("Dr. \(doctor.name)")
                            .font(.caption)
                    }
                    .foregroundStyle(.secondary)
                }

                HStack(spacing: 12) {
                    HStack(spacing: 4) {
                        Image(systemName: "calendar.badge.clock")
                            .font(.caption2)
                        Text("Valid until \(version.validUntil.mediumDateString)")
                            .font(.caption)
                    }
                    .foregroundStyle(version.status == .expired ? .red : .secondary)
                }
            }
            .padding(14)
            .glassCard()
        }
        .padding(.horizontal, 20)
    }

    // MARK: - Diff Section

    @ViewBuilder
    private func diffSection(previous: HMSPrescription, current: HMSPrescription) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Changes (v\(previous.version) → v\(current.version))", icon: "arrow.left.arrow.right")
                .padding(.horizontal, 20)

            // Validity change
            if previous.validUntil != current.validUntil {
                diffRow(
                    icon: "calendar",
                    label: "Validity",
                    from: previous.validUntil.mediumDateString,
                    to: current.validUntil.mediumDateString,
                    color: .blue
                )
            }

            // Status change
            if previous.status != current.status {
                diffRow(
                    icon: "flag.fill",
                    label: "Status",
                    from: previous.status.rawValue.capitalized,
                    to: current.status.rawValue.capitalized,
                    color: .orange
                )
            }

            // Note about encrypted data diff
            HStack(spacing: 10) {
                Image(systemName: "lock.fill")
                    .foregroundStyle(.green)
                Text("Medication details are E2EE encrypted. Detailed diff is only visible on-device after decryption.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(14)
            .glassCard()
            .padding(.horizontal, 20)
        }
    }

    @ViewBuilder
    private func diffRow(icon: String, label: String, from: String, to: String, color: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(color.gradient)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 4) {
                Text(label)
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Text(from)
                        .font(.caption)
                        .strikethrough()
                        .foregroundStyle(.red)
                    Image(systemName: "arrow.right")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(to)
                        .font(.caption.bold())
                        .foregroundStyle(.green)
                }
            }
            Spacer()
        }
        .padding(14)
        .glassCard()
        .padding(.horizontal, 20)
    }

    // MARK: - Status Badge

    @ViewBuilder
    private func statusBadge(_ status: PrescriptionStatus) -> some View {
        Text(status.rawValue.capitalized)
            .font(.caption2.bold())
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(statusColor(status))
            .background(Capsule().fill(statusColor(status).opacity(0.15)))
    }

    private func statusColor(_ status: PrescriptionStatus) -> Color {
        switch status {
        case .active: .green
        case .superseded: .orange
        case .expired: .red
        }
    }
}
