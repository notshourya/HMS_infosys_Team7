//
//  PatientLabTestsView.swift
//  HMS
//
//  Hospital Management System — Patient Lab Tests View
//

import SwiftUI
import QuickLook

struct PatientLabTestsView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService

    @State private var selectedFilter: LabFilter = .all
    @State private var showPrescriptionPicker = false
    @State private var selectedPrescription: HMSPrescription?
    @State private var showBookingSheet = false
    @State private var selectedTest: HMSLabTest?

    private let accentColor: Color = .blue
    var embedded: Bool = false
    @Binding var externalShowPicker: Bool
    @Binding var externalFilter: LabFilter

    init(embedded: Bool = false, externalShowPicker: Binding<Bool> = .constant(false), externalFilter: Binding<LabFilter> = .constant(.all)) {
        self.embedded = embedded
        self._externalShowPicker = externalShowPicker
        self._externalFilter = externalFilter
    }

    enum LabFilter: String, CaseIterable {
        case all = "All"
        case upcoming = "Upcoming"
        case processing = "Processing"
        case completed = "Completed"
    }

    private var activeFilter: LabFilter {
        embedded ? externalFilter : selectedFilter
    }

    private var filteredTests: [HMSLabTest] {
        let all = dataStore.labTests.sorted { $0.scheduledDate > $1.scheduledDate }
        switch activeFilter {
        case .all: return all
        case .upcoming: return all.filter { $0.status == .pending }
        case .processing: return all.filter { $0.status == .processing }
        case .completed: return all.filter { $0.status == .completed }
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
                    .navigationTitle("Lab Tests")
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button {
                                showPrescriptionPicker = true
                            } label: {
                                Image(systemName: "testtube.2")
                                    .symbolRenderingMode(.hierarchical)
                                    .foregroundStyle(accentColor)
                            }
                        }
                    }
                }
            }
        }
        .sheet(item: $selectedTest) { test in
            LabTestDetailSheet(test: test)
        }
        .sheet(isPresented: $showPrescriptionPicker) {
            labPrescriptionPickerSheet
        }
        .sheet(isPresented: $showBookingSheet) {
            if let prescription = selectedPrescription {
                LabTestBookingView(prescription: prescription)
            }
        }
        .onChange(of: externalShowPicker) { _, newValue in
            if newValue {
                showPrescriptionPicker = true
                externalShowPicker = false
            }
        }
    }

    private var bodyContent: some View {
        VStack(spacing: 20) {
            if !embedded {
                // MARK: - Stats
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        DashboardStatPill(icon: "testtube.2", label: "Total Tests", value: "\(dataStore.labTests.count)", color: .purple)
                        DashboardStatPill(icon: "clock.fill", label: "Upcoming", value: "\(dataStore.upcomingLabTests.count)", color: .blue)
                        DashboardStatPill(icon: "gearshape.2.fill", label: "Processing", value: "\(dataStore.labTests.filter { $0.status == .processing }.count)", color: .orange)
                        DashboardStatPill(icon: "checkmark.seal.fill", label: "Completed", value: "\(dataStore.labTests.filter { $0.status == .completed }.count)", color: .green)
                    }
                    .padding(.horizontal, 20)
                }
                .animateOnAppear(delay: 0)
            }

            // MARK: - Consent Request Banner
            if !dataStore.labResultAccessRequests.isEmpty {
                LabResultConsentBanner(requests: dataStore.labResultAccessRequests)
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0.02)
            }

            if !embedded {
                // MARK: - Filters
                Picker("Filter", selection: $selectedFilter.animation(.spring(response: 0.3))) {
                    ForEach(LabFilter.allCases, id: \.self) { filter in
                        Text(filter.rawValue).tag(filter)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0.05)
            }

                    // MARK: - Test List
                    if filteredTests.isEmpty {
                        EmptyStateView(
                            icon: "testtube.2",
                            title: "No Lab Tests",
                            message: "Your lab tests will appear here once ordered."
                        )
                        .padding(.top, 30)
                    } else {
                        LazyVStack(spacing: 12) {
                            ForEach(Array(filteredTests.enumerated()), id: \.element.id) { index, test in
                                Button {
                                    selectedTest = test
                                } label: {
                                    labTestCard(test)
                                }
                                .buttonStyle(.plain)
                                .animateOnAppear(delay: 0.1 + Double(index) * 0.05)
                            }
                        }
                        .padding(.horizontal, 20)
                    }

                    Spacer(minLength: 40)
                }
    }

    // MARK: - Prescription Picker for Lab Booking

    private var labPrescriptionPickerSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    let active = dataStore.activePrescriptions.filter { $0.patientId == dataStore.currentPatient.id }

                    if active.isEmpty {
                        EmptyStateView(
                            icon: "doc.text",
                            title: "No Active Prescriptions",
                            message: "You need an active prescription with lab test recommendations to book tests."
                        )
                        .padding(.top, 40)
                    } else {
                        ForEach(active, id: \.id) { prescription in
                            let doctor = dataStore.doctor(for: prescription.doctorId)
                            Button {
                                selectedPrescription = prescription
                                showPrescriptionPicker = false
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                                    showBookingSheet = true
                                }
                            } label: {
                                HStack(spacing: 14) {
                                    ZStack {
                                        Circle()
                                            .fill(Color.purple.opacity(0.15))
                                            .frame(width: 48, height: 48)
                                        Image(systemName: "testtube.2")
                                            .font(.title3)
                                            .foregroundStyle(.purple.gradient)
                                    }
                                    .accessibilityHidden(true)

                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("Prescription v\(prescription.version)")
                                            .font(.headline)
                                            .foregroundStyle(.primary)
                                        Text("Dr. \(doctor?.name ?? "Unknown")")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        Text("Valid until \(prescription.validUntil.mediumDateString)")
                                            .font(.caption2)
                                            .foregroundStyle(prescription.validUntil < Date() ? .red : .secondary)
                                    }

                                    Spacer()

                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                        .accessibilityHidden(true)
                                }
                                .padding(16)
                                .glassCard()
                                .accessibilityElement(children: .combine)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Select Prescription")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { showPrescriptionPicker = false }
                        .foregroundStyle(.red)
                }
            }
        }
    }

    // MARK: - Lab Test Card (Improved)

    @ViewBuilder
    private func labTestCard(_ test: HMSLabTest) -> some View {
        let doctor = dataStore.doctor(for: test.prescribingDoctorId)

        VStack(alignment: .leading, spacing: 14) {
            // Header row
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(statusColor(test.status).opacity(0.15))
                        .frame(width: 52, height: 52)
                    Image(systemName: statusIcon(test.status))
                        .font(.title3)
                        .foregroundStyle(statusColor(test.status).gradient)
                }
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    Text(test.testName)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text("Dr. \(doctor?.name ?? "Unknown")")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Text(statusText(test.status))
                    .font(.caption.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .foregroundStyle(statusColor(test.status))
                    .background(Capsule().fill(statusColor(test.status).opacity(0.15)))
            }

            Divider().opacity(0.4)

            // Info row
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "calendar")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(test.scheduledDate.mediumDateString)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                HStack(spacing: 6) {
                    Image(systemName: test.collectionType == .home ? "house.fill" : "building.2.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(test.collectionType == .home ? "Home" : "Lab Visit")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                if test.sendToDoctor {
                    Spacer()
                    HStack(spacing: 4) {
                        Image(systemName: "paperplane.fill")
                            .font(.caption)
                        Text("Doctor")
                            .font(.caption)
                    }
                    .foregroundStyle(.teal)
                }

                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            // Extra status row for pending or completed
            if test.status == .pending || test.status == .processing {
                HStack(spacing: 6) {
                    Image(systemName: "clock.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Text("Turnaround: \(test.estimatedTurnaround ?? "2-3 days")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }

            if test.status == .completed {
                HStack(spacing: 6) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(.green)
                    Text("Results Available — Tap to View")
                        .font(.caption.bold())
                        .foregroundStyle(.green)
                    Spacer()
                }
            }
        }
        .glassCard()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(test.testName), prescribed by Dr. \(doctor?.name ?? "Unknown"), status: \(statusText(test.status))")
    }

    private func statusColor(_ status: LabTestStatus) -> Color {
        switch status {
        case .pending: .blue
        case .processing: .purple
        case .completed: .green
        case .cancelled: .red
        }
    }

    private func statusIcon(_ status: LabTestStatus) -> String {
        switch status {
        case .pending: "clock.fill"
        case .processing: "gearshape.2.fill"
        case .completed: "checkmark.circle.fill"
        case .cancelled: "xmark.circle.fill"
        }
    }

    private func statusText(_ status: LabTestStatus) -> String {
        switch status {
        case .pending: "Pending"
        case .processing: "Processing"
        case .completed: "Completed"
        case .cancelled: "Cancelled"
        }
    }
}

