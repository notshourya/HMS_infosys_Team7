//
//  LabContentView.swift
//  HMS
//
//  Hospital Management System — Lab Staff TabView Shell
//

import SwiftUI

struct LabContentView: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var dataStore: HMSDataStore

    @State private var selectedTab: LabTab = .dashboard

    enum LabTab: String {
        case dashboard, orders, results, auditLog, settings

        var title: String {
            switch self {
            case .dashboard: "Dashboard"
            case .orders:    "Orders"
            case .results:   "Results"
            case .auditLog:  "Audit Log"
            case .settings:  "Settings"
            }
        }

        var icon: String {
            switch self {
            case .dashboard: "testtube.2"
            case .orders:    "list.clipboard.fill"
            case .results:   "doc.text.fill"
            case .auditLog:  "list.bullet.clipboard.fill"
            case .settings:  "gearshape.fill"
            }
        }
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab(LabTab.dashboard.title, systemImage: LabTab.dashboard.icon, value: .dashboard) {
                LabDashboardView()
            }

            Tab(LabTab.orders.title, systemImage: LabTab.orders.icon, value: .orders) {
                LabOrdersView()
            }

            Tab(LabTab.results.title, systemImage: LabTab.results.icon, value: .results) {
                LabResultsView()
            }

            Tab(LabTab.auditLog.title, systemImage: LabTab.auditLog.icon, value: .auditLog) {
                LabAuditLogView()
            }

            Tab(LabTab.settings.title, systemImage: LabTab.settings.icon, value: .settings) {
                LabSettingsView()
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tint(.purple)
    }
}

// MARK: - Lab Dashboard

