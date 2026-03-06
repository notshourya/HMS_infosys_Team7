//
//  PatientPrescriptionsView.swift
//  HMS
//
//  Hospital Management System — Patient Prescriptions View
//

import SwiftUI

struct PatientPrescriptionsView: View {
    @EnvironmentObject var dataStore: HMSDataStore

    @State private var selectedFilter: PrescriptionFilter = .all
    @State private var selectedPrescription: HMSPrescription?

    private let accentColor: Color = .blue
    var embedded: Bool = false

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

    var body: some View {
        Group {
            if embedded {
                bodyContent
            } else {
                NavigationStack {
                    ScrollView {
                        bodyContent
                            .padding(.top, 10)
                    }
                    .background(Color(.systemGroupedBackground).ignoresSafeArea())
                    .navigationTitle("Prescriptions")
                }
            }
        }
        .sheet(item: $selectedPrescription) { rx in
            PatientPrescriptionDetailSheet(prescription: rx)
        }
    }

    private var bodyContent: some View {
        VStack(spacing: 16) {
            // MARK: - Filters
            Picker("Filter", selection: $selectedFilter.animation(.spring(response: 0.3))) {
                ForEach(PrescriptionFilter.allCases, id: \.self) { filter in
                    Text(filter.rawValue).tag(filter)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 20)
            .animateOnAppear(delay: 0)

            // MARK: - Prescriptions List
            if filteredPrescriptions.isEmpty {
                EmptyStateView(
                    icon: "doc.text",
                    title: "No Prescriptions",
                    message: "Your prescriptions from doctor visits will appear here."
                )
                .padding(.top, 30)
            } else {
                LazyVStack(spacing: 12) {
                    ForEach(Array(filteredPrescriptions.enumerated()), id: \.element.id) { index, rx in
                        prescriptionCard(rx)
                            .animateOnAppear(delay: 0.05 + Double(index) * 0.05)
                            .onTapGesture { selectedPrescription = rx }
                    }
                }
            }

            if !embedded {
                Spacer(minLength: 40)
            }
        }
    }

    @ViewBuilder
    private func prescriptionCard(_ rx: HMSPrescription) -> some View {
        let doctor = dataStore.doctor(for: rx.doctorId)
        let dept = doctor.flatMap { dataStore.department(for: $0.departmentId) }

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill((rx.status == .active ? Color.teal : Color.gray).opacity(0.15))
                        .frame(width: 52, height: 52)
                    Image(systemName: "doc.text.fill")
                        .font(.title3)
                        .foregroundStyle(rx.status == .active ? Color.teal.gradient : Color.gray.gradient)
                }
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Dr. \(doctor?.name ?? "Unknown")")
                        .font(.headline)
                    if let dept {
                        Text(dept.name)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                Text(rx.status.rawValue.capitalized)
                    .font(.caption.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .foregroundStyle(rx.status == .active ? .green : .red)
                    .background(Capsule().fill((rx.status == .active ? Color.green : Color.red).opacity(0.15)))
            }

            Divider().opacity(0.4)

            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "calendar")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(rx.createdAt.relativeDateString)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if rx.status == .active {
                    HStack(spacing: 6) {
                        Image(systemName: "clock")
                            .font(.caption)
                            .foregroundStyle(.orange)
                        Text("Valid \(rx.validUntil.mediumDateString)")
                            .font(.subheadline)
                            .foregroundStyle(.orange)
                    }
                }

                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .glassCard()
        .padding(.horizontal, 20)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Prescription from Dr. \(doctor?.name ?? "Unknown"), \(rx.createdAt.relativeDateString), status: \(rx.status.rawValue.capitalized)")
    }
}

// MARK: - Prescription Detail Sheet

