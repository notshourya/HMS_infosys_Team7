//
//  PatientPrescriptionsView.swift
//  HMS
//
//  Hospital Management System — Patient Prescriptions View
//

import SwiftUI
import QuickLook

struct PatientPrescriptionsView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService

    @State private var selectedFilter: PrescriptionFilter = .all
    @State private var selectedPrescription: HMSPrescription?

    private let accentColor: Color = .blue
    var embedded: Bool = false
    @Binding var externalFilter: PrescriptionFilter

    init(embedded: Bool = false, externalFilter: Binding<PrescriptionFilter> = .constant(.all)) {
        self.embedded = embedded
        self._externalFilter = externalFilter
    }

    enum PrescriptionFilter: String, CaseIterable {
        case all = "All"
        case active = "Active"
        case expired = "Expired"
    }

    private func statusColor(_ status: PrescriptionStatus) -> Color {
        switch status {
        case .active:     return .green
        case .expired:    return .red
        case .superseded: return .orange
        }
    }

    private var activeFilter: PrescriptionFilter {
        embedded ? externalFilter : selectedFilter
    }

    private var filteredPrescriptions: [HMSPrescription] {
        let all = dataStore.prescriptions.sorted { $0.createdAt > $1.createdAt }
        switch activeFilter {
        case .all: return all
        case .active: return all.filter { $0.status == .active }
        case .expired: return all.filter { $0.status == .expired }
        }
    }

    var body: some View {
        if embedded { innerContent } else { NavigationStack { innerContent } }
    }

    @ViewBuilder
    private var innerContent: some View {
        ScrollView {
            VStack(spacing: 20) {
                if !embedded {
                    // MARK: - Stats
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            DashboardStatPill(icon: "doc.text.fill", label: "Total", value: "\(dataStore.prescriptions.count)", color: .blue)
                            DashboardStatPill(icon: "checkmark.circle.fill", label: "Active", value: "\(dataStore.prescriptions.filter { $0.status == .active }.count)", color: .green)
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
                }

                // MARK: - Prescription List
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
            if !embedded {
                RadialGradient(
                    colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                    center: .top,
                    startRadius: 10,
                    endRadius: 1000
                )
                .ignoresSafeArea()
            }
        }
        .navigationTitle("Prescriptions")
        .refreshable {
            guard let token = auth.currentAccessToken,
                  let patientId = auth.currentUserId else { return }
            try? await dataStore.refreshPatientPrescriptionsAndLabData(
                accessToken: token, patientId: patientId
            )
        }
        .task {
            guard let token = auth.currentAccessToken,
                  let patientId = auth.currentUserId else { return }
            try? await dataStore.refreshPatientPrescriptionsAndLabData(
                accessToken: token, patientId: patientId
            )
        }
        .sheet(item: $selectedPrescription) { rx in
            PatientPrescriptionDetailSheet(prescription: rx)
        }
    }

    @ViewBuilder
    private func prescriptionCard(_ rx: HMSPrescription) -> some View {
        let doctor = dataStore.doctor(for: rx.doctorId)

        HStack(spacing: 14) {
            // LEFT: icon column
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

            // MIDDLE: info
            VStack(alignment: .leading, spacing: 4) {
                Text("Dr. \(doctor?.name ?? "Unknown")")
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
                if let diagnosis = rx.diagnosis, !diagnosis.isEmpty {
                    Text(diagnosis)
                        .font(.caption)
                        .foregroundStyle(.teal)
                        .lineLimit(1)
                }
            }

            Spacer()

            // RIGHT: status badge + chevron
            VStack(alignment: .trailing, spacing: 4) {
                Text(rx.status.rawValue.capitalized)
                    .font(.caption2.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .foregroundStyle(statusColor(rx.status))
                    .background(Capsule().fill(statusColor(rx.status).opacity(0.15)))
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(16)
        .glassCard()
        .contentShape(.rect)
        .onTapGesture { selectedPrescription = rx }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Prescription from Dr. \(doctor?.name ?? "Unknown"), \(rx.createdAt.relativeDateString), status: \(rx.status.rawValue.capitalized)")
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Prescription Detail Sheet

struct PatientPrescriptionDetailSheet: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var pdfExportService: PDFExportService
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var summaryService: SummaryService
    @Environment(\.dismiss) private var dismiss

    let prescription: HMSPrescription

    @State private var showPurchaseSheet = false
    @State private var showLabBooking = false
    @State private var showFollowUpBooking = false
    @State private var showScanViewer = false
    @State private var isTimelineExpanded = false

    @State private var scannedImage: UIImage? = nil
    @State private var scanPreviewURL: URL? = nil
    @State private var isLoadingScan = false
    @State private var scanError: String? = nil

    @State private var prescriptionItems: [PrescriptionItemDisplay] = []
    @State private var doctorNotes: String = ""

    @State private var aiSummary: GeneratedSummary? = nil
    @State private var isGeneratingSummary = false
    @State private var summaryError: String? = nil

    private let accentColor: Color = .blue

    private var suggestsFollowUp: Bool {
        let lower = doctorNotes.lowercased()
        return lower.contains("follow up") || lower.contains("follow-up") || lower.contains("followup")
    }

    struct PrescriptionItemDisplay: Identifiable {
        let id = UUID()
        let type: String
        let name: String
        let dosage: String?
        let frequency: String?
        let frequencyPerDay: Int?
        let durationDays: Int?
        let totalQuantity: Int?
        let instructions: String?
    }

    // MARK: - Version Chain

    private var versionChain: [HMSPrescription] {
        var chain: [HMSPrescription] = []
        var current: HMSPrescription? = prescription
        while let parentId = current?.parentPrescriptionId,
              let parent = dataStore.prescriptions.first(where: { $0.id == parentId }) {
            current = parent
        }
        let rootId = current?.id ?? prescription.id
        func walk(_ id: UUID) {
            if let p = dataStore.prescriptions.first(where: { $0.id == id }) {
                chain.append(p)
                if let child = dataStore.prescriptions.first(where: { $0.parentPrescriptionId == id }) {
                    walk(child.id)
                }
            }
        }
        walk(rootId)
        return chain
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    headerSection.animateOnAppear(delay: 0)

                    if let diagnosis = prescription.diagnosis, !diagnosis.isEmpty {
                        diagnosisSection(diagnosis).animateOnAppear(delay: 0.05)
                    }

                    if isGeneratingSummary || aiSummary != nil || summaryError != nil {
                        aiSummarySection.animateOnAppear(delay: 0.08)
                    }

                    let medItems = prescriptionItems.filter { $0.type == "medication" }
                    if !medItems.isEmpty {
                        medicationsSection(medItems).animateOnAppear(delay: 0.1)
                    }

                    let labItems = prescriptionItems.filter { $0.type == "lab_test" }
                    if !labItems.isEmpty {
                        labTestsSection(labItems).animateOnAppear(delay: 0.13)
                    }

                    if !doctorNotes.isEmpty {
                        doctorNotesSection.animateOnAppear(delay: 0.15)
                    }

                    treatmentTimelineSection.animateOnAppear(delay: 0.17)

                    originalDocumentLink.animateOnAppear(delay: 0.2)

                    Spacer(minLength: 40)
                }
                .padding(.top, 10)
            }
            .background {
                RadialGradient(
                    colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                    center: .top, startRadius: 10, endRadius: 900
                )
                .ignoresSafeArea()
            }
            .navigationTitle("Prescription")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        if prescription.status == .active && !prescription.medications.isEmpty {
                            Button { showPurchaseSheet = true } label: {
                                Label("Purchase Medications", systemImage: "cart.fill")
                            }
                        }
                        if prescription.status == .active && !prescription.labTests.isEmpty {
                            Button { showLabBooking = true } label: {
                                Label("Book Lab Tests", systemImage: "testtube.2")
                            }
                        }
                        if prescription.status == .active && suggestsFollowUp {
                            Button { showFollowUpBooking = true } label: {
                                Label("Book Follow-Up", systemImage: "arrow.uturn.backward.circle.fill")
                            }
                        }
                        Divider()
                        Button { Task { await exportPDF() } } label: {
                            Label("Export as PDF", systemImage: "square.and.arrow.up")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle").font(.body)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showPurchaseSheet) {
                MedicationPurchaseView(prescription: prescription)
            }
            .sheet(isPresented: $showLabBooking) {
                LabTestBookingView(prescription: prescription)
            }
            .sheet(isPresented: $showScanViewer) {
                if let img = scannedImage { PrescriptionScanViewerSheet(image: img) }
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
                await generateAISummary()
            }
            .quickLookPreview($scanPreviewURL)
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        let doctor = dataStore.doctor(for: prescription.doctorId)
        let dept = doctor.flatMap { dataStore.department(for: $0.departmentId) }
        return VStack(spacing: 0) {
            HStack(spacing: 14) {
                ProfileAvatarView(initials: doctor?.initials ?? "?", size: 48, color: .teal)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Dr. \(doctor?.name ?? "Unknown")")
                        .font(.headline)
                    if let dept {
                        Text(dept.name).font(.caption).foregroundStyle(.secondary)
                    } else if let desig = doctor?.designation, !desig.isEmpty {
                        Text(desig).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Text(prescription.status.rawValue.capitalized)
                    .font(.caption.bold())
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .foregroundStyle(statusColor(prescription.status))
                    .background(Capsule().fill(statusColor(prescription.status).opacity(0.15)))
            }
            .padding(16)

            Divider().opacity(0.4).padding(.horizontal, 16)

            HStack(spacing: 20) {
                metaItem(icon: "calendar", label: "Issued", value: prescription.createdAt.mediumDateString)
                Divider().frame(height: 28)
                metaItem(icon: "clock.badge.checkmark", label: "Valid Until",
                         value: prescription.validUntil.mediumDateString,
                         valueColor: prescription.status == .expired ? .red : .primary)
                if prescription.version > 1 {
                    Divider().frame(height: 28)
                    metaItem(icon: "doc.badge.gearshape", label: "Version", value: "v\(prescription.version)")
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
        .glassCard()
        .padding(.horizontal, 20)
    }

    @ViewBuilder
    private func metaItem(icon: String, label: String, value: String, valueColor: Color = .primary) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.caption2).foregroundStyle(accentColor)
                Text(label).font(.caption2).foregroundStyle(.secondary)
            }
            Text(value).font(.caption.bold()).foregroundStyle(valueColor)
        }
    }

    // MARK: - Diagnosis

    @ViewBuilder
    private func diagnosisSection(_ diagnosis: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Diagnosis", icon: "stethoscope").padding(.horizontal, 20)
            HStack(spacing: 12) {
                Image(systemName: "stethoscope").font(.title3)
                    .foregroundStyle(accentColor.gradient).frame(width: 32)
                Text(diagnosis).font(.subheadline)
                    .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16).glassCard().padding(.horizontal, 20)
        }
    }

    // MARK: - AI Summary

    private var aiSummarySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "AI Summary", icon: "sparkles").padding(.horizontal, 20)
            Group {
                if isGeneratingSummary {
                    HStack(spacing: 14) {
                        ProgressView().tint(.purple)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Generating summary…").font(.subheadline)
                            Text("On-device with Apple Intelligence · Private")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(16).glassCard().padding(.horizontal, 20)
                } else if let summary = aiSummary {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 6) {
                            Image(systemName: "sparkles").font(.caption).foregroundStyle(.purple)
                            Text("Apple Intelligence · On-device · Private")
                                .font(.caption2.bold()).foregroundStyle(.secondary)
                            Spacer()
                            Button {
                                aiSummary = nil
                                Task { await generateAISummary() }
                            } label: {
                                Image(systemName: "arrow.clockwise").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Text(summary.content).font(.subheadline)
                            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                        let flags = summary.highlights.filter { $0.status != .normal }
                        if !flags.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(flags) { h in
                                    HStack(alignment: .top, spacing: 8) {
                                        Image(systemName: h.status == .critical ? "exclamationmark.triangle.fill" : "exclamationmark.circle.fill")
                                            .font(.caption)
                                            .foregroundStyle(h.status == .critical ? .red : .orange)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(h.label).font(.caption.bold())
                                                .foregroundStyle(h.status == .critical ? .red : .orange)
                                            Text(h.value).font(.caption2).foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Color.orange.opacity(0.08)))
                        }
                    }
                    .padding(16).glassCard().padding(.horizontal, 20)
                } else if let err = summaryError {
                    HStack(spacing: 12) {
                        Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
                        Text(err).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Retry") { Task { await generateAISummary() } }
                            .font(.caption.bold()).foregroundStyle(.purple)
                    }
                    .padding(16).glassCard().padding(.horizontal, 20)
                }
            }
        }
    }

    // MARK: - Medications

    @ViewBuilder
    private func medicationsSection(_ items: [PrescriptionItemDisplay]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Medications (\(items.count))", icon: "pills.fill").padding(.horizontal, 20)
            ForEach(items) { medicationCard($0) }
        }
    }

    @ViewBuilder
    private func medicationCard(_ item: PrescriptionItemDisplay) -> some View {
        let times: [String] = {
            guard let freq = readableFrequency(item.frequency) else { return [] }
            let parts = freq.components(separatedBy: " · ")
            return parts.count > 1 ? parts : []
        }()
        let singleLabel: String? = {
            guard let freq = readableFrequency(item.frequency) else { return nil }
            return freq.components(separatedBy: " · ").count == 1 ? freq : nil
        }()

        VStack(spacing: 0) {
            // ── Row 1: Name + dosage + qty badge ──
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12).fill(Color.green.opacity(0.13))
                        .frame(width: 46, height: 46)
                    Image(systemName: "pill.fill").font(.title3).foregroundStyle(.green.gradient)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.name).font(.headline)
                    if let dosage = item.dosage, !dosage.isEmpty {
                        Text(dosage).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if let qty = item.totalQuantity {
                    VStack(spacing: 1) {
                        Text("\(qty)").font(.title3.bold()).foregroundStyle(.teal)
                        Text("units").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(16)

            Divider().padding(.horizontal, 16)

            // ── Row 2: Schedule ──
            VStack(alignment: .leading, spacing: 8) {
                Text("SCHEDULE").font(.caption2.bold()).foregroundStyle(.secondary)

                if !times.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(times, id: \.self) { slot in
                            HStack(spacing: 5) {
                                Image(systemName: scheduleChipIcon(slot))
                                    .font(.caption2)
                                Text(slot).font(.caption.bold())
                            }
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .foregroundStyle(scheduleChipColor(slot))
                            .background(RoundedRectangle(cornerRadius: 8).fill(scheduleChipColor(slot).opacity(0.12)))
                        }
                        Spacer()
                        if let fpd = item.frequencyPerDay, fpd > 0 {
                            Text("\(fpd)× daily")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } else if let label = singleLabel {
                    HStack(spacing: 5) {
                        Image(systemName: "clock").font(.caption2)
                        Text(label).font(.caption.bold())
                    }
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .foregroundStyle(.teal)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.teal.opacity(0.12)))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)

            if item.durationDays != nil {
                Divider().padding(.horizontal, 16)

                // ── Row 3: Course duration ──
                HStack(spacing: 20) {
                    if let days = item.durationDays {
                        VStack(spacing: 2) {
                            Text("\(days)").font(.title3.bold()).foregroundStyle(.primary)
                            Text("days course").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if let days = item.durationDays, let fpd = item.frequencyPerDay, fpd > 0 {
                        let calculated = days * fpd
                        VStack(spacing: 2) {
                            Text("\(calculated)").font(.title3.bold()).foregroundStyle(.primary)
                            Text("doses total").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(16)
            }

            // ── Row 4: Instructions ──
            if let instructions = item.instructions, !instructions.isEmpty {
                Divider().padding(.horizontal, 16)
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "info.circle.fill").font(.body).foregroundStyle(.orange)
                    Text(instructions).font(.subheadline).foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(16)
                .background(Color.orange.opacity(0.05))
            }
        }
        .glassCard().padding(.horizontal, 20)
    }

    private func scheduleChipColor(_ slot: String) -> Color {
        switch slot.lowercased() {
        case "morning":   return .orange
        case "afternoon": return .orange
        case "evening":   return .orange
        case "night":     return .indigo
        default:          return .teal
        }
    }

    private func scheduleChipIcon(_ slot: String) -> String {
        switch slot.lowercased() {
        case "morning":   return "sunrise.fill"
        case "afternoon": return "sun.max.fill"
        case "evening":   return "sunset.fill"
        case "night":     return "moon.fill"
        default:          return "clock.fill"
        }
    }

    private func readableFrequency(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        if raw.contains("·") || raw.contains("Morning") || raw.contains("Afternoon") || raw.contains("Night") { return raw }
        switch raw.lowercased().trimmingCharacters(in: .whitespaces) {
        case "od", "once daily", "once a day", "1x daily": return "Once daily"
        case "bd", "bid", "twice daily", "twice a day":     return "Morning · Night"
        case "tds", "tid", "thrice daily", "three times daily": return "Morning · Afternoon · Night"
        case "qds", "qid", "four times daily":              return "Morning · Afternoon · Evening · Night"
        case "sos", "prn", "as needed":                     return "As needed"
        case "hs", "at bedtime", "bedtime":                 return "At bedtime"
        default: return raw
        }
    }

    // MARK: - Lab Tests

    @ViewBuilder
    private func labTestsSection(_ items: [PrescriptionItemDisplay]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Lab Tests (\(items.count))", icon: "testtube.2").padding(.horizontal, 20)
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    HStack(spacing: 12) {
                        Image(systemName: "testtube.2").font(.body)
                            .foregroundStyle(.purple.gradient).frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name).font(.subheadline.bold())
                            if let instructions = item.instructions, !instructions.isEmpty {
                                Text(instructions).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    if index < items.count - 1 { Divider().padding(.leading, 56) }
                }
            }
            .glassCard().padding(.horizontal, 20)
        }
    }

    // MARK: - Doctor Notes

    private var doctorNotesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Doctor Notes", icon: "note.text").padding(.horizontal, 20)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "pencil.and.outline").font(.caption).foregroundStyle(.indigo)
                    Text("From Prescription").font(.caption2.bold()).foregroundStyle(.secondary)
                }
                Text(doctorNotes).font(.subheadline)
                    .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16).glassCard().padding(.horizontal, 20)
        }
    }

    // MARK: - Treatment Timeline

    private var treatmentTimelineSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Treatment Timeline", icon: "clock.arrow.circlepath")
                .padding(.horizontal, 20)

            Button {
                withAnimation(.spring(response: 0.3)) { isTimelineExpanded.toggle() }
            } label: {
                HStack {
                    Image(systemName: "clock.arrow.circlepath")
                        .foregroundStyle(accentColor.gradient)
                        .frame(width: 28)
                    Text(versionChain.count == 1
                         ? "1 visit — initial prescription"
                         : "\(versionChain.count) visits in this treatment")
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: isTimelineExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(16).glassCard()
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 20)

            if isTimelineExpanded {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(versionChain.enumerated()), id: \.element.id) { index, version in
                        timelineNode(version, index: index, isLast: index == versionChain.count - 1)
                    }
                }
                .padding(.horizontal, 20)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    @ViewBuilder
    private func timelineNode(_ version: HMSPrescription, index: Int, isLast: Bool) -> some View {
        let isCurrent = version.id == prescription.id
        let doctor = dataStore.doctor(for: version.doctorId)
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 0) {
                Circle()
                    .fill(isCurrent ? accentColor : Color.secondary.opacity(0.4))
                    .frame(width: 10, height: 10)
                    .padding(.top, 5)
                if !isLast {
                    Rectangle().fill(Color.secondary.opacity(0.2))
                        .frame(width: 2).frame(minHeight: 44)
                }
            }
            .frame(width: 10)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("v\(version.version) · \(version.createdAt.mediumDateString)")
                        .font(.caption.bold())
                        .foregroundStyle(isCurrent ? accentColor : .primary)
                    Spacer()
                    Text(version.status.rawValue.capitalized)
                        .font(.caption2.bold())
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .foregroundStyle(statusColor(version.status))
                        .background(Capsule().fill(statusColor(version.status).opacity(0.13)))
                }
                if let doc = doctor {
                    Text("Dr. \(doc.name)").font(.caption).foregroundStyle(.secondary)
                }
                if let diagnosis = version.diagnosis, !diagnosis.isEmpty {
                    Text(diagnosis).font(.caption).foregroundStyle(.teal).lineLimit(1)
                }
            }
            .padding(.bottom, isLast ? 0 : 12)
        }
    }

    // MARK: - Original Document Link

    private var originalDocumentLink: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Original Document", icon: "doc.viewfinder").padding(.horizontal, 20)

            if prescription.hasScan {
                Button {
                    if scannedImage != nil {
                        showScanViewer = true
                    } else {
                        loadScan()
                    }
                } label: {
                    HStack(spacing: 14) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12).fill(accentColor.opacity(0.13))
                                .frame(width: 46, height: 46)
                            if isLoadingScan {
                                ProgressView().tint(accentColor)
                            } else {
                                Image(systemName: "doc.viewfinder")
                                    .font(.title3)
                                    .foregroundStyle(accentColor.gradient)
                            }
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(isLoadingScan ? "Decrypting Document…" : "View Original Prescription")
                                .font(.subheadline.bold())
                                .foregroundStyle(.primary)
                            Text(isLoadingScan ? "Please wait" : "Tap to view the uploaded scan")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(16)
                    .glassCard()
                }
                .buttonStyle(.plain)
                .disabled(isLoadingScan)
                .padding(.horizontal, 20)

                if let scanError {
                    Text(scanError)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .padding(.horizontal, 20)
                }
            } else {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.08))
                            .frame(width: 46, height: 46)
                        Image(systemName: "doc.viewfinder")
                            .font(.title3)
                            .foregroundStyle(.secondary.opacity(0.5))
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("No Document Uploaded")
                            .font(.subheadline.bold())
                            .foregroundStyle(.secondary)
                        Text("The original prescription scan was not attached")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    Spacer()
                }
                .padding(16)
                .glassCard()
                .padding(.horizontal, 20)
            }
        }
    }

    // MARK: - Status Color

    private func statusColor(_ status: PrescriptionStatus) -> Color {
        switch status {
        case .active:     .green
        case .expired:    .red
        case .superseded: .orange
        }
    }

    // MARK: - Load Scan

    private func loadScan() {
        guard let path = prescription.scanPath,
              let key = prescription.scanKey,
              let token = auth.currentAccessToken else { return }
        isLoadingScan = true
        scanError = nil
        Task {
            do {
                let data = try await PrescriptionScanService.shared.downloadDocument(
                    path: path, keyBase64: key, accessToken: token
                )
                await MainActor.run {
                    let encryptedFilename = (path as NSString).lastPathComponent
                    let originalFilename = (encryptedFilename as NSString).deletingPathExtension
                    let originalExtension = (originalFilename as NSString).pathExtension.lowercased()

                    if originalExtension == "pdf" {
                        let previewURL = FileManager.default.temporaryDirectory
                            .appendingPathComponent("patient_rx_\(prescription.id).pdf")
                        do {
                            try data.write(to: previewURL, options: .atomic)
                            scanPreviewURL = previewURL
                        } catch {
                            scanError = "The uploaded prescription could not be opened."
                        }
                    } else if let image = UIImage(data: data) {
                        scannedImage = image
                        showScanViewer = true
                    } else {
                        scanError = "The uploaded prescription could not be opened."
                    }
                    isLoadingScan = false
                }
            } catch {
                await MainActor.run {
                    isLoadingScan = false
                    scanError = error.localizedDescription
                }
            }
        }
    }

    // MARK: - Export PDF

    private func exportPDF() async {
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

    // MARK: - Generate AI Summary

    private func generateAISummary() async {
        guard summaryService.isDeviceSupported else { return }
        guard !prescription.medications.isEmpty else { return }
        if let cached = summaryService.cachedSummary(for: prescription.id) {
            aiSummary = cached; return
        }
        isGeneratingSummary = true
        summaryError = nil
        let meds = prescription.medications.map { med in
            (name: med.medicationName, dosage: med.dosage, frequency: med.frequency,
             duration: med.durationDays.map { "\($0) days" } ?? "as directed",
             instructions: med.instructions as String?)
        }
        let result = await summaryService.generatePrescriptionSummary(
            prescriptionId: prescription.id, medications: meds, audience: .patient
        )
        aiSummary = result
        isGeneratingSummary = false
    }

    // MARK: - Load Items

    private func loadPrescriptionItems() {
        var items: [PrescriptionItemDisplay] = []
        var parsedMeds = false
        var parsedLabs = false

        if !prescription.medications.isEmpty {
            parsedMeds = true
            for med in prescription.medications {
                items.append(PrescriptionItemDisplay(
                    type: "medication", name: med.medicationName,
                    dosage: med.dosage.isEmpty ? nil : med.dosage,
                    frequency: med.frequency.isEmpty ? nil : med.frequency,
                    frequencyPerDay: med.frequencyPerDay,
                    durationDays: med.durationDays, totalQuantity: med.totalQuantity,
                    instructions: med.instructions
                ))
            }
        }
        if !prescription.labTests.isEmpty {
            parsedLabs = true
            for test in prescription.labTests {
                items.append(PrescriptionItemDisplay(
                    type: "lab_test", name: test.testName,
                    dosage: nil, frequency: nil, frequencyPerDay: nil,
                    durationDays: nil, totalQuantity: nil,
                    instructions: test.instructions
                ))
            }
        }
        if let notes = prescription.doctorNotes, !notes.isEmpty { doctorNotes = notes }

        if !parsedMeds {
            for reminder in dataStore.medicationReminders.filter({ $0.patientId == prescription.patientId }) {
                items.append(PrescriptionItemDisplay(
                    type: "medication", name: reminder.title, dosage: nil,
                    frequency: reminder.recurrence.replacingOccurrences(of: "_", with: " ").capitalized,
                    frequencyPerDay: nil,
                    durationDays: Calendar.current.dateComponents([.day], from: reminder.startDate, to: reminder.endDate).day,
                    totalQuantity: reminder.prescribedQuantity, instructions: nil
                ))
            }
        }
        if !parsedLabs {
            for test in dataStore.labTests.filter({ $0.prescriptionId == prescription.id }) {
                items.append(PrescriptionItemDisplay(
                    type: "lab_test", name: test.testName,
                    dosage: nil, frequency: nil, frequencyPerDay: nil,
                    durationDays: nil, totalQuantity: nil,
                    instructions: test.collectionType == .home ? "Home Collection" : "Lab Visit"
                ))
            }
        }
        prescriptionItems = items
    }
}

// MARK: - Scan Viewer Sheet

struct PrescriptionScanViewerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let image: UIImage

    @State private var scale: CGFloat = 1.0
    @State private var offset: CGSize = .zero

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                ScrollView([.horizontal, .vertical]) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: geo.size.width * max(1, scale))
                        .gesture(
                            MagnifyGesture()
                                .onChanged { value in
                                    scale = max(1, min(5, value.magnification))
                                }
                        )
                }
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Prescription Scan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        scale = 1.0
                    } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                    }
                    .tint(.white)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .tint(.white)
                }
            }
        }
    }
}

#Preview {
    PatientPrescriptionsView()
        .environmentObject(HMSDataStore())
}
