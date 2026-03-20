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
        case dashboard, orders, auditLog, settings

        var title: String {
            switch self {
            case .dashboard: "Dashboard"
            case .orders:    "Orders"
            case .auditLog:  "Audit Log"
            case .settings:  "Settings"
            }
        }

        var icon: String {
            switch self {
            case .dashboard: "testtube.2"
            case .orders:    "list.clipboard.fill"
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
                            DashboardStatPill(icon: "clock.fill", label: "Pending", value: "\(dataStore.labTests.filter { $0.status == .pending }.count)", color: .orange)
                            DashboardStatPill(icon: "arrow.triangle.2.circlepath", label: "Accepted", value: "\(dataStore.labTests.filter { $0.status == .processing }.count)", color: .blue)
                            DashboardStatPill(icon: "xmark.circle.fill", label: "Cancelled", value: "\(dataStore.labTests.filter { $0.status == .cancelled }.count)", color: .red)
                            DashboardStatPill(icon: "exclamationmark.triangle.fill", label: "Total", value: "\(dataStore.labTests.count)", color: .purple)
                        }
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.1)

                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: "Queue Focus", icon: "bolt.fill")
                            .padding(.horizontal, 20)

                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                            labAction(icon: "list.clipboard.fill", title: "Review Requests", color: .purple)
                            labAction(icon: "checkmark.circle.fill", title: "Accept Next", color: .blue)
                            labAction(icon: "xmark.circle.fill", title: "Cancel Request", color: .red)
                            labAction(icon: "clock.badge.exclamationmark", title: "Priority Queue", color: .orange)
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

    @State private var selectedRequest: LabTestRequestDetail?
    @State private var acceptingRequestId: UUID?
    @State private var cancellingRequestId: UUID?
    @State private var errorMessage: String?
    private let accentColor: Color = .purple

    private var requestService: LabTestRequestService {
        LabTestRequestService(dataStore: dataStore)
    }

    private var pendingRequests: [LabTestRequestDetail] {
        requestService.pendingRequests()
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 12) {
                            DashboardStatPill(
                                icon: "clock.badge.exclamationmark",
                                label: "Pending",
                                value: "\(pendingRequests.count)",
                                color: .orange
                            )
                            DashboardStatPill(
                                icon: "exclamationmark.triangle.fill",
                                label: "High",
                                value: "\(pendingRequests.filter { $0.urgency == .high }.count)",
                                color: .red
                            )
                        }
                        .padding(.horizontal, 20)

                        Text("Incoming laboratory requests are shown here. Select a request to review the patient, test type, and urgency before accepting it.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0)

                    if pendingRequests.isEmpty {
                        EmptyStateView(
                            icon: "list.clipboard.fill",
                            title: "No Pending Requests",
                            message: "Incoming lab test requests will appear here when they are assigned to the laboratory."
                        )
                        .padding(.top, 30)
                    } else {
                        LazyVStack(spacing: 12) {
                            ForEach(Array(pendingRequests.enumerated()), id: \.element.id) { index, request in
                                pendingRequestCard(request)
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
            .navigationTitle("Incoming Requests")
            .sheet(item: $selectedRequest) { request in
                LabRequestDetailSheet(
                    request: request,
                    isAccepting: acceptingRequestId == request.id,
                    isCancelling: cancellingRequestId == request.id,
                    onAccept: { accept(request) },
                    onCancel: { cancel(request) }
                )
            }
            .alert("Unable to update request", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK") { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    @ViewBuilder
    private func pendingRequestCard(_ request: LabTestRequestDetail) -> some View {
        Button {
            selectedRequest = request
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(request.urgency.color.opacity(0.15))
                        .frame(width: 44, height: 44)
                    Image(systemName: "testtube.2")
                        .font(.body)
                        .foregroundStyle(request.urgency.color.gradient)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(request.labTest.testName)
                        .font(.headline)
                    Text("Patient: \(request.patientName)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(request.labTest.createdAt.mediumDateString)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 4) {
                    urgencyBadge(request.urgency)
                    Text("Pending")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(14)
        }
        .glassCard()
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel({
            "\(request.labTest.testName), patient: \(request.patientName), urgency: \(request.urgency.displayName)"
        }())
    }

    @ViewBuilder
    private func urgencyBadge(_ urgency: LabTestUrgency) -> some View {
        Text(urgency.displayName)
            .font(.caption2.bold())
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .foregroundStyle(urgency.color)
            .background(Capsule().fill(urgency.color.opacity(0.15)))
    }

    private func accept(_ request: LabTestRequestDetail) {
        guard acceptingRequestId == nil, cancellingRequestId == nil else { return }
        acceptingRequestId = request.id

        Task {
            guard let token = auth.currentAccessToken else {
                await MainActor.run {
                    acceptingRequestId = nil
                    errorMessage = "Your session expired. Please sign in again and retry."
                }
                return
            }

            do {
                let acceptedAt = Date()
                try await LabResultService.shared.updateLabTestStatus(
                    labTestId: request.id,
                    status: .processing,
                    accessToken: token,
                    acceptedByLabStaffId: auth.currentUserId,
                    acceptedAt: acceptedAt
                )

                await MainActor.run {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        if let idx = dataStore.labTests.firstIndex(where: { $0.id == request.id }) {
                            dataStore.labTests[idx].status = .processing
                            dataStore.labTests[idx].acceptedByLabStaffId = auth.currentUserId
                            dataStore.labTests[idx].acceptedAt = acceptedAt
                            dataStore.labTests[idx].updatedAt = Date()
                        }
                        selectedRequest = nil
                    }
                    acceptingRequestId = nil
                }
            } catch {
                await MainActor.run {
                    acceptingRequestId = nil
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func cancel(_ request: LabTestRequestDetail) {
        guard acceptingRequestId == nil, cancellingRequestId == nil else { return }
        cancellingRequestId = request.id

        Task {
            guard let token = auth.currentAccessToken else {
                await MainActor.run {
                    cancellingRequestId = nil
                    errorMessage = "Your session expired. Please sign in again and retry."
                }
                return
            }

            do {
                try await LabResultService.shared.updateLabTestStatus(
                    labTestId: request.id,
                    status: .cancelled,
                    accessToken: token
                )

                await MainActor.run {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        if let idx = dataStore.labTests.firstIndex(where: { $0.id == request.id }) {
                            dataStore.labTests[idx].status = .cancelled
                            dataStore.labTests[idx].updatedAt = Date()
                        }
                        selectedRequest = nil
                    }
                    cancellingRequestId = nil
                }
            } catch {
                await MainActor.run {
                    cancellingRequestId = nil
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}

private struct LabRequestDetailSheet: View {
    let request: LabTestRequestDetail
    let isAccepting: Bool
    let isCancelling: Bool
    let onAccept: () -> Void
    let onCancel: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(request.labTest.testName)
                                    .font(.title3.bold())
                                Text("Pending laboratory request")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Text(request.urgency.displayName)
                                .font(.caption.bold())
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .foregroundStyle(request.urgency.color)
                                .background(Capsule().fill(request.urgency.color.opacity(0.15)))
                        }
                    }
                    .padding(18)
                    .glassCard()

                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: "Request Details", icon: "list.clipboard.fill")

                        detailRow(label: "Patient", value: request.patientName)
                        detailRow(label: "Test Type", value: request.labTest.testName)
                        detailRow(label: "Urgency", value: request.urgency.displayName)
                        detailRow(label: "Ordered By", value: request.prescribingDoctorName)
                        detailRow(label: "Requested On", value: request.labTest.createdAt.formatted(date: .abbreviated, time: .shortened))
                        detailRow(label: "Status", value: request.status.rawValue.capitalized)
                    }
                    .padding(18)
                    .glassCard()

                    Button(action: onAccept) {
                        HStack {
                            if isAccepting {
                                ProgressView()
                                    .tint(.white)
                            } else {
                                Image(systemName: "checkmark.circle.fill")
                            }
                            Text(isAccepting ? "Accepting..." : "Accept Request")
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glassProminent)
                    .tint(Color.purple.gradient)
                    .disabled(isAccepting || isCancelling)

                    Button(action: onCancel) {
                        HStack {
                            if isCancelling {
                                ProgressView()
                                    .tint(.white)
                            } else {
                                Image(systemName: "xmark.circle.fill")
                            }
                            Text(isCancelling ? "Cancelling..." : "Cancel Request")
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glassProminent)
                    .tint(Color.red.gradient)
                    .disabled(isAccepting || isCancelling)
                }
                .padding(20)
            }
            .navigationTitle("Request")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private func detailRow(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.body.weight(.medium))
                .foregroundStyle(.primary)
        }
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
