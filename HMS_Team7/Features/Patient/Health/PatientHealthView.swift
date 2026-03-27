//
//  PatientHealthView.swift
//  HMS
//
//  Hospital Management System — Unified Patient Health Hub
//  Combines Prescriptions, Lab Tests, Medication, Medical History, and Progression
//

import SwiftUI

struct PatientHealthView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var mlInsightService: MLInsightService
    @EnvironmentObject var reminderService: ReminderService
    @EnvironmentObject var pdfExportService: PDFExportService
    @EnvironmentObject var a11y: PatientAccessibilitySettings
    @EnvironmentObject var readAloudService: PatientReadAloudService
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    @State private var selectedSection: HealthSection = .overview
    @State private var showPrescriptionDetail = false
    @State private var selectedPrescription: HMSPrescription?
    @State private var selectedLabTest: HMSLabTest?
    @State private var showLabDetail = false
    @State private var showLabPrescriptionPicker = false
    @State private var showMedPrescriptionPicker = false
    @State private var showScanSheet = false
    @State private var showPrescriptionExport = false
    @State private var showShareReport = false

    // Subview filters (managed here so they can live in the toolbar)
    @State private var prescriptionFilter: PatientPrescriptionsView.PrescriptionFilter = .all
    @State private var labFilter: PatientLabTestsView.LabFilter = .all
    @State private var historyFilter: PatientMedicalHistoryView.HistoryFilter = .all
    @State private var medTab: PatientMedicationView.MedTab = .orders

    private let accentColor: Color = .blue

    enum HealthSection: String, CaseIterable {
        case overview = "Overview"
        case prescriptions = "Prescriptions"
        case labTests = "Lab Tests"
        case medication = "Medication"
        case history = "History"
        case progression = "Progression"

        var icon: String {
            switch self {
            case .overview: "heart.text.clipboard"
            case .prescriptions: "doc.text.fill"
            case .labTests: "testtube.2"
            case .medication: "pills.fill"
            case .history: "clock.fill"
            case .progression: "chart.line.uptrend.xyaxis"
            }
        }
    }

    private var shouldReduceMotion: Bool {
        systemReduceMotion || a11y.reduceMotionEnabled
    }

    private var currentSectionTitle: String {
        sectionTitle(selectedSection)
    }

    private var healthReadAloudSummary: String {
        let pid = dataStore.currentPatient.id
        let activeRx = dataStore.activePrescriptions.filter { $0.patientId == pid }.count
        let pendingTests = dataStore.labTests
            .filter { $0.patientId == pid && $0.status != .completed && $0.status != .cancelled }
            .count
        let activeOrders = dataStore.medicationOrders
            .filter { $0.patientId == pid && ($0.orderStatus == .placed || $0.orderStatus == .processing) }
            .count
        let adherence = reminderService.overallAdherencePercentage()

        return """
        This is your \(currentSectionTitle.lowercased()) summary.
        Health status: \(trendTitle(mlInsightService.overallStatus?.classification ?? .stable)).
        Active prescriptions: \(activeRx).
        Pending lab tests: \(pendingTests).
        Medication orders in progress: \(activeOrders).
        Medication routine: \(adherenceLabel(adherence)).
        """
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    sectionContent
                    Spacer(minLength: 40)
                }
                .padding(.top, 10)
            }
            .background {
                RadialGradient(colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)], center: .top, startRadius: 10, endRadius: 1000)
                    .ignoresSafeArea()
            }
            .navigationTitle(currentSectionTitle)
            .toolbar {
                // Leading: section picker
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        ForEach(HealthSection.allCases, id: \.self) { section in
                            Button {
                                withAnimation(.spring(response: 0.3)) { selectedSection = section }
                            } label: {
                                Label(sectionTitle(section), systemImage: section.icon)
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: selectedSection.icon)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption2)
                        }
                        .foregroundStyle(accentColor)
                    }
                    .patientTouchTarget()
                    .accessibilityLabel("Choose health section")
                }

                // Trailing: section-specific filter + actions
                ToolbarItemGroup(placement: .topBarTrailing) {
                    sectionFilterMenu
                    if a11y.readAloudEnabled {
                        Button {
                            readAloudService.toggle(healthReadAloudSummary)
                        } label: {
                            Image(systemName: readAloudService.isSpeaking ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        }
                        .patientTouchTarget()
                        .accessibilityLabel(readAloudService.isSpeaking ? "Stop reading health summary" : "Read health summary aloud")
                    }
                    sectionActionButton
                }
            }
            .sheet(item: $selectedPrescription) { rx in
                PatientPrescriptionDetailSheet(prescription: rx)
            }
            .sheet(isPresented: $showLabDetail) {
                if let test = selectedLabTest {
                    LabTestDetailSheet(test: test)
                }
            }
            .sheet(isPresented: $showScanSheet) {
                ScanDocumentSheet()
            }
            .sheet(isPresented: $showPrescriptionExport) {
                prescriptionExportSheet
            }
            .sheet(isPresented: $showShareReport) {
                healthReportSheet
            }
        }
    }

    // MARK: - Section Filter Menu

    @ViewBuilder
    private var sectionFilterMenu: some View {
        switch selectedSection {
        case .overview:
            EmptyView()
        case .prescriptions:
            Menu {
                Picker("Filter", selection: $prescriptionFilter) {
                    ForEach(PatientPrescriptionsView.PrescriptionFilter.allCases, id: \.self) { f in
                        Text(f.rawValue).tag(f)
                    }
                }
            } label: {
                Image(systemName: prescriptionFilter == .all
                      ? "line.3.horizontal.decrease.circle"
                      : "line.3.horizontal.decrease.circle.fill")
                .foregroundStyle(prescriptionFilter == .all ? .secondary : accentColor)
            }
            .patientTouchTarget()
        case .labTests:
            Menu {
                Picker("Filter", selection: $labFilter) {
                    ForEach(PatientLabTestsView.LabFilter.allCases, id: \.self) { f in
                        Text(f.rawValue).tag(f)
                    }
                }
            } label: {
                Image(systemName: labFilter == .all
                      ? "line.3.horizontal.decrease.circle"
                      : "line.3.horizontal.decrease.circle.fill")
                .foregroundStyle(labFilter == .all ? .secondary : accentColor)
            }
            .patientTouchTarget()
        case .medication:
            Menu {
                Picker("Tab", selection: $medTab) {
                    ForEach(PatientMedicationView.MedTab.allCases, id: \.self) { t in
                        Text(t.rawValue).tag(t)
                    }
                }
            } label: {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .foregroundStyle(accentColor)
            }
            .patientTouchTarget()
        case .history:
            Menu {
                Picker("Filter", selection: $historyFilter) {
                    ForEach(PatientMedicalHistoryView.HistoryFilter.allCases, id: \.self) { f in
                        Text(f.rawValue).tag(f)
                    }
                }
            } label: {
                Image(systemName: historyFilter == .all
                      ? "line.3.horizontal.decrease.circle"
                      : "line.3.horizontal.decrease.circle.fill")
                .foregroundStyle(historyFilter == .all ? .secondary : accentColor)
            }
            .patientTouchTarget()
        case .progression:
            EmptyView()
        }
    }

    // MARK: - Section Action Button

    @ViewBuilder
    private var sectionActionButton: some View {
        switch selectedSection {
        case .overview:
            EmptyView()
        case .prescriptions:
            Button { showPrescriptionExport = true } label: {
                Image(systemName: "square.and.arrow.up")
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(accentColor)
            }
            .patientTouchTarget()
        case .labTests:
            Button { showLabPrescriptionPicker = true } label: {
                Image(systemName: "testtube.2")
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(accentColor)
            }
            .patientTouchTarget()
        case .medication:
            Button { showMedPrescriptionPicker = true } label: {
                Image(systemName: "cart.badge.plus")
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(accentColor)
            }
            .patientTouchTarget()
        case .history:
            Button { showScanSheet = true } label: {
                Image(systemName: "doc.viewfinder")
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(accentColor)
            }
            .patientTouchTarget()
        case .progression:
            Button { showShareReport = true } label: {
                Image(systemName: "square.and.arrow.up")
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(accentColor)
            }
            .patientTouchTarget()
        }
    }

    // MARK: - Section Content

    @ViewBuilder
    private var sectionContent: some View {
        switch selectedSection {
        case .overview:
            overviewSection
        case .prescriptions:
            PatientPrescriptionsView(embedded: true, externalFilter: $prescriptionFilter)
        case .labTests:
            PatientLabTestsView(embedded: true, externalShowPicker: $showLabPrescriptionPicker, externalFilter: $labFilter)
        case .medication:
            PatientMedicationView(embedded: true, externalShowPicker: $showMedPrescriptionPicker, externalTab: $medTab)
        case .history:
            PatientMedicalHistoryView(embedded: true, externalFilter: $historyFilter)
        case .progression:
            PatientProgressionView(embedded: true)
        }
    }

    // MARK: - Overview Section

    private var overviewSection: some View {
        VStack(spacing: 20) {
            // Health Status Banner (qualitative, no score)
            healthBanner
                .animateOnAppear(delay: 0.1)

            // Quick Stats Grid (2x2)
            quickStatsGrid
                .animateOnAppear(delay: 0.15)

            // Quick Actions
            quickActionsRow
                .animateOnAppear(delay: 0.2)

            // Recent Activity
            recentActivitySection
                .animateOnAppear(delay: 0.25)
        }
    }

    // MARK: - Health Banner

    private var healthBanner: some View {
        let status = mlInsightService.overallStatus
        let trend = status?.classification ?? .stable

        return Button {
            withAnimation(.spring(response: 0.3)) { selectedSection = .progression }
        } label: {
            HStack(spacing: 16) {
                ZStack {
                    Circle()
                        .fill(trendColor(trend).opacity(0.15))
                        .frame(width: 56, height: 56)
                    Image(systemName: trendIcon(trend))
                        .font(.title2)
                        .foregroundStyle(trendColor(trend).gradient)
                        .symbolEffect(.pulse, options: .repeating, value: !shouldReduceMotion && trend == .needsAttention)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(trendTitle(trend))
                        .font(.headline)
                        .foregroundStyle(.primary)

                    Text(status?.summary ?? "Tap to view your health insights and progression trends.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                Spacer(minLength: 0)

                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(.tertiary)
            }
            .glassCard()
            .padding(.horizontal, 20)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(trendTitle(trend)). \(status?.summary ?? "Tap to view your health insights and progression trends.")")
        .accessibilityHint("Opens progression and health insights.")
    }

    // MARK: - Quick Stats Grid

    private var quickStatsGrid: some View {
        let pid = dataStore.currentPatient.id
        let activeRx = dataStore.activePrescriptions.filter { $0.patientId == pid }.count
        let pendingTests = dataStore.labTests
            .filter { $0.patientId == pid && $0.status != .completed && $0.status != .cancelled }
            .count
        let activeOrders = dataStore.medicationOrders
            .filter { $0.patientId == pid && ($0.orderStatus == .placed || $0.orderStatus == .processing) }
            .count
        let adherence = reminderService.overallAdherencePercentage()

        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            overviewStatTile(
                icon: "doc.text.fill",
                label: "Prescriptions",
                value: "\(activeRx) active",
                color: .teal,
                section: .prescriptions
            )
            overviewStatTile(
                icon: "testtube.2",
                label: "Lab Tests",
                value: pendingTests == 0 ? "All clear" : "\(pendingTests) pending",
                color: .indigo,
                section: .labTests
            )
            overviewStatTile(
                icon: "pills.fill",
                label: "Medications",
                value: activeOrders == 0 ? "None pending" : "\(activeOrders) in progress",
                color: .orange,
                section: .medication
            )
            overviewStatTile(
                icon: "heart.fill",
                label: "Adherence",
                value: adherenceLabel(adherence),
                color: adherenceColor(adherence),
                section: .progression
            )
        }
        .padding(.horizontal, 20)
    }

    private func overviewStatTile(icon: String, label: String, value: String, color: Color, section: HealthSection) -> some View {
        Button {
            withAnimation(.spring(response: 0.3)) { selectedSection = section }
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(color.opacity(0.12))
                        .frame(width: 36, height: 36)
                    Image(systemName: icon)
                        .font(.subheadline)
                        .foregroundStyle(color.gradient)
                }

                Text(label)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text(value)
                    .font(.subheadline.bold())
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard()
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value)")
        .accessibilityHint("Opens the \(sectionTitle(section)) section.")
    }

    // MARK: - Quick Actions

    private var quickActionsRow: some View {
        VStack(alignment: .leading, spacing: 12) {
                Text("Quick Actions")
                    .font(.subheadline.bold())
                .padding(.horizontal, 20)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    quickActionButton(icon: "testtube.2", label: "Book Lab Test", color: .indigo) {
                        withAnimation(.spring(response: 0.3)) {
                            selectedSection = .labTests
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                                showLabPrescriptionPicker = true
                            }
                        }
                    }
                    quickActionButton(icon: "cart.badge.plus", label: a11y.copy("Order Meds", plain: "Order Medicine"), color: .orange) {
                        withAnimation(.spring(response: 0.3)) {
                            selectedSection = .medication
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                                showMedPrescriptionPicker = true
                            }
                        }
                    }
                    quickActionButton(icon: "doc.viewfinder", label: "Scan Record", color: .teal) {
                        showScanSheet = true
                    }
                    quickActionButton(icon: "square.and.arrow.up", label: a11y.copy("Export Rx", plain: "Share Prescription"), color: .blue) {
                        showPrescriptionExport = true
                    }
                }
                .padding(.horizontal, 20)
            }
        }
    }

    private func quickActionButton(icon: String, label: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(color.opacity(0.12))
                        .frame(width: 48, height: 48)
                    Image(systemName: icon)
                        .font(.body)
                        .foregroundStyle(color.gradient)
                }
                Text(label)
                    .font(.caption2.bold())
                    .foregroundStyle(.primary)
            }
            .frame(width: 80)
        }
        .buttonStyle(.plain)
        .patientTouchTarget()
        .accessibilityLabel(label)
        .accessibilityHint(healthQuickActionHint(for: label))
    }

    // MARK: - Recent Activity

    private var recentActivitySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Recent Activity")
                    .font(.subheadline.bold())
                Spacer()
                Button {
                    withAnimation(.spring(response: 0.3)) { selectedSection = .history }
                } label: {
                    Text("View All")
                        .font(.caption.bold())
                        .foregroundStyle(accentColor)
                }
            }
            .padding(.horizontal, 20)

            VStack(spacing: 0) {
                let events = buildRecentEvents()
                if events.isEmpty {
                    HStack(spacing: 10) {
                        Image(systemName: "clock.badge.checkmark")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                        Text("No recent activity")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                } else {
                    ForEach(Array(events.prefix(4).enumerated()), id: \.offset) { index, event in
                        HStack(spacing: 14) {
                            // Timeline dot + line
                            VStack(spacing: 0) {
                                Circle()
                                    .fill(event.color.gradient)
                                    .frame(width: 10, height: 10)
                                if index < min(events.count, 4) - 1 {
                                    Rectangle()
                                        .fill(Color.gray.opacity(0.2))
                                        .frame(width: 1.5)
                                        .frame(maxHeight: .infinity)
                                }
                            }
                            .frame(width: 10)

                            ZStack {
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(event.color.opacity(0.1))
                                    .frame(width: 32, height: 32)
                                Image(systemName: event.icon)
                                    .font(.caption)
                                    .foregroundStyle(event.color.gradient)
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                Text(event.title)
                                    .font(.caption.bold())
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(event.subtitle)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }

                            Spacer()

                            Text(event.timeAgo)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 8)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(event.title). \(event.subtitle). \(event.timeAgo).")
                    }
                }
            }
            .glassCard()
            .padding(.horizontal, 20)
        }
    }

    private func healthQuickActionHint(for label: String) -> String {
        switch label {
        case "Book Lab Test":
            return "Opens the lab test booking flow."
        case "Order Meds", "Order Medicine":
            return "Opens medication ordering."
        case "Scan Record":
            return "Opens document scanning."
        case "Export Rx", "Share Prescription":
            return "Opens prescription sharing."
        default:
            return "Activates this action."
        }
    }

    // MARK: - Prescription Export Sheet

    private var prescriptionExportSheet: some View {
        NavigationStack {
            let myPrescriptions = dataStore.activePrescriptions
            List {
                if myPrescriptions.isEmpty {
                    ContentUnavailableView("No Prescriptions", systemImage: "doc.text", description: Text("You have no active prescriptions to export."))
                } else {
                    ForEach(myPrescriptions, id: \.id) { rx in
                        let doctor = dataStore.doctor(for: rx.doctorId)
                        let dept = doctor.flatMap { dataStore.department(for: $0.departmentId) }
                        Button {
                            Task {
                                if let url = await pdfExportService.generatePrescriptionPDF(
                                    prescription: rx,
                                    patient: dataStore.currentPatient,
                                    doctor: doctor,
                                    department: dept,
                                    medicationOrders: dataStore.medicationOrders.filter { $0.prescriptionId == rx.id },
                                    linkedLabTests: dataStore.labTests.filter { $0.prescriptionId == rx.id }
                                ) {
                                    showPrescriptionExport = false
                                    try? await Task.sleep(nanoseconds: 300_000_000)
                                    pdfExportService.sharePDF(url: url)
                                }
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "doc.text.fill")
                                    .foregroundStyle(.teal)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Prescription v\(rx.version)")
                                        .font(.subheadline.bold())
                                    Text("Dr. \(doctor?.name ?? "Unknown") · \(rx.createdAt.mediumDateString)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "square.and.arrow.up")
                                    .font(.caption)
                                    .foregroundStyle(.blue)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("Export Prescription")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { showPrescriptionExport = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - Health Report Sheet

    private var healthReportSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    let status = mlInsightService.overallStatus
                    let adherence = reminderService.overallAdherencePercentage()
                    let pid = dataStore.currentPatient.id
                    let activeRx = dataStore.activePrescriptions.filter { $0.patientId == pid }.count
                    let pendingTests = dataStore.labTests
                        .filter { $0.patientId == pid && $0.status != .completed && $0.status != .cancelled }.count

                    VStack(spacing: 12) {
                        Image(systemName: "heart.text.clipboard.fill")
                            .font(.largeTitle)
                            .foregroundStyle(.blue.gradient)
                        Text("Health Summary")
                            .font(.title3.bold())
                        Text(Date().formatted(date: .long, time: .omitted))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 20)

                    VStack(alignment: .leading, spacing: 12) {
                        reportRow(label: "Status", value: (status?.classification ?? .stable).rawValue, icon: "heart.fill")
                        Divider()
                        reportRow(label: "Active Prescriptions", value: "\(activeRx)", icon: "doc.text.fill")
                        Divider()
                        reportRow(label: "Pending Lab Tests", value: "\(pendingTests)", icon: "testtube.2")
                        Divider()
                        reportRow(label: "Medication Adherence", value: adherenceLabel(adherence), icon: "pills.fill")
                        if let summary = status?.summary {
                            Divider()
                            Text(summary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(.top, 4)
                        }
                    }
                    .padding()
                    .glassCard()
                    .padding(.horizontal, 20)

                    Button {
                        showShareReport = false
                        let text = buildShareableReport()
                        let activityVC = UIActivityViewController(activityItems: [text], applicationActivities: nil)
                        if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
                           let window = scene.windows.first,
                           let rootVC = window.rootViewController {
                            if let popover = activityVC.popoverPresentationController {
                                popover.sourceView = rootVC.view
                                popover.sourceRect = CGRect(x: rootVC.view.bounds.midX, y: rootVC.view.bounds.midY, width: 0, height: 0)
                                popover.permittedArrowDirections = []
                            }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                                rootVC.present(activityVC, animated: true)
                            }
                        }
                    } label: {
                        Label("Share Report", systemImage: "square.and.arrow.up")
                            .font(.subheadline.bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .foregroundStyle(.white)
                            .background(accentColor.gradient, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .padding(.horizontal, 20)
                }
            }
            .navigationTitle("Health Report")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { showShareReport = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func sectionTitle(_ section: HealthSection) -> String {
        switch section {
        case .overview:
            return "Overview"
        case .prescriptions:
            return a11y.copy("Prescriptions", plain: "Medicines")
        case .labTests:
            return a11y.copy("Lab Tests", plain: "Test Results")
        case .medication:
            return a11y.copy("Medication", plain: "Medicine Orders")
        case .history:
            return a11y.copy("History", plain: "Records")
        case .progression:
            return a11y.copy("Progression", plain: "Trends")
        }
    }

    private func reportRow(label: String, value: String, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.subheadline)
                .foregroundStyle(accentColor)
                .frame(width: 24)
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.subheadline.bold())
        }
    }

    private func buildShareableReport() -> String {
        let status = mlInsightService.overallStatus
        let adherence = reminderService.overallAdherencePercentage()
        let pid = dataStore.currentPatient.id
        let activeRx = dataStore.activePrescriptions.filter { $0.patientId == pid }.count
        let pendingTests = dataStore.labTests
            .filter { $0.patientId == pid && $0.status != .completed && $0.status != .cancelled }.count

        return """
        Health Report — \(Date().formatted(date: .long, time: .omitted))
        Patient: \(auth.currentUserName)

        Status: \((status?.classification ?? .stable).rawValue)
        Active Prescriptions: \(activeRx)
        Pending Lab Tests: \(pendingTests)
        Medication Adherence: \(adherenceLabel(adherence))

        \(status?.summary ?? "")

        Generated by HMS
        """
    }

    // MARK: - Recent Events Builder

    private struct RecentEvent {
        let icon: String
        let title: String
        let subtitle: String
        let timeAgo: String
        let color: Color
        let date: Date
    }

    private func buildRecentEvents() -> [RecentEvent] {
        var events: [RecentEvent] = []

        // Recent prescriptions
        let myRx = dataStore.prescriptions
            .filter { $0.patientId == dataStore.currentPatient.id }
            .sorted { $0.createdAt > $1.createdAt }
        for rx in myRx.prefix(2) {
            let doctor = dataStore.doctor(for: rx.doctorId)
            events.append(RecentEvent(
                icon: "doc.text.fill",
                title: "Prescription v\(rx.version)",
                subtitle: "Dr. \(doctor?.name ?? "Unknown")",
                timeAgo: rx.createdAt.timeAgoString,
                color: .teal,
                date: rx.createdAt
            ))
        }

        // Recent lab tests
        let myTests = dataStore.labTests
            .filter { $0.patientId == dataStore.currentPatient.id }
            .sorted { $0.scheduledDate > $1.scheduledDate }
        for test in myTests.prefix(2) {
            events.append(RecentEvent(
                icon: "testtube.2",
                title: test.testName,
                subtitle: test.status.rawValue.replacingOccurrences(of: "_", with: " ").capitalized,
                timeAgo: test.scheduledDate.timeAgoString,
                color: .indigo,
                date: test.scheduledDate
            ))
        }

        // Recent medication orders
        let myOrders = dataStore.medicationOrders
            .filter { $0.patientId == dataStore.currentPatient.id }
            .sorted { $0.createdAt > $1.createdAt }
        for order in myOrders.prefix(2) {
            events.append(RecentEvent(
                icon: "pills.fill",
                title: order.medicationName,
                subtitle: order.orderStatus.rawValue.capitalized,
                timeAgo: order.createdAt.timeAgoString,
                color: .orange,
                date: order.createdAt
            ))
        }

        return events.sorted { $0.date > $1.date }
    }

    // MARK: - Helpers

    private func trendIcon(_ trend: HealthTrend) -> String {
        switch trend {
        case .improving: "heart.fill"
        case .stable: "heart.text.clipboard.fill"
        case .needsAttention: "exclamationmark.heart.fill"
        }
    }

    private func trendColor(_ trend: HealthTrend) -> Color {
        a11y.healthTrendColor(trend)
    }

    private func trendTitle(_ trend: HealthTrend) -> String {
        switch trend {
        case .improving: "Looking Great"
        case .stable: "All Steady"
        case .needsAttention: "Needs Attention"
        }
    }

    private func labStatusColor(_ status: LabTestStatus) -> Color {
        switch status {
        case .pending: .blue
        case .processing: .purple
        case .completed: .green
        case .cancelled: .red
        }
    }

    private func adherenceColor(_ percentage: Double) -> Color {
        switch percentage {
        case 80...: .green
        case 50..<80: .orange
        default: .red
        }
    }

    private func adherenceLabel(_ percentage: Double) -> String {
        switch percentage {
        case 90...: "Excellent"
        case 75..<90: "Good"
        case 50..<75: "Needs Improvement"
        default: "Low"
        }
    }
}

#Preview {
    PatientHealthView()
        .environmentObject(HMSDataStore())
        .environmentObject(AuthService())
        .environmentObject(MLInsightService())
        .environmentObject(ReminderService(database: MockDatabaseService()))
        .environmentObject(PDFExportService())
}