struct LabDashboardView: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var dataStore: HMSDataStore

    private let accentColor: Color = .purple

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Lab Dashboard")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        Text(auth.currentUserName)
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            DashboardStatPill(icon: "clock.fill", label: "Pending", value: "\(dataStore.labTests.filter { $0.status == .booked }.count)", color: .orange)
                            DashboardStatPill(icon: "arrow.triangle.2.circlepath", label: "In Progress", value: "\(dataStore.labTests.filter { $0.status == .processing || $0.status == .sampleCollected }.count)", color: .blue)
                            DashboardStatPill(icon: "checkmark.circle.fill", label: "Completed", value: "\(dataStore.labTests.filter { $0.status == .delivered || $0.status == .resultsReady }.count)", color: .green)
                            DashboardStatPill(icon: "exclamationmark.triangle.fill", label: "Total", value: "\(dataStore.labTests.count)", color: .purple)
                        }
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.1)

                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: "Quick Actions", icon: "bolt.fill")
                            .padding(.horizontal, 20)

                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                            labAction(icon: "barcode.viewfinder", title: "Scan Sample", color: .purple)
                            labAction(icon: "doc.text.fill", title: "Enter Results", color: .blue)
                            labAction(icon: "printer.fill", title: "Print Report", color: .teal)
                            labAction(icon: "chart.xyaxis.line", title: "QC Dashboard", color: .orange)
                        }
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.2)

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
            .navigationTitle("Dashboard")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    @ViewBuilder
    private func labAction(icon: String, title: String, color: Color) -> some View {
        Button { HapticService.selection() } label: {
            VStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(color.gradient)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.caption.bold())
                    .foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            .glassCard()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

// MARK: - Lab Orders View

struct LabOrdersView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService

    @State private var selectedFilter: LabOrderFilter = .all
    private let accentColor: Color = .purple

    enum LabOrderFilter: String, CaseIterable {
        case all = "All"
        case booked = "Booked"
        case collected = "Collected"
        case processing = "Processing"
        case ready = "Ready"
    }

    private var filteredTests: [HMSLabTest] {
        let sorted = dataStore.labTests.sorted { $0.scheduledDate > $1.scheduledDate }
        switch selectedFilter {
        case .all: return sorted
        case .booked: return sorted.filter { $0.status == .booked }
        case .collected: return sorted.filter { $0.status == .sampleCollected }
        case .processing: return sorted.filter { $0.status == .processing }
        case .ready: return sorted.filter { $0.status == .resultsReady || $0.status == .delivered }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // Filter pills
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(LabOrderFilter.allCases, id: \.self) { filter in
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
                    .animateOnAppear(delay: 0)

                    if filteredTests.isEmpty {
                        EmptyStateView(
                            icon: "list.clipboard.fill",
                            title: "No Orders",
                            message: "No lab orders match the selected filter."
                        )
                        .padding(.top, 30)
                    } else {
                        LazyVStack(spacing: 12) {
                            ForEach(Array(filteredTests.enumerated()), id: \.element.id) { index, test in
                                labOrderCard(test)
                                    .animateOnAppear(delay: 0.05 + Double(index) * 0.05)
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
            .navigationTitle("Orders")
        }
    }

    @ViewBuilder
    private func labOrderCard(_ test: HMSLabTest) -> some View {
        let patient = dataStore.patient(for: test.patientId)
        let doctor = dataStore.doctor(for: test.prescribingDoctorId)

        VStack(spacing: 0) {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(labStatusColor(test.status).opacity(0.15))
                        .frame(width: 44, height: 44)
                    Image(systemName: labStatusIcon(test.status))
                        .font(.body)
                        .foregroundStyle(labStatusColor(test.status).gradient)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(test.testName)
                        .font(.headline)
                    Text("Patient: \(patient?.name ?? "Unknown")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("Dr. \(doctor?.name ?? "Unknown")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 4) {
                    Text(test.status.rawValue.replacingOccurrences(of: "_", with: " ").capitalized)
                        .font(.caption2.bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .foregroundStyle(labStatusColor(test.status))
                        .background(Capsule().fill(labStatusColor(test.status).opacity(0.15)))
                    Label(test.collectionType == .home ? "Home" : "Lab", systemImage: test.collectionType == .home ? "house.fill" : "building.2.fill")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(14)

            // Action buttons based on status
            if test.status == .booked || test.status == .sampleCollected {
                Divider()
                HStack(spacing: 12) {
                    if test.status == .booked {
                        Button {
                            updateLabTestStatus(test, to: .sampleCollected)
                        } label: {
                            Label("Collect Sample", systemImage: "testtube.2")
                                .font(.caption.bold())
                        }
                        .buttonStyle(.bordered)
                        .tint(.purple)
                    } else if test.status == .sampleCollected {
                        Button {
                            updateLabTestStatus(test, to: .processing)
                        } label: {
                            Label("Start Processing", systemImage: "gearshape.2.fill")
                                .font(.caption.bold())
                        }
                        .buttonStyle(.bordered)
                        .tint(.blue)
                    }
                    Spacer()
                    Text(test.scheduledDate.mediumDateString)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
        .glassCard()
        .accessibilityElement(children: .combine)
        .accessibilityLabel({
            let patientName = patient?.name ?? "Unknown"
            let doctorName = doctor?.name ?? "Unknown"
            let statusText = test.status.rawValue.replacingOccurrences(of: "_", with: " ")
            return "\(test.testName), patient: \(patientName), Dr. \(doctorName), status: \(statusText)"
        }())
    }

    private func labStatusColor(_ status: LabTestStatus) -> Color {
        switch status {
        case .booked: .blue
        case .sampleCollected: .orange
        case .processing: .purple
        case .resultsReady: .green
        case .delivered: .teal
        case .deleted: .gray
        }
    }

    private func labStatusIcon(_ status: LabTestStatus) -> String {
        switch status {
        case .booked: "clock.fill"
        case .sampleCollected: "testtube.2"
        case .processing: "gearshape.2.fill"
        case .resultsReady: "checkmark.seal.fill"
        case .delivered: "checkmark.circle.fill"
        case .deleted: "trash.fill"
        }
    }

    private func updateLabTestStatus(_ test: HMSLabTest, to newStatus: LabTestStatus) {
        withAnimation(.spring(response: 0.3)) {
            if let idx = dataStore.labTests.firstIndex(where: { $0.id == test.id }) {
                dataStore.labTests[idx].status = newStatus
                dataStore.labTests[idx].updatedAt = Date()
            }
        }
        if let token = auth.currentAccessToken {
            Task {
                await dataStore.updateLabTestStatusRemote(
                    accessToken: token,
                    labTestId: test.id,
                    status: newStatus
                )
            }
        }
    }
}

// MARK: - Lab Results View

struct LabResultsView: View {
    @EnvironmentObject var dataStore: HMSDataStore

    @State private var showUploadSheet = false
    @State private var selectedTestForUpload: HMSLabTest?
    private let accentColor: Color = .purple

    private var completedTests: [HMSLabTest] {
        dataStore.labTests
            .filter { $0.status == .resultsReady || $0.status == .delivered }
            .sorted { $0.scheduledDate > $1.scheduledDate }
    }

    private var processingTests: [HMSLabTest] {
        dataStore.labTests
            .filter { $0.status == .processing }
            .sorted { $0.scheduledDate > $1.scheduledDate }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // Stats
                    HStack(spacing: 12) {
                        DashboardStatPill(icon: "gearshape.2.fill", label: "Processing", value: "\(processingTests.count)", color: .purple)
                        DashboardStatPill(icon: "checkmark.seal.fill", label: "Ready", value: "\(completedTests.count)", color: .green)
                    }
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0)

                    // Processing section
                    if !processingTests.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader(title: "In Processing", icon: "gearshape.2.fill")
                                .padding(.horizontal, 20)

                            ForEach(Array(processingTests.enumerated()), id: \.element.id) { index, test in
                                resultCard(test, showUpload: true)
                                    .animateOnAppear(delay: 0.1 + Double(index) * 0.05)
                            }
                        }
                    }

                    // Completed section
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: "Completed Results", icon: "checkmark.seal.fill")
                            .padding(.horizontal, 20)

                        if completedTests.isEmpty {
                            EmptyStateView(
                                icon: "doc.text.fill",
                                title: "No Results",
                                message: "Completed lab results will appear here."
                            )
                        } else {
                            ForEach(Array(completedTests.enumerated()), id: \.element.id) { index, test in
                                resultCard(test, showUpload: false)
                                    .animateOnAppear(delay: 0.15 + Double(index) * 0.05)
                            }
                        }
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
            .navigationTitle("Results")
            .sheet(item: $selectedTestForUpload) { test in
                LabResultUploadView(labTest: test)
            }
        }
    }

    @ViewBuilder
    private func resultCard(_ test: HMSLabTest, showUpload: Bool) -> some View {
        let patient = dataStore.patient(for: test.patientId)

        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(systemName: test.status == .delivered ? "checkmark.circle.fill" : "doc.text.fill")
                    .font(.title3)
                    .foregroundStyle(test.status == .delivered ? Color.teal.gradient : Color.purple.gradient)
                    .frame(width: 36)

                VStack(alignment: .leading, spacing: 4) {
                    Text(test.testName)
                        .font(.headline)
                    Text("Patient: \(patient?.name ?? "Unknown")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(test.scheduledDate.mediumDateString)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }

                Spacer()

                if test.sendToDoctor {
                    VStack(spacing: 2) {
                        Image(systemName: "paperplane.fill")
                            .font(.caption)
                        Text("Auto-send")
                            .font(.caption2)
                    }
                    .foregroundStyle(.teal)
                }
            }
            .padding(14)

            if showUpload {
                Divider()
                Button {
                    selectedTestForUpload = test
                } label: {
                    HStack {
                        Image(systemName: "square.and.arrow.up.fill")
                        Text("Upload Results")
                            .font(.caption.bold())
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                }
                .foregroundStyle(accentColor)
            }
        }
        .glassCard()
        .padding(.horizontal, 20)
    }
}

// MARK: - Lab Settings View

struct LabSettingsView: View {
    @EnvironmentObject var auth: AuthService
    @State private var showSignOutConfirmation = false
    private let accentColor: Color = .purple

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    VStack(spacing: 14) {
                        ProfileAvatarView(
                            initials: String(auth.currentUserName.prefix(2)).uppercased(),
                            size: 80,
                            color: accentColor
                        )
                        Text(auth.currentUserName)
                            .font(.title2.bold())
                        Text("Lab Technician")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 20)
                    .padding(.bottom, 8)
                    .animateOnAppear(delay: 0)

                    VStack(alignment: .leading, spacing: 4) {
                        SectionHeader(title: "Lab Settings", icon: "testtube.2")
                            .padding(.horizontal, 20)
                        VStack(spacing: 0) {
                            SettingsRow(icon: "person.text.rectangle", title: "Profile", color: .purple)
                            Divider().padding(.leading, 52)
                            SettingsRow(icon: "bell.badge.fill", title: "Notifications", color: .orange)
                            Divider().padding(.leading, 52)
                            SettingsRow(icon: "qrcode.viewfinder", title: "Scanner Settings", color: .blue)
                        }
                        .glassCard()
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.1)

                    Button(role: .destructive) {
                        showSignOutConfirmation = true
                    } label: {
                        HStack {
                            Image(systemName: "rectangle.portrait.and.arrow.right")
                            Text("Sign Out").font(.headline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glassProminent)
                    .tint(Color.red.gradient)
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0.2)

                    Text("HMS v1.0.0 • Lab Portal")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .padding(.bottom, 40)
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
            .navigationTitle("Settings")
            .confirmationDialog("Sign out?", isPresented: $showSignOutConfirmation, titleVisibility: .visible) {
                Button("Sign Out", role: .destructive) { auth.triggerSignOut() }
            }
        }
    }
}

#Preview {
    LabContentView()
        .environmentObject(AuthService())
        .environmentObject(HMSDataStore())
}