struct PatientPrescriptionDetailSheet: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var pdfExportService: PDFExportService
    @Environment(\.dismiss) private var dismiss

    let prescription: HMSPrescription

    @State private var showVersionHistory = false
    @State private var showPurchaseSheet = false
    @State private var showFollowUpBooking = false
    @State private var prescriptionItems: [PrescriptionItemDisplay] = []
    @State private var doctorNotes: String = ""

    /// Whether doctor notes mention a follow-up
    private var suggestsFollowUp: Bool {
        let lower = doctorNotes.lowercased()
        return lower.contains("follow up") || lower.contains("follow-up") || lower.contains("followup")
    }

    private let accentColor: Color = .blue

    /// Display model for prescription medication items
    struct PrescriptionItemDisplay: Identifiable {
        let id = UUID()
        let type: String // "medication" or "lab_test"
        let name: String
        let dosage: String?
        let frequency: String?
        let durationDays: Int?
        let totalQuantity: Int?
        let instructions: String?
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    let doctor = dataStore.doctor(for: prescription.doctorId)

                    // Doctor Info
                    HStack(spacing: 14) {
                        ProfileAvatarView(
                            initials: doctor?.initials ?? "?",
                            size: 56,
                            color: .teal
                        )
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Dr. \(doctor?.name ?? "Unknown")")
                                .font(.title3.bold())
                            Text(doctor?.designation ?? "")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .glassCard()
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0)

                    // Prescription Details
                    VStack(alignment: .leading, spacing: 4) {
                        SectionHeader(title: "Details", icon: "info.circle.fill")
                            .padding(.horizontal, 20)

                        VStack(spacing: 0) {
                            detailRow(icon: "calendar", label: "Date", value: prescription.createdAt.mediumDateString)
                            Divider().padding(.leading, 52)
                            detailRow(icon: "clock.badge.checkmark", label: "Valid Until", value: prescription.validUntil.mediumDateString)
                            Divider().padding(.leading, 52)
                            detailRow(icon: "flag.fill", label: "Status", value: prescription.status.rawValue.capitalized)
                            Divider().padding(.leading, 52)
                            detailRow(icon: "doc.badge.gearshape", label: "Version", value: "v\(prescription.version)")
                        }
                        .glassCard()
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.1)

                    // MARK: - Medication Items Section
                    if !prescriptionItems.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader(title: "Medications (\(prescriptionItems.filter { $0.type == "medication" }.count))", icon: "pills.fill")
                                .padding(.horizontal, 20)

                            ForEach(prescriptionItems.filter { $0.type == "medication" }) { item in
                                medicationItemCard(item)
                            }

                            let labItems = prescriptionItems.filter { $0.type == "lab_test" }
                            if !labItems.isEmpty {
                                SectionHeader(title: "Lab Tests (\(labItems.count))", icon: "testtube.2")
                                    .padding(.horizontal, 20)
                                    .padding(.top, 8)

                                ForEach(labItems) { item in
                                    labTestItemCard(item)
                                }
                            }
                        }
                        .animateOnAppear(delay: 0.15)
                    }

                    // MARK: - Doctor Notes (Vision OCR)
                    doctorNotesSection
                        .animateOnAppear(delay: 0.2)

                    // AI Summary placeholder
                    VStack(alignment: .leading, spacing: 4) {
                        SectionHeader(title: "AI Summary", icon: "sparkles")
                            .padding(.horizontal, 20)

                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Image(systemName: "sparkles")
                                    .foregroundStyle(.purple.gradient)
                                    .accessibilityHidden(true)
                                Text("On-Device Summary")
                                    .font(.subheadline.bold())
                            }
                            Text("AI-generated summaries will appear here once prescription data is decrypted. Summaries are generated on-device using Apple Foundation Models and never leave your device.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .glassCard()
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.25)

                    // Actions
                    if prescription.status == .active {
                        VStack(spacing: 12) {
                            // Follow-Up Booking (if notes suggest follow-up)
                            if suggestsFollowUp {
                                Button {
                                    showFollowUpBooking = true
                                } label: {
                                    HStack {
                                        Image(systemName: "arrow.uturn.backward.circle.fill")
                                        Text("Book Follow-Up")
                                            .font(.headline.weight(.semibold))
                                    }
                                    .frame(maxWidth: .infinity)
                                }
                                .controlSize(.large)
                                .buttonStyle(.glassProminent)
                                .tint(Color.purple.gradient)
                            }

                            Button {
                                showPurchaseSheet = true
                            } label: {
                                HStack {
                                    Image(systemName: "cart.fill")
                                    Text("Purchase Medication")
                                        .font(.headline.weight(.semibold))
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .controlSize(.large)
                            .buttonStyle(.glassProminent)
                            .tint(Color.blue.gradient)

                            Button {
                                Task {
                                    let doctor = dataStore.doctor(for: prescription.doctorId)
                                    let dept = doctor.flatMap { dataStore.department(for: $0.departmentId) }
                                    if let url = await pdfExportService.generatePrescriptionPDF(
                                        prescription: prescription,
                                        patient: dataStore.currentPatient,
                                        doctor: doctor,
                                        department: dept,
                                        medicationOrders: dataStore.medicationOrders.filter { $0.prescriptionId == prescription.id },
                                        linkedLabTests: dataStore.labTests.filter { $0.prescriptionId == prescription.id }
                                    ) {
                                        dismiss()
                                        try? await Task.sleep(nanoseconds: 300_000_000)
                                        pdfExportService.sharePDF(url: url)
                                    }
                                }
                            } label: {
                                HStack {
                                    Image(systemName: "square.and.arrow.up")
                                    Text("Export as PDF")
                                        .font(.headline.weight(.semibold))
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .controlSize(.large)
                            .buttonStyle(.glass)
                        }
                        .padding(.horizontal, 20)
                        .animateOnAppear(delay: 0.25)
                    }

                    // Version History (always visible)
                    Button {
                        showVersionHistory = true
                    } label: {
                        HStack {
                            Image(systemName: "clock.arrow.circlepath")
                            Text("Version History")
                                .font(.headline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glass)
                    .tint(Color.purple.gradient)
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0.3)

                    Spacer(minLength: 40)
                }
                .padding(.top, 10)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Prescription")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showVersionHistory) {
                PrescriptionVersionHistoryView(prescription: prescription)
            }
            .sheet(isPresented: $showPurchaseSheet) {
                MedicationPurchaseView(prescription: prescription)
            }
            .sheet(isPresented: $showFollowUpBooking) {
                let doctor = dataStore.doctor(for: prescription.doctorId)
                let dept = doctor.flatMap { dataStore.department(for: $0.departmentId) }
                let parentApptId = dataStore.appointments.first(where: { $0.id == prescription.appointmentId })?.id
                AppointmentBookingView(
                    followUpDoctor: doctor,
                    followUpDepartment: dept,
                    followUpParentAppointmentId: parentApptId,
                    followUpReasonText: doctorNotes
                )
            }
            .task {
                loadPrescriptionItems()
            }
        }
    }

    // MARK: - Doctor Notes Section

    private var doctorNotesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Doctor Notes", icon: "note.text")
                .padding(.horizontal, 20)

            if doctorNotes.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "note.text")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text("No notes attached to this prescription.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .glassCard()
                .padding(.horizontal, 20)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "pencil.and.outline")
                            .foregroundStyle(.indigo)
                            .font(.caption)
                        Text("From Prescription")
                            .font(.caption2.bold())
                            .foregroundStyle(.secondary)
                    }

                    Text(doctorNotes)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .glassCard()
                .padding(.horizontal, 20)
            }
        }
    }

    // MARK: - Medication Item Card

    @ViewBuilder
    private func medicationItemCard(_ item: PrescriptionItemDisplay) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(Color.green.opacity(0.15))
                        .frame(width: 40, height: 40)
                    Image(systemName: "pill.fill")
                        .font(.body)
                        .foregroundStyle(.green.gradient)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .font(.headline)
                    Text(item.dosage ?? "--")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Text(item.totalQuantity != nil ? "\(item.totalQuantity!) units" : "--")
                    .font(.caption.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .foregroundStyle(.blue)
                    .background(Capsule().fill(Color.blue.opacity(0.15)))
            }

            // Frequency & Duration
            HStack(spacing: 16) {
                HStack(spacing: 4) {
                    Image(systemName: "clock")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(item.frequency ?? "--")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 4) {
                    Image(systemName: "calendar")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(item.durationDays != nil ? "\(item.durationDays!) days" : "--")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "info.circle.fill")
                    .font(.caption2)
                    .foregroundStyle(.orange)
                Text((item.instructions?.isEmpty == false) ? item.instructions! : "--")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.08)))
        }
        .glassCard()
        .padding(.horizontal, 20)
    }

    // MARK: - Lab Test Item Card

    @ViewBuilder
    private func labTestItemCard(_ item: PrescriptionItemDisplay) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color.purple.opacity(0.15))
                    .frame(width: 40, height: 40)
                Image(systemName: "testtube.2")
                    .font(.body)
                    .foregroundStyle(.purple.gradient)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(item.name)
                    .font(.headline)
                Text(item.instructions ?? "--")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .glassCard()
        .padding(.horizontal, 20)
    }

    @ViewBuilder
    private func detailRow(icon: String, label: String, value: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(accentColor.gradient)
                .frame(width: 28)
                .accessibilityHidden(true)
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.subheadline.bold())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    // MARK: - Load Items

    /// Loads prescription items from encryptedStructuredData JSON, with fallback to reminders/dataStore
    private func loadPrescriptionItems() {
        var items: [PrescriptionItemDisplay] = []
        var parsedMeds = false
        var parsedLabs = false

        // ── Primary source: encryptedStructuredData JSON ──
        if !prescription.encryptedStructuredData.isEmpty,
           let json = try? JSONSerialization.jsonObject(with: prescription.encryptedStructuredData) as? [String: Any] {

            // Medications from structured data
            if let medications = json["medications"] as? [[String: Any]], !medications.isEmpty {
                parsedMeds = true
                for med in medications {
                    items.append(PrescriptionItemDisplay(
                        type: "medication",
                        name: med["name"] as? String ?? "Unknown Medication",
                        dosage: med["dosage"] as? String,
                        frequency: med["frequency"] as? String,
                        durationDays: med["durationDays"] as? Int,
                        totalQuantity: med["quantity"] as? Int,
                        instructions: med["instructions"] as? String
                    ))
                }
            }

            // Lab tests from structured data
            if let labTests = json["labTests"] as? [[String: Any]], !labTests.isEmpty {
                parsedLabs = true
                for test in labTests {
                    items.append(PrescriptionItemDisplay(
                        type: "lab_test",
                        name: test["name"] as? String ?? "Unknown Test",
                        dosage: nil,
                        frequency: nil,
                        durationDays: nil,
                        totalQuantity: nil,
                        instructions: test["instructions"] as? String
                    ))
                }
            }

            // Doctor notes
            if let notes = json["doctorNotes"] as? String, !notes.isEmpty {
                doctorNotes = notes
            }
        }

        // ── Fallback: medication reminders (if no structured meds found) ──
        if !parsedMeds {
            let patientReminders = dataStore.medicationReminders.filter { $0.patientId == prescription.patientId }
            for reminder in patientReminders {
                items.append(PrescriptionItemDisplay(
                    type: "medication",
                    name: reminder.title,
                    dosage: nil,
                    frequency: reminder.recurrence.replacingOccurrences(of: "_", with: " ").capitalized,
                    durationDays: Calendar.current.dateComponents([.day], from: reminder.startDate, to: reminder.endDate).day,
                    totalQuantity: reminder.prescribedQuantity,
                    instructions: nil
                ))
            }
        }

        // ── Fallback: linked lab tests from dataStore (if no structured labs found) ──
        if !parsedLabs {
            let linkedTests = dataStore.labTests.filter { $0.prescriptionId == prescription.id }
            for test in linkedTests {
                items.append(PrescriptionItemDisplay(
                    type: "lab_test",
                    name: test.testName,
                    dosage: nil,
                    frequency: nil,
                    durationDays: nil,
                    totalQuantity: nil,
                    instructions: test.collectionType == .home ? "Home Collection" : "Lab Visit"
                ))
            }
        }

        prescriptionItems = items

        // Doctor notes fallback (if not already set from structured data)
        if doctorNotes.isEmpty {
            let doctor = dataStore.doctor(for: prescription.doctorId)
            if let doctor {
                doctorNotes = "Follow up as advised by Dr. \(doctor.name). Refer to the printed prescription for detailed clinical notes."
            }
        }
    }
}

#Preview {
    PatientPrescriptionsView()
        .environmentObject(HMSDataStore())
}