// MARK: - Lab Test Detail Sheet

struct LabTestDetailSheet: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var cryptoService: CryptoService
    @EnvironmentObject var pdfExportService: PDFExportService
    @EnvironmentObject var a11y: PatientAccessibilitySettings
    @Environment(\.dismiss) private var dismiss

    let test: HMSLabTest

    @State private var showCancelConfirmation = false
    @State private var showRescheduleSheet = false
    @State private var rescheduleDate = Calendar.current.date(byAdding: .day, value: 1, to: Date())!
    @State private var rescheduleTimeSlot = ""
    @State private var isCancelling = false
    @State private var isRescheduling = false
    @State private var actionError: String?

    // Decrypted template state
    @State private var fullResult: HMSLabResult?
    @State private var decryptedTemplate: LabReportTemplate?
    @State private var isDecrypting = false
    @State private var decryptError: String?
    @State private var hasLoggedView = false

    // PDF QuickLook
    @State private var pdfPreviewURL: URL?
    @State private var isLoadingPDF = false
    @State private var pdfError: String?
    @State private var decryptedPDFData: Data?

    // Doctor Notes
    @State private var doctorNotes: [DoctorLabNote] = []
    @State private var decryptedNotes: [UUID: String] = [:]
    @State private var isLoadingNotes = false

    private let timeSlots = [
        "8:00 AM", "8:30 AM", "9:00 AM", "9:30 AM",
        "10:00 AM", "10:30 AM", "11:00 AM", "11:30 AM",
        "2:00 PM", "2:30 PM", "3:00 PM", "3:30 PM",
        "4:00 PM", "4:30 PM"
    ]
    private let accentColor: Color = .purple

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    let doctor = dataStore.doctor(for: test.prescribingDoctorId)
                    let result = dataStore.labResults.first { $0.labTestId == test.id }

                    // MARK: Details Card (combined)
                    HStack(spacing: 8) {
                        Image(systemName: "info.circle")
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        Text("Details")
                            .font(.title.bold())
                        Spacer()
                    }
                    .padding(.horizontal, 32)
                    detailsCard(doctor: doctor)
                        .animateOnAppear(delay: 0)

                    // Home Collection Status (if home test and in-progress)
                    if test.collectionType == .home,
                       let hcs = test.homeCollectionStatus,
                       test.status != .cancelled {
                        homeCollectionStatusCard(current: hcs)
                            .animateOnAppear(delay: 0.05)
                    }

                    // MARK: Results
                    if test.status == .completed {
                        resultsSection
                            .animateOnAppear(delay: 0.1)

                        // Doctor Notes (only if notes exist, between results and View PDF)
                        doctorNotesSection

                        // View PDF button
                        if result?.pdfStoragePath != nil {
                            Button {
                                Task { await loadPDF() }
                            } label: {
                                HStack {
                                    if isLoadingPDF {
                                        ProgressView().tint(.white)
                                    } else {
                                        Image(systemName: "doc.fill")
                                    }
                                    Text("View PDF")
                                        .font(.headline.weight(.semibold))
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .controlSize(.large)
                            .buttonStyle(.glassProminent)
                            .tint(Color.blue.gradient)
                            .disabled(isLoadingPDF)
                            .padding(.horizontal, 20)
                            .animateOnAppear(delay: 0.15)
                        }

                        if let pdfError {
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                                Text(pdfError).font(.caption).foregroundStyle(.secondary)
                            }
                            .padding(12)
                            .glassCard()
                            .padding(.horizontal, 20)
                        }

                        // E2EE badge
                        if decryptedTemplate != nil {
                            HStack(spacing: 6) {
                                Image(systemName: "lock.shield.fill").font(.caption).foregroundStyle(.green)
                                Text("End-to-end encrypted")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 20)
                        }
                    }

                    // Pending actions
                    if test.status == .pending {
                        VStack(spacing: 12) {
                            Button {
                                rescheduleDate = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
                                rescheduleTimeSlot = test.timeSlot ?? ""
                                showRescheduleSheet = true
                            } label: {
                                HStack {
                                    Image(systemName: "calendar.badge.clock")
                                    Text("Reschedule").font(.headline.weight(.semibold))
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .controlSize(.large)
                            .buttonStyle(.glassProminent)
                            .tint(Color.blue.gradient)

                            Button(role: .destructive) {
                                showCancelConfirmation = true
                            } label: {
                                HStack {
                                    Image(systemName: "xmark.circle")
                                    Text("Cancel Booking").font(.headline.weight(.semibold))
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .controlSize(.large)
                            .buttonStyle(.glassProminent)
                            .tint(Color.red.gradient)
                        }
                        .padding(.horizontal, 20)
                        .animateOnAppear(delay: 0.15)
                    }

                    Spacer(minLength: 40)
                }
                .padding(.top, 10)
            }
            .background(Color.blue.opacity(0.08).ignoresSafeArea())
            .navigationTitle(test.testName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if test.status == .completed {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            Task { await exportPDF() }
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog("Cancel this lab test booking?", isPresented: $showCancelConfirmation, titleVisibility: .visible) {
                Button("Cancel Booking", role: .destructive) {
                    Task { await cancelTest() }
                }
            } message: {
                Text("This will cancel your \(test.testName) booking. You can book again at any time.")
            }
            .sheet(isPresented: $showRescheduleSheet) { rescheduleSheet }
            .quickLookPreview($pdfPreviewURL)
            .task {
                if test.status == .completed && decryptedTemplate == nil {
                    await loadFullResultIfNeeded()
                    await decryptResult()
                    await loadDoctorNotes()
                }
            }
        }
    }

    // MARK: - Details Card (combined test info + report metadata)

    @ViewBuilder
    private func detailsCard(doctor: HMSDoctor?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // Status row
            HStack(spacing: 10) {
                Image(systemName: statusIcon(test.status))
                    .font(.caption)
                    .foregroundStyle(statusColor(test.status).gradient)
                    .frame(width: 24)
                Text("Status")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(statusText(test.status))
                    .font(.caption.bold())
                    .foregroundStyle(statusColor(test.status))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(statusColor(test.status).opacity(0.15)))
            }
            .padding(.horizontal, 14).padding(.vertical, 10)

            Divider().padding(.leading, 48)

            // Scheduled
            detailRow(icon: "calendar", label: "Scheduled", value: test.scheduledDate.mediumDateString)
            Divider().padding(.leading, 48)

            // Collection
            detailRow(
                icon: test.collectionType == .home ? "house.fill" : "building.2.fill",
                label: "Collection",
                value: test.collectionType == .home ? "Home Collection" : "Lab Visit"
            )
            Divider().padding(.leading, 48)

            // Send to Doctor
            detailRow(icon: "paperplane.fill", label: "Send to Doctor", value: test.sendToDoctor ? "Yes" : "No")

            // Turnaround (only for pending/processing)
            if test.status == .pending || test.status == .processing {
                Divider().padding(.leading, 48)
                detailRow(icon: "clock.fill", label: "Turnaround", value: test.estimatedTurnaround ?? "2-3 days")
            }

            // Prescribing Doctor
            if let doctor {
                Divider().padding(.leading, 48)
                detailRow(icon: "stethoscope", label: "Prescribed by", value: "Dr. \(doctor.name)")
            }

            // Report metadata (from decrypted template)
            if let template = decryptedTemplate {
                if template.labName != nil || template.labNumber != nil ||
                    template.verifiedBy != nil || template.pathologist != nil {

                    Divider().padding(.horizontal, 14).padding(.vertical, 4)

                    if let labName = template.labName {
                        detailRow(icon: "building.2.fill", label: "Lab", value: labName)
                        if template.department != nil || template.labNumber != nil {
                            Divider().padding(.leading, 48)
                        }
                    }
                    if let dept = template.department {
                        detailRow(icon: "folder.fill", label: "Department", value: dept)
                        if template.labNumber != nil { Divider().padding(.leading, 48) }
                    }
                    if let labNo = template.labNumber {
                        detailRow(icon: "number", label: "Lab No.", value: labNo)
                        if template.verifiedBy != nil || template.pathologist != nil {
                            Divider().padding(.leading, 48)
                        }
                    }
                    if let verified = template.verifiedBy {
                        detailRow(icon: "checkmark.seal.fill", label: "Verified By", value: verified)
                        if template.pathologist != nil { Divider().padding(.leading, 48) }
                    }
                    if let pathologist = template.pathologist {
                        detailRow(icon: "person.text.rectangle", label: "Pathologist", value: pathologist)
                    }
                }
            }
        }
        .glassCard()
        .padding(.horizontal, 20)
    }

    private func detailRow(icon: String, label: String, value: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(accentColor.opacity(0.7))
                .frame(width: 24)
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.primary.opacity(0.75))
            Spacer()
            Text(value)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }

    // MARK: - Results Section

    @ViewBuilder
    private var resultsSection: some View {
        let result = fullResult ?? dataStore.labResults.first { $0.labTestId == test.id }

        if isDecrypting {
            HStack(spacing: 10) {
                ProgressView().scaleEffect(0.8)
                Text("Decrypting results…").font(.caption).foregroundStyle(.secondary)
            }
            .padding(16)
            .glassCard()
            .padding(.horizontal, 20)
        } else if let template = decryptedTemplate {
            // Results header with flagged count
            let totalParams = template.parameterCount
            let flaggedCount = template.abnormalCount
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    SectionHeader(
                        title: flaggedCount > 0
                            ? "Results (\(flaggedCount) of \(totalParams) flagged)"
                            : "Results (\(totalParams) parameters)",
                        icon: "chart.bar.doc.horizontal"
                    )
                }
                .padding(.horizontal, 20)

                // Imaging results: findings + impression
                if LabPanelLibrary.isImaging(test.testName) {
                    imagingResultView(template: template)
                } else {
                    ForEach(template.sections) { section in
                        parameterTableSection(section: section)
                    }
                }
            }

        } else if let decryptError {
            if let result, let parameters = result.resultSummary, !parameters.isEmpty {
                // Legacy results with flagged count header
                let flaggedCount = parameters.filter { $0.flag != nil && $0.flag != .normal }.count
                SectionHeader(
                    title: flaggedCount > 0
                        ? "Results (\(flaggedCount) of \(parameters.count) flagged)"
                        : "Results (\(parameters.count) parameters)",
                    icon: "chart.bar.doc.horizontal"
                )
                .padding(.horizontal, 20)
                legacyResultsView(parameters: parameters)
            } else if decryptError != "encrypted_key_missing" {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                    Text(decryptError).font(.caption).foregroundStyle(.secondary)
                }
                .padding(16)
                .glassCard()
                .padding(.horizontal, 20)
            }
        } else if let result, let parameters = result.resultSummary, !parameters.isEmpty {
            SectionHeader(title: "Results (\(parameters.count) parameters)", icon: "chart.bar.doc.horizontal")
                .padding(.horizontal, 20)
            legacyResultsView(parameters: parameters)
        } else {
            HStack(spacing: 8) {
                ProgressView().scaleEffect(0.8)
                Text("Result data loading…").font(.caption).foregroundStyle(.secondary)
            }
            .padding(16)
            .glassCard()
            .padding(.horizontal, 20)
        }
    }

    // MARK: - Parameter Table Section

    @ViewBuilder
    private func parameterTableSection(section: LabReportSection) -> some View {
        let sectionAbnormal = section.parameters.filter(\.flag.isAbnormal).count
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                Text(section.title)
                    .font(.subheadline.bold())
                    .foregroundStyle(.primary)
                if sectionAbnormal > 0 {
                    Text("\(sectionAbnormal) abnormal")
                        .font(.caption2.bold())
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.orange.opacity(0.15)))
                }
                Spacer()
            }
            .padding(.horizontal, 40)
            .padding(.top, 10)
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 0) {
                // Column headers
                HStack(spacing: 0) {
                    Text("PARAMETER").frame(maxWidth: .infinity, alignment: .leading)
                    Text("RESULT").frame(width: 80, alignment: .trailing)
                    Text("REF RANGE").frame(width: 82, alignment: .trailing)
                }
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)

                Divider().padding(.leading, 14)

                // Parameter rows
                ForEach(Array(section.parameters.enumerated()), id: \.element.id) { idx, param in
                    HStack(spacing: 0) {
                        // Flag + Name
                        HStack(spacing: 8) {
                            Circle()
                                .fill(a11y.flagColor(for: param.flag).opacity(param.flag.isAbnormal ? 0.3 : 0.1))
                                .frame(width: 8, height: 8)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(param.name)
                                    .font(.system(size: 12, weight: .medium))
                                    .lineLimit(2)
                                if let method = param.method, !method.isEmpty {
                                    Text(method)
                                        .font(.system(size: 9))
                                        .foregroundStyle(.tertiary)
                                        .lineLimit(1)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        // Value + unit
                        VStack(alignment: .trailing, spacing: 1) {
                            HStack(spacing: 4) {
                                if let suffix = a11y.flagSuffix(for: param.flag) {
                                    Text(suffix)
                                        .font(.system(size: 8, weight: .bold))
                                        .foregroundStyle(a11y.flagColor(for: param.flag))
                                        .padding(.horizontal, 4).padding(.vertical, 1)
                                        .background(Capsule().fill(a11y.flagColor(for: param.flag).opacity(0.15)))
                                }
                                Text(param.value.displayString)
                                    .font(.system(size: 12, weight: .bold).monospacedDigit())
                                    .foregroundStyle(param.flag.isAbnormal ? a11y.flagColor(for: param.flag) : .primary)
                            }
                            if let unit = param.unit, !unit.isEmpty {
                                Text(unit).font(.system(size: 9)).foregroundStyle(.tertiary)
                            }
                        }
                        .frame(width: 80, alignment: .trailing)

                        // Reference range + badge
                        VStack(alignment: .trailing, spacing: 2) {
                            if let range = param.referenceRange, !range.isEmpty {
                                Text(range)
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.trailing)
                            }
                            if param.flag.isAbnormal {
                                Text(param.flag.displayName)
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Capsule().fill(a11y.flagColor(for: param.flag)))
                            }
                        }
                        .frame(width: 82, alignment: .trailing)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)

                    if idx < section.parameters.count - 1 {
                        Divider().padding(.leading, 30)
                    }
                }
            }
            .glassCard()
            .padding(.horizontal, 20)
            .padding(.bottom, 4)
        }
    }

    // MARK: - Imaging Result View

    @ViewBuilder
    private func imagingResultView(template: LabReportTemplate) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            // Findings + Impression from sections
            ForEach(template.sections) { section in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: section.title.lowercased().contains("impression") ? "brain.head.profile" : "doc.text.magnifyingglass")
                            .foregroundStyle(.blue.gradient)
                        Text(section.title)
                            .font(.subheadline.bold())
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)

                    ForEach(section.parameters) { param in
                        VStack(alignment: .leading, spacing: 4) {
                            if !param.name.isEmpty && param.name.lowercased() != section.title.lowercased() {
                                Text(param.name)
                                    .font(.caption.bold())
                                    .foregroundStyle(.secondary)
                            }
                            Text(param.value.displayString)
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.horizontal, 16)
                    }
                }
                .padding(.bottom, 12)
                .glassCard()
                .padding(.horizontal, 20)
            }

            // Lab notes if available
            if let labNotes = template.labNotes, !labNotes.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "note.text")
                            .foregroundStyle(.purple.gradient)
                        Text("Lab Notes")
                            .font(.subheadline.bold())
                    }
                    Text(labNotes)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(16)
                .glassCard()
                .padding(.horizontal, 20)
            }
        }
    }

    // MARK: - Doctor Notes Section

    @ViewBuilder
    private var doctorNotesSection: some View {
        if isLoadingNotes {
            HStack(spacing: 10) {
                ProgressView().scaleEffect(0.8)
                Text("Loading doctor notes…").font(.caption).foregroundStyle(.secondary)
            }
            .padding(16)
            .glassCard()
            .padding(.horizontal, 20)
        } else if !doctorNotes.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "Doctor's Notes", icon: "note.text")
                    .padding(.horizontal, 20)

                ForEach(doctorNotes) { note in
                    let doctor = dataStore.doctor(for: note.doctorId)
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            ProfileAvatarView(
                                initials: doctor?.initials ?? "DR",
                                size: 36,
                                color: .purple
                            )
                            VStack(alignment: .leading, spacing: 2) {
                                Text(doctor != nil ? "Dr. \(doctor!.name)" : "Doctor")
                                    .font(.subheadline.bold())
                                Text(note.createdAt, style: .relative)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "lock.shield.fill")
                                .font(.caption)
                                .foregroundStyle(.green)
                        }

                        if let decryptedText = decryptedNotes[note.id] {
                            Text(decryptedText)
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            HStack(spacing: 6) {
                                Image(systemName: "lock.fill")
                                    .font(.caption)
                                Text("Unable to decrypt note")
                                    .font(.caption)
                            }
                            .foregroundStyle(.secondary)
                        }
                    }
                    .glassCard()
                    .padding(.horizontal, 20)
                }
            }
        }
    }

    @ViewBuilder
    private func legacyResultsView(parameters: [LabResultParameter]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // Section title bar
            HStack(spacing: 10) {
                Text("TEST RESULTS")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Spacer()
                let abnormalCount = parameters.filter { $0.flag != nil && $0.flag != .normal }.count
                if abnormalCount > 0 {
                    Text("\(abnormalCount) abnormal")
                        .font(.caption2.bold())
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.orange.opacity(0.15)))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color(.secondarySystemGroupedBackground).opacity(0.5))

            // Column headers
            HStack(spacing: 0) {
                Text("PARAMETER").frame(maxWidth: .infinity, alignment: .leading)
                Text("RESULT").frame(width: 80, alignment: .trailing)
                Text("REF RANGE").frame(width: 82, alignment: .trailing)
            }
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)

            Divider().padding(.leading, 14)

            // Parameter rows
            ForEach(Array(parameters.enumerated()), id: \.offset) { idx, param in
                let isAbnormal = param.flag != nil && param.flag != .normal
                let flagColor: Color = {
                    switch param.flag {
                    case .high: return .orange
                    case .low: return .blue
                    case .critical: return .red
                    case .normal, nil: return .green
                    }
                }()

                HStack(spacing: 0) {
                    // Flag + Name
                    HStack(spacing: 8) {
                        Circle()
                            .fill(flagColor.opacity(isAbnormal ? 0.3 : 0.1))
                            .frame(width: 8, height: 8)
                        Text(param.testParameter)
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    // Value + unit
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(param.value)
                            .font(.system(size: 12, weight: .bold).monospacedDigit())
                            .foregroundStyle(isAbnormal ? flagColor : .primary)
                        if let unit = param.unit, !unit.isEmpty {
                            Text(unit).font(.system(size: 9)).foregroundStyle(.tertiary)
                        }
                    }
                    .frame(width: 80, alignment: .trailing)

                    // Reference range + badge
                    VStack(alignment: .trailing, spacing: 2) {
                        if let range = param.referenceRange, !range.isEmpty {
                            Text(range)
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .multilineTextAlignment(.trailing)
                        }
                        if isAbnormal, let flag = param.flag {
                            Text(flag.rawValue.capitalized)
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(flagColor))
                        }
                    }
                    .frame(width: 82, alignment: .trailing)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)

                if idx < parameters.count - 1 {
                    Divider().padding(.leading, 30)
                }
            }
        }
        .glassCard()
        .padding(.horizontal, 20)
    }

    // MARK: - Reschedule Sheet

    private var rescheduleSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: "New Date", icon: "calendar").padding(.horizontal, 20)
                        DatePicker("", selection: $rescheduleDate, in: Date()..., displayedComponents: .date)
                            .datePickerStyle(.graphical)
                            .tint(accentColor)
                            .padding(.horizontal, 20)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: "New Time Slot", icon: "clock.fill").padding(.horizontal, 20)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
                            ForEach(timeSlots, id: \.self) { slot in
                                Button {
                                    withAnimation(.spring(response: 0.3)) { rescheduleTimeSlot = slot }
                                } label: {
                                    Text(slot)
                                        .font(.caption.bold())
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                        .foregroundStyle(rescheduleTimeSlot == slot ? .white : .primary)
                                        .background {
                                            if rescheduleTimeSlot == slot {
                                                RoundedRectangle(cornerRadius: 10)
                                                    .glassEffect(.clear.tint(accentColor), in: .rect(cornerRadius: 10))
                                            } else {
                                                RoundedRectangle(cornerRadius: 10)
                                                    .glassEffect(in: .rect(cornerRadius: 10))
                                            }
                                        }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 20)
                    }

                    Button {
                        Task { await rescheduleTest() }
                    } label: {
                        HStack {
                            if isRescheduling { ProgressView().tint(.white) }
                            else { Image(systemName: "checkmark.circle.fill") }
                            Text(isRescheduling ? "Rescheduling…" : "Confirm Reschedule")
                                .font(.headline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glassProminent)
                    .tint(accentColor.gradient)
                    .disabled(rescheduleTimeSlot.isEmpty || isRescheduling)
                    .padding(.horizontal, 20)

                    Spacer(minLength: 40)
                }
                .padding(.top, 10)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Reschedule \(test.testName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { showRescheduleSheet = false }
                        .foregroundStyle(.red)
                }
            }
        }
    }

    // MARK: - Home Collection Status Card

    @ViewBuilder
    private func homeCollectionStatusCard(current: HomeCollectionStatus) -> some View {
        let steps = HomeCollectionStatus.allCases
        let currentIdx = steps.firstIndex(of: current) ?? 0

        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Collector Status", icon: "house.fill")
                .padding(.horizontal, 20)

            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(steps.enumerated()), id: \.offset) { idx, step in
                    let isDone    = idx < currentIdx
                    let isCurrent = idx == currentIdx
                    HStack(alignment: .top, spacing: 12) {
                        VStack(spacing: 0) {
                            ZStack {
                                Circle()
                                    .fill(isCurrent ? Color.orange : isDone ? Color.blue : Color.secondary.opacity(0.12))
                                    .frame(width: 28, height: 28)
                                Image(systemName: isDone ? "checkmark" : step.icon)
                                    .font(.caption.bold())
                                    .foregroundStyle(isDone || isCurrent ? .white : .secondary)
                            }
                            if idx < steps.count - 1 {
                                Rectangle()
                                    .fill(isDone ? Color.blue.opacity(0.4) : Color.secondary.opacity(0.12))
                                    .frame(width: 2, height: 26)
                            }
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(step.displayName)
                                .font(.subheadline)
                                .fontWeight(isCurrent ? .semibold : .regular)
                                .foregroundStyle(isCurrent ? .primary : isDone ? .secondary : .tertiary)
                            if isCurrent {
                                Text("Current")
                                    .font(.caption2)
                                    .foregroundStyle(.orange)
                            }
                        }
                        .padding(.top, 5)
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.vertical, 12)
            .glassCard()
            .padding(.horizontal, 20)
        }
    }

    // MARK: - Helpers

    private func statusColor(_ status: LabTestStatus) -> Color {
        switch status {
        case .pending: .blue; case .processing: .purple; case .completed: .green
        case .cancelled: .red
        }
    }

    private func statusIcon(_ status: LabTestStatus) -> String {
        switch status {
        case .pending: "clock.fill"; case .processing: "gearshape.2.fill"; case .completed: "checkmark.circle.fill"
        case .cancelled: "xmark.circle.fill"
        }
    }

    private func statusText(_ status: LabTestStatus) -> String {
        switch status {
        case .pending: "Pending"; case .processing: "Processing"; case .completed: "Completed"
        case .cancelled: "Cancelled"
        }
    }

    // MARK: - Cancel / Reschedule

    @MainActor
    private func cancelTest() async {
        guard let token = auth.currentAccessToken else { return }
        isCancelling = true
        do {
            try await LabResultService.shared.cancelLabTest(labTestId: test.id, accessToken: token)
            if let idx = dataStore.labTests.firstIndex(where: { $0.id == test.id }) {
                dataStore.labTests[idx].status = .cancelled
                dataStore.labTests[idx].updatedAt = Date()
            }
            HapticService.success()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { dismiss() }
        } catch {
            actionError = error.localizedDescription
        }
        isCancelling = false
    }

    @MainActor
    private func rescheduleTest() async {
        guard let token = auth.currentAccessToken else { return }
        isRescheduling = true
        do {
            let slot = rescheduleTimeSlot.isEmpty ? nil : rescheduleTimeSlot
            try await LabResultService.shared.rescheduleLabTest(
                labTestId: test.id,
                newDate: rescheduleDate,
                newSlot: slot,
                accessToken: token
            )
            if let idx = dataStore.labTests.firstIndex(where: { $0.id == test.id }) {
                dataStore.labTests[idx].scheduledDate = rescheduleDate
                dataStore.labTests[idx].timeSlot = slot
                dataStore.labTests[idx].updatedAt = Date()
            }
            HapticService.success()
            showRescheduleSheet = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { dismiss() }
        } catch {
            actionError = error.localizedDescription
        }
        isRescheduling = false
    }

    // MARK: - Decryption

    @MainActor
    private func loadFullResultIfNeeded() async {
        if let existing = fullResult {
            syncFullResultIntoStore(existing)
            return
        }
        guard let accessToken = auth.currentAccessToken else { return }
        do {
            if let fetched = try await LabResultService.shared.fetchLabResult(
                labTestId: test.id,
                accessToken: accessToken
            ) {
                fullResult = fetched
                syncFullResultIntoStore(fetched)
            }
        } catch {}
    }

    @MainActor
    private func syncFullResultIntoStore(_ result: HMSLabResult) {
        if let idx = dataStore.labResults.firstIndex(where: { $0.id == result.id }) {
            dataStore.labResults[idx] = result
        } else {
            dataStore.labResults.insert(result, at: 0)
        }
    }

    @MainActor
    private func decryptResult() async {
        if fullResult == nil {
            await loadFullResultIfNeeded()
        }
        guard let result = fullResult ?? dataStore.labResults.first(where: { $0.labTestId == test.id }),
              result.isEncrypted,
              let ciphertextBase64 = result.resultCiphertext,
              let ciphertextData = Data(base64Encoded: ciphertextBase64),
              let userId = auth.currentUserId,
              let accessToken = auth.currentAccessToken
        else { return }

        // Determine which key column to use
        let keyString: String?
        if userId == result.patientId {
            keyString = result.patientKey
        } else if userId == result.prescribingDoctorId {
            keyString = result.doctorKey
        } else {
            keyString = result.labKey
        }

        guard let keyStr = keyString,
              let wrap = LabEncryptionHelper.decodeKeyWrap(keyStr)
        else {
            // No encrypted key for this user — fall through to legacy view if available
            decryptError = "encrypted_key_missing"
            return
        }

        isDecrypting = true
        do {
            // Decrypt on main actor (CryptoService is @MainActor)
            let decryptedData = try cryptoService.decryptFromRecipientWrap(
                ciphertext: ciphertextData,
                encryptedKeys: [userId: wrap],
                ourUserId: userId
            )

            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            var template = try decoder.decode(LabReportTemplate.self, from: decryptedData)
            // Remap flat single-section templates into proper named sections
            template = LabPanelLibrary.reorganizeSections(template, testName: test.testName)
            decryptedTemplate = template
            isDecrypting = false

            // Log patient_viewed audit event (once)
            if !hasLoggedView {
                hasLoggedView = true
                try? await LabResultService.shared.logAuditEvent(
                    labResultId: result.id,
                    labTestId: test.id,
                    patientId: result.patientId,
                    actorId: userId,
                    eventType: .patientViewed,
                    accessToken: accessToken
                )

                // Delete lab key after patient's first view
                if !result.labKeyDeleted {
                    try? await LabResultService.shared.deleteLabKey(
                        labResultId: result.id,
                        accessToken: accessToken
                    )
                    // Update local state
                    if let idx = dataStore.labResults.firstIndex(where: { $0.id == result.id }) {
                        dataStore.labResults[idx].labKeyDeletedAt = Date()
                        dataStore.labResults[idx].labKey = nil
                    }
                }

                // Status remains completed after patient view.
            }
        } catch {
            isDecrypting = false
            decryptError = "Could not decrypt: \(error.localizedDescription)"
        }
    }

    @MainActor
    private func loadPDF() async {
        if fullResult == nil {
            await loadFullResultIfNeeded()
        }
        guard let result = fullResult ?? dataStore.labResults.first(where: { $0.labTestId == test.id }),
              let storagePath = result.pdfStoragePath,
              let accessToken = auth.currentAccessToken,
              let userId = auth.currentUserId
        else {
            pdfError = "No PDF available or not signed in."
            return
        }

        pdfError = nil
        isLoadingPDF = true
        do {
            let encryptedData = try await LabResultService.shared.downloadFromStorage(
                path: storagePath, accessToken: accessToken
            )

            // Determine key
            let keyString: String?
            if userId == result.patientId { keyString = result.patientKey }
            else if userId == result.prescribingDoctorId { keyString = result.doctorKey }
            else { keyString = result.labKey }

            guard let keyStr = keyString,
                  let wrap = LabEncryptionHelper.decodeKeyWrap(keyStr)
            else {
                isLoadingPDF = false
                pdfError = "PDF encrypted — lab needs to re-upload with your key."
                return
            }

            let pdfData = try cryptoService.decryptFromRecipientWrap(
                ciphertext: encryptedData,
                encryptedKeys: [userId: wrap],
                ourUserId: userId
            )

            decryptedPDFData = pdfData

            // Write to temp file for QuickLook
            let tmpURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("\(test.id).pdf")
            try pdfData.write(to: tmpURL)
            pdfPreviewURL = tmpURL
            isLoadingPDF = false

            // Log doctor_viewed if doctor
            if userId == result.prescribingDoctorId {
                try? await LabResultService.shared.logAuditEvent(
                    labResultId: result.id,
                    labTestId: test.id,
                    patientId: result.patientId,
                    actorId: userId,
                    eventType: .doctorViewed,
                    accessToken: accessToken
                )
            }
        } catch {
            isLoadingPDF = false
            pdfError = "PDF load failed: \(error.localizedDescription)"
        }
    }

    @MainActor
    private func exportPDF() async {
        // Try attached PDF first
        let result = dataStore.labResults.first { $0.labTestId == test.id }
        if result?.pdfStoragePath != nil {
            if decryptedPDFData == nil { await loadPDF() }
            if let data = decryptedPDFData {
                let tmpURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("\(test.testName.replacingOccurrences(of: " ", with: "_"))_Report.pdf")
                try? data.write(to: tmpURL)
                dismiss()
                try? await Task.sleep(nanoseconds: 300_000_000)
                pdfExportService.sharePDF(url: tmpURL)
                return
            }
        }

        // Fallback: generate PDF from available data
        let doctor = dataStore.doctor(for: test.prescribingDoctorId)
        let dept = doctor.flatMap { dataStore.department(for: $0.departmentId) }
        if let url = await pdfExportService.generateLabResultPDF(
            labTest: test,
            patient: dataStore.currentPatient,
            doctor: doctor,
            department: dept
        ) {
            dismiss()
            try? await Task.sleep(nanoseconds: 300_000_000)
            pdfExportService.sharePDF(url: url)
        }
    }

    // MARK: - Load & Decrypt Doctor Notes

    @MainActor
    private func loadDoctorNotes() async {
        if fullResult == nil {
            await loadFullResultIfNeeded()
        }
        guard let result = fullResult ?? dataStore.labResults.first(where: { $0.labTestId == test.id }),
              let accessToken = auth.currentAccessToken,
              let userId = auth.currentUserId
        else { return }

        isLoadingNotes = true
        do {
            let notes = try await LabResultService.shared.fetchDoctorNotes(
                labResultId: result.id,
                accessToken: accessToken
            )
            doctorNotes = notes

            // Decrypt each note using patient's key
            for note in notes {
                guard let wrap = LabEncryptionHelper.decodeKeyWrap(note.patientKey),
                      let cipherData = Data(base64Encoded: note.noteCiphertext)
                else { continue }

                do {
                    let plainData = try cryptoService.decryptFromRecipientWrap(
                        ciphertext: cipherData,
                        encryptedKeys: [userId: wrap],
                        ourUserId: userId
                    )
                    if let text = String(data: plainData, encoding: .utf8) {
                        decryptedNotes[note.id] = text
                    }
                } catch {
                    // Skip notes that can't be decrypted
                }
            }
        } catch {
            // Silently fail — notes are supplementary
        }
        isLoadingNotes = false
    }
}

// MARK: - Lab Result Consent Banner

struct LabResultConsentBanner: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService

    let requests: [LabResultAccessRequest]
    @State private var showConsentSheet = false

    var body: some View {
        Button { showConsentSheet = true } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(Color.orange.opacity(0.15))
                        .frame(width: 40, height: 40)
                    Image(systemName: "person.badge.key.fill")
                        .foregroundStyle(.orange)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(requests.count) Lab Result Access Request\(requests.count > 1 ? "s" : "")")
                        .font(.subheadline.bold())
                    Text("Doctor\(requests.count > 1 ? "s are" : " is") requesting access to your results")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .padding(14)
            .background {
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color.orange.opacity(0.08))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.orange.opacity(0.3), lineWidth: 1))
            }
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showConsentSheet) {
            LabResultConsentSheet(requests: requests)
        }
    }
}

// MARK: - Consent Decision Sheet

struct LabResultConsentSheet: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService
    @Environment(\.dismiss) private var dismiss

    let requests: [LabResultAccessRequest]
    @State private var processing: UUID? = nil
    @State private var errorMessage: String? = nil

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // Header
                    VStack(spacing: 8) {
                        Image(systemName: "person.badge.key.fill")
                            .font(.system(size: 48))
                            .foregroundStyle(.orange.gradient)
                        Text("Lab Result Access Requests")
                            .font(.title3.bold())
                        Text("By default, only you can see your lab results. Approve to share a result with your doctor.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 30)
                    }
                    .padding(.top, 20)
                    .animateOnAppear(delay: 0)

                    if let err = errorMessage {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .padding(.horizontal, 20)
                    }

                    ForEach(requests) { request in
                        consentCard(request)
                            .padding(.horizontal, 20)
                    }

                    Spacer(minLength: 40)
                }
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Consent Requests")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private func consentCard(_ request: LabResultAccessRequest) -> some View {
        let doctor = dataStore.doctor(for: request.doctorId)
        let test = dataStore.labTests.first { $0.id == request.labTestId }

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ProfileAvatarView(initials: doctor?.initials ?? "?", size: 44, color: .teal)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Dr. \(doctor?.name ?? "Unknown Doctor")")
                        .font(.headline)
                    Text("Requesting: \(test?.testName ?? "Lab Result")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(request.requestedAt.relativeDateString)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                Spacer()
            }

            if let reason = request.reason, !reason.isEmpty {
                Text("Reason: \(reason)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color(.secondarySystemBackground)))
            }

            HStack(spacing: 12) {
                Button {
                    respond(to: request, approved: false)
                } label: {
                    HStack {
                        if processing == request.id {
                            ProgressView().tint(.red)
                        } else {
                            Image(systemName: "xmark")
                        }
                        Text("Deny")
                    }
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.regular)
                .buttonStyle(.glass)
                .tint(.red)
                .disabled(processing != nil)

                Button {
                    respond(to: request, approved: true)
                } label: {
                    HStack {
                        if processing == request.id {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: "checkmark")
                        }
                        Text("Approve")
                    }
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.regular)
                .buttonStyle(.glassProminent)
                .tint(.green)
                .disabled(processing != nil)
            }
        }
        .padding(16)
        .glassCard()
    }

    private func respond(to request: LabResultAccessRequest, approved: Bool) {
        guard let token = auth.currentAccessToken else { return }
        processing = request.id
        errorMessage = nil
        Task {
            do {
                try await LabResultService.shared.respondToAccessRequest(
                    requestId: request.id,
                    approved: approved,
                    accessToken: token
                )
                await MainActor.run {
                    dataStore.labResultAccessRequests.removeAll { $0.id == request.id }
                    processing = nil
                    if dataStore.labResultAccessRequests.isEmpty { dismiss() }
                }
            } catch {
                await MainActor.run {
                    processing = nil
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}

#Preview {
    PatientLabTestsView()
        .environmentObject(HMSDataStore())
        .environmentObject(AuthService())
}
