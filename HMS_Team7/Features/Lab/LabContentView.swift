//
//  LabContentView.swift
//  HMS_Team7
//
//  Hospital Management System — Lab Staff Interface
//

import SwiftUI
import Combine

// MARK: - Root Tab Shell

struct LabContentView: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var dataStore: HMSDataStore

    @StateObject private var notifService = NotificationService()

    @State private var selectedTab: LabTab = .queue
    @State private var showProfile = false

    enum LabTab {
        case queue, search, history
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("Queue", systemImage: "list.clipboard.fill", value: LabTab.queue) {
                LabQueueView(showProfile: $showProfile)
            }
            Tab("Search", systemImage: "magnifyingglass", value: LabTab.search, role: .search) {
                LabSearchView(showProfile: $showProfile)
            }
            Tab("History", systemImage: "clock.arrow.circlepath", value: LabTab.history) {
                LabHistoryView(showProfile: $showProfile)
            }
        }
        .tint(.teal)
        .environmentObject(notifService)
        .sheet(isPresented: $showProfile) {
            LabProfileView()
                .environmentObject(auth)
        }
        .task {
            guard let userId = auth.currentUserId,
                  let token = auth.currentAccessToken else { return }
            await notifService.load(userId: userId, accessToken: token)
        }
    }
}

// MARK: - Profile Toolbar Button

private struct ProfileToolbarButton: ToolbarContent {
    @EnvironmentObject var auth: AuthService
    @Binding var showProfile: Bool

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                showProfile = true
            } label: {
                ProfileAvatarView(
                    initials: String(auth.currentUserName.prefix(2)).uppercased(),
                    size: 32,
                    color: .teal
                )
            }
            .accessibilityLabel("Profile")
        }
    }
}

// MARK: - Queue View

struct LabQueueView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var notifService: NotificationService

    @Binding var showProfile: Bool
    @State private var isRefreshing = false
    @State private var selectedFilter: QueueFilter = .all
    @State private var selectedStatus: QueueStatus = .pending
    @State private var lastRefreshed = Date()
    @State private var errorMessage: String?

    private let accentColor: Color = .teal
    private let autoRefreshTimer = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    enum QueueFilter: String, CaseIterable {
        case all        = "All"
        case emergency  = "Emergency"
        case atLab      = "At Lab"
        case homePickup = "Home Pickup"

        var color: Color {
            switch self {
            case .all:        .teal
            case .emergency:  .red
            case .atLab:      .blue
            case .homePickup: .orange
            }
        }
        var icon: String {
            switch self {
            case .all:        "list.clipboard.fill"
            case .emergency:  "exclamationmark.triangle.fill"
            case .atLab:      "building.2.fill"
            case .homePickup: "house.fill"
            }
        }
    }

    enum QueueStatus: String, CaseIterable {
        case pending = "Pending"
        case inProgress = "In Progress"

        var color: Color {
            switch self {
            case .pending: .orange
            case .inProgress: .teal
            }
        }
    }

    // MARK: Computed

    private var allActive: [HMSLabTest] {
        dataStore.labTests
            .filter { $0.status == .pending || $0.status == .processing }
            .sorted {
                if $0.urgency.weight != $1.urgency.weight { return $0.urgency.weight > $1.urgency.weight }
                if $0.status != $1.status { return $0.status == .pending }
                return $0.createdAt < $1.createdAt
            }
    }

    private var scopedActive: [HMSLabTest] {
        allActive.filter { test in
            switch selectedStatus {
            case .pending:
                return test.status == .pending
            case .inProgress:
                return test.status == .processing
            }
        }
    }

    private var emergencyTests:    [HMSLabTest] { scopedActive.filter { $0.urgency == .emergency } }
    private var processingTests:   [HMSLabTest] { scopedActive.filter { $0.status == .processing && $0.urgency != .emergency } }
    private var pendingAtLabTests: [HMSLabTest] { scopedActive.filter { $0.status == .pending && $0.urgency != .emergency && $0.collectionType == .lab } }
    private var homePickupTests:   [HMSLabTest] { scopedActive.filter { $0.status == .pending && $0.urgency != .emergency && $0.collectionType == .home } }

    private var visibleEmergency:  [HMSLabTest] { (selectedFilter == .all || selectedFilter == .emergency) ? emergencyTests : [] }
    private var visibleProcessing: [HMSLabTest] { selectedStatus == .inProgress && selectedFilter == .all ? processingTests : [] }
    private var visiblePendingLab: [HMSLabTest] { selectedStatus == .pending && (selectedFilter == .all || selectedFilter == .atLab) ? pendingAtLabTests : [] }
    private var visibleHomePickup: [HMSLabTest] { selectedStatus == .pending && (selectedFilter == .all || selectedFilter == .homePickup) ? homePickupTests : [] }

    private var availableFilters: [QueueFilter] {
        switch selectedStatus {
        case .pending:
            return QueueFilter.allCases
        case .inProgress:
            return [.all, .emergency]
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    liveRow
                        .padding(.horizontal, 20)
                        .animateOnAppear(delay: 0)

                    Picker("Queue Status", selection: $selectedStatus) {
                        ForEach(QueueStatus.allCases, id: \.self) { status in
                            Text(status.rawValue).tag(status)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 20)
                    .onChange(of: selectedStatus) { _, newStatus in
                        if !availableFilters.contains(selectedFilter) {
                            selectedFilter = .all
                        }
                        if newStatus == .inProgress, selectedFilter == .atLab {
                            selectedFilter = .all
                        }
                    }

                    if let err = errorMessage {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .padding(.horizontal, 20)
                    }

                    // Queue sections
                    let isEmpty = visibleEmergency.isEmpty && visibleProcessing.isEmpty && visiblePendingLab.isEmpty && visibleHomePickup.isEmpty
                    if isEmpty && !isRefreshing {
                        EmptyStateView(
                            icon: selectedFilter == .all ? "checkmark.circle.fill" : "line.3.horizontal.decrease.circle",
                            title: selectedFilter == .all ? "\(selectedStatus.rawValue) Queue Clear" : "No \(selectedFilter.rawValue) Tests",
                            message: selectedFilter == .all
                                ? "No \(selectedStatus.rawValue.lowercased()) lab tests right now."
                                : "Try a different filter or pull to refresh."
                        )
                        .padding(.top, 40)
                    } else {
                        if !visibleEmergency.isEmpty {
                            queueSection(title: "EMERGENCY", icon: "exclamationmark.triangle.fill",
                                         color: .red, tests: visibleEmergency, delay: 0.08)
                        }
                        if !visibleProcessing.isEmpty {
                            queueSection(title: "IN PROGRESS", icon: "arrow.triangle.2.circlepath",
                                         color: .teal, tests: visibleProcessing, delay: 0.12)
                        }
                        if !visiblePendingLab.isEmpty {
                            queueSection(title: "PENDING — AT LAB", icon: "clock.fill",
                                         color: .blue, tests: visiblePendingLab, delay: 0.14)
                        }
                        if !visibleHomePickup.isEmpty {
                            queueSection(title: "HOME COLLECTION", icon: "house.fill",
                                         color: .orange, tests: visibleHomePickup, delay: 0.16)
                        }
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
            .navigationTitle("Lab Queue")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Picker("Filter", selection: $selectedFilter) {
                            ForEach(availableFilters, id: \.self) { filter in
                                Label(filter.rawValue, systemImage: filter.icon).tag(filter)
                            }
                        }
                        .pickerStyle(.inline)
                    } label: {
                        Image(systemName: selectedFilter == .all
                              ? "line.3.horizontal.decrease.circle"
                              : "line.3.horizontal.decrease.circle.fill")
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(selectedFilter == .all ? Color.secondary : Color.teal)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 8) {
                        NotificationBellButton(accentColor: .teal)
                        Button { showProfile = true } label: {
                            ProfileAvatarView(
                                initials: String(auth.currentUserName.prefix(2)).uppercased(),
                                size: 32, color: .teal
                            )
                        }
                        .accessibilityLabel("Profile")
                    }
                }
            }
            .refreshable { await refresh() }
            .onReceive(autoRefreshTimer) { _ in Task { await silentRefresh() } }
            .task { await refresh() }
        }
    }

    // MARK: Live Row

    private var liveRow: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(isRefreshing ? Color.orange : Color.green)
                .frame(width: 6, height: 6)
            Text(isRefreshing ? "Refreshing…" : "Live · \(lastRefreshed.timeAgoShort)")
                .font(.caption2)
                .foregroundStyle(.secondary)
            Spacer()
        }
    }

    // MARK: Section

    @ViewBuilder
    private func queueSection(title: String, icon: String, color: Color,
                               tests: [HMSLabTest], delay: Double) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.caption.bold()).foregroundStyle(color)
                Text(title).font(.caption.bold()).foregroundStyle(color).tracking(1)
                Text("(\(tests.count))")
                    .font(.caption).foregroundStyle(color.opacity(0.65))
            }
            .padding(.horizontal, 20)

            LazyVStack(spacing: 10) {
                ForEach(Array(tests.enumerated()), id: \.element.id) { index, test in
                    NavigationLink(destination: LabTestDetailView(labTest: test)) {
                        LabQueueCard(labTest: test)
                    }
                    .buttonStyle(.plain)
                    .animateOnAppear(delay: delay + Double(index) * 0.04)
                }
            }
            .padding(.horizontal, 20)
        }
    }

    // MARK: Refresh

    private func refresh() async {
        guard let token = auth.currentAccessToken else { return }
        isRefreshing = true
        errorMessage = nil
        do {
            try await dataStore.refreshLabStaffData(accessToken: token)
            lastRefreshed = Date()
        } catch {
            errorMessage = error.localizedDescription
        }
        isRefreshing = false
    }

    private func silentRefresh() async {
        guard let token = auth.currentAccessToken, !isRefreshing else { return }
        async let labRefresh: Void = dataStore.refreshLabStaffData(accessToken: token)
        let capturedUserId = auth.currentUserId
        async let notifRefresh: Void = {
            if let userId = capturedUserId {
                await notifService.load(userId: userId, accessToken: token)
            }
        }()
        _ = try? await (labRefresh, notifRefresh)
        await MainActor.run { lastRefreshed = Date() }
    }
}

// MARK: - Queue Card

struct LabQueueCard: View {
    let labTest: HMSLabTest
    @EnvironmentObject var dataStore: HMSDataStore

    private var patient: HMSPatient? { dataStore.patient(for: labTest.patientId) }
    private var doctor: HMSDoctor?   { dataStore.doctor(for: labTest.prescribingDoctorId) }

    private var avatarColor: Color {
        switch labTest.urgency {
        case .emergency: .red
        case .high:      .orange
        case .normal:    labTest.status == .processing ? .teal : .secondary
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                // Patient avatar with optional urgency dot
                ZStack(alignment: .topTrailing) {
                    ProfileAvatarView(
                        initials: patient?.initials ?? "?",
                        size: 42,
                        color: avatarColor
                    )
                    if labTest.urgency != .normal {
                        Circle()
                            .fill(labTest.urgency.color)
                            .frame(width: 10, height: 10)
                            .overlay(Circle().stroke(Color(.systemBackground), lineWidth: 1.5))
                            .offset(x: 2, y: -2)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .top) {
                        Text(labTest.testName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        if labTest.urgency != .normal {
                            Text(labTest.urgency.displayName)
                                .font(.system(size: 10, weight: .bold))
                                .padding(.horizontal, 6).padding(.vertical, 3)
                                .foregroundStyle(labTest.urgency.color)
                                .background(Capsule().fill(labTest.urgency.color.opacity(0.15)))
                        }
                    }

                    Text(patient?.fullName ?? "Unknown Patient")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)

                    WrappingHStack(alignment: .leading, spacing: 10) {
                        if let doc = doctor {
                            HStack(spacing: 3) {
                                Image(systemName: "stethoscope")
                                Text(doc.name)
                            }
                        }
                        HStack(spacing: 3) {
                            Image(systemName: "calendar")
                            Text(labTest.scheduledDate.mediumDateString)
                        }
                        if let slot = labTest.timeSlot {
                            HStack(spacing: 3) {
                                Image(systemName: "clock")
                                Text(slot)
                            }
                        }
                        if labTest.collectionType == .home {
                            HStack(spacing: 3) {
                                Image(systemName: "house.fill")
                                Text("Home")
                            }
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.tertiary)

                    // Home collection status progress dots
                    if labTest.collectionType == .home, let hcs = labTest.homeCollectionStatus {
                        homeCollectionDots(current: hcs)
                            .padding(.top, 4)
                    }
                }
            }

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 4)
        .glassCard(cornerRadius: 24)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(labTest.testName), \(patient?.fullName ?? "Unknown"), \(labTest.urgency.displayName) urgency")
    }

    @ViewBuilder
    private func homeCollectionDots(current: HomeCollectionStatus) -> some View {
        let steps = HomeCollectionStatus.allCases
        let currentIdx = steps.firstIndex(of: current) ?? 0
        HStack(spacing: 4) {
            ForEach(Array(steps.enumerated()), id: \.offset) { idx, step in
                let isPast    = idx < currentIdx
                let isCurrent = idx == currentIdx
                Capsule()
                    .fill(isCurrent ? Color.orange : isPast ? Color.orange.opacity(0.45) : Color.secondary.opacity(0.2))
                    .frame(width: isCurrent ? 14 : 6, height: 6)
                    .animation(.spring(response: 0.3), value: current)
            }
            Text(current.displayName)
                .font(.caption2)
                .foregroundStyle(.orange)
                .lineLimit(1)
        }
    }
}

// MARK: - Search View

struct LabSearchView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService

    @Binding var showProfile: Bool
    @State private var query = ""
  
    @FocusState private var searchFocused: Bool

    private let accentColor: Color = .teal

//    enum SearchFilter: String, CaseIterable {
//        case all = "All"
//        case processing = "In Progress"
//        case pending = "Home Pickup"
//        case completed = "Completed"
//    }

    private var results: [HMSLabTest] {
        let trimmed = query.trimmingCharacters(in: .whitespaces).lowercased()

        guard !trimmed.isEmpty else {
            return dataStore.labTests.sorted { $0.createdAt > $1.createdAt }
        }

        return dataStore.labTests.filter { test in
            if test.testName.lowercased().contains(trimmed) { return true }

            if let patient = dataStore.patient(for: test.patientId),
               patient.fullName.lowercased().contains(trimmed) { return true }

            if let doctor = dataStore.doctor(for: test.prescribingDoctorId),
               doctor.name.lowercased().contains(trimmed) { return true }

            return false
        }
        .sorted { $0.createdAt > $1.createdAt }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // Search bar
//                    HStack(spacing: 10) {
//                        Image(systemName: "magnifyingglass")
//                            .foregroundStyle(.secondary)
//                        TextField("Patient, test name, or doctor…", text: $query)
//                            .focused($searchFocused)
//                            .autocorrectionDisabled()
//                            .submitLabel(.search)
//                        if !query.isEmpty {
//                            Button { query = "" } label: {
//                                Image(systemName: "xmark.circle.fill")
//                                    .foregroundStyle(.secondary)
//                            }
//                        }
//                    }
//                    .glassField(cornerRadius: 24)
//                    .padding(.horizontal, 20)
//                    .animateOnAppear(delay: 0)

                    // Filter pills

                    if results.isEmpty {
                        EmptyStateView(
                            icon: "magnifyingglass",
                            title: query.isEmpty ? "Start Searching" : "No Results",
                            message: query.isEmpty
                                ? "Search by patient name, test name, or prescribing doctor."
                                : "No tests match \"\(query)\"."
                        )
                        .padding(.top, 40)
                    } else {
                        LazyVStack(spacing: 10) {
                            ForEach(Array(results.enumerated()), id: \.element.id) { index, test in
                                NavigationLink(destination: LabTestDetailView(labTest: test)) {
                                    LabQueueCard(labTest: test)
                                }
                                .buttonStyle(.plain)
                                .animateOnAppear(delay: Double(index) * 0.03)
                            }
                        }
                        .padding(.horizontal, 20)

                        Text("\(results.count) result\(results.count == 1 ? "" : "s")")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .padding(.bottom, 8)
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
            .searchable(text: $query, prompt: "Patient, test name, or doctor")
//            .toolbar {
//                ProfileToolbarButton(showProfile: $showProfile)
//            }
//            .toolbar(.hidden, for: .navigationBar)
            
        }
    }

//    @ViewBuilder
//    private func filterPill(_ filter: SearchFilter) -> some View {
//        Button {
//            withAnimation(.spring(response: 0.3)) { selectedFilter = filter }
//        } label: {
//            Text(filter.rawValue)
//                .font(.caption.bold())
//                .padding(.horizontal, 14).padding(.vertical, 8)
//                .foregroundStyle(selectedFilter == filter ? .white : .primary)
//                .background {
//                    if selectedFilter == filter {
//                        Capsule().glassEffect(.clear.tint(accentColor), in: .capsule)
//                    } else {
//                        Capsule().glassEffect(in: .capsule)
//                    }
//                }
//        }
//        .buttonStyle(.plain)
//    }
}

// MARK: - Test Detail View

struct LabTestDetailView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService

    let labTest: HMSLabTest

    @State private var currentTest: HMSLabTest
    @State private var isAccepting = false
    @State private var isCancelling = false
    @State private var showCancelConfirm = false
    @State private var showUploadResults = false
    @State private var actionError: String?
    @State private var showHomeCollectionSheet = false
    @State private var isUpdatingHomeStatus = false

    private let accentColor: Color = .teal

    init(labTest: HMSLabTest) {
        self.labTest = labTest
        _currentTest = State(initialValue: labTest)
    }

    private var patient: HMSPatient? { dataStore.patient(for: currentTest.patientId) }
    private var doctor: HMSDoctor?   { dataStore.doctor(for: currentTest.prescribingDoctorId) }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                if currentTest.urgency == .emergency {
                    emergencyBanner
                        .padding(.horizontal, 20)
                        .animateOnAppear(delay: 0)
                }

                patientHeader
                    .animateOnAppear(delay: 0.05)

                testDetailsCard
                    .animateOnAppear(delay: 0.1)

                if currentTest.collectionType == .home {
                    homeCollectionCard
                        .animateOnAppear(delay: 0.15)
                }

                if currentTest.status == .processing {
                    processingCard
                        .animateOnAppear(delay: 0.2)
                }

                actionSection
                    .animateOnAppear(delay: 0.2)

                if let err = actionError {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .padding(.horizontal, 20)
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
        .navigationTitle(currentTest.testName)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showUploadResults) {
            LabResultUploadView(labTest: currentTest)
                .environmentObject(dataStore)
                .environmentObject(auth)
        }
        .sheet(isPresented: $showHomeCollectionSheet) {
            HomeCollectionManagementSheet(labTest: $currentTest)
                .environmentObject(dataStore)
                .environmentObject(auth)
        }
        .confirmationDialog("Cancel this test?", isPresented: $showCancelConfirm, titleVisibility: .visible) {
            Button("Cancel Test", role: .destructive) { Task { await cancelTest() } }
        } message: {
            Text("This will mark the test as cancelled. The patient will need to rebook.")
        }
        .onReceive(dataStore.$labTests) { updated in
            if let fresh = updated.first(where: { $0.id == currentTest.id }) {
                currentTest = fresh
            }
        }
    }

    // MARK: Emergency Banner

    private var emergencyBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.white)
            Text("EMERGENCY — Prioritise immediately")
                .font(.subheadline.bold())
                .foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.red.gradient))
    }

    // MARK: Patient Header

    private var patientHeader: some View {
        HStack(spacing: 14) {
            ProfileAvatarView(initials: patient?.initials ?? "?", size: 48, color: .teal)

            VStack(alignment: .leading, spacing: 3) {
                Text(patient?.fullName ?? "Unknown Patient")
                    .font(.headline)
                if let p = patient {
                    HStack(spacing: 8) {
                        Text("\(p.age) yrs")
                        if !p.gender.isEmpty && p.gender.lowercased() != "unknown" {
                            Text("·")
                            Text(p.gender.capitalized)
                        }
                        if let bt = p.bloodType {
                            Text("·")
                            Text(bt).foregroundStyle(.red)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 4) {
                statusBadge
                if currentTest.urgency != .normal {
                    Text(currentTest.urgency.displayName)
                        .font(.caption2.bold())
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .foregroundStyle(currentTest.urgency.color)
                        .background(Capsule().fill(currentTest.urgency.color.opacity(0.15)))
                }
            }
        }
        .padding(14)
        .glassCard()
        .padding(.horizontal, 20)
    }

    private var statusBadge: some View {
        let (label, color): (String, Color) = {
            switch currentTest.status {
            case .pending:    return ("Pending", .orange)
            case .processing: return ("In Progress", .teal)
            case .completed:  return ("Completed", .green)
            case .cancelled:  return ("Cancelled", .red)
            }
        }()
        return Text(label)
            .font(.caption2.bold())
            .padding(.horizontal, 8).padding(.vertical, 3)
            .foregroundStyle(color)
            .background(Capsule().fill(color.opacity(0.15)))
    }

    // MARK: Test Details

    private var testDetailsCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeader(title: "Test Details", icon: "testtube.2")
                .padding(.horizontal, 20)

            VStack(spacing: 0) {
                detailRow(icon: "stethoscope",  label: "Ordered by",
                          value: doctor.map { "Dr. \($0.name)" } ?? "—")
                Divider().padding(.leading, 52)
                detailRow(icon: "calendar",     label: "Scheduled",
                          value: currentTest.scheduledDate.mediumDateString)
                if let slot = currentTest.timeSlot {
                    Divider().padding(.leading, 52)
                    detailRow(icon: "clock",    label: "Time", value: slot)
                }
                Divider().padding(.leading, 52)
                detailRow(
                    icon: currentTest.collectionType == .home ? "house.fill" : "building.2.fill",
                    label: "Collection",
                    value: currentTest.collectionType == .home ? "Home Pickup" : "At Lab"
                )
                if let addr = currentTest.homeAddress, !addr.isEmpty {
                    Divider().padding(.leading, 52)
                    detailRow(icon: "location.fill", label: "Address", value: addr)
                }
                Divider().padding(.leading, 52)
                // Send to doctor — badge instead of plain text
                HStack(spacing: 12) {
                    Image(systemName: "paperplane.fill")
                        .foregroundStyle(accentColor.gradient)
                        .frame(width: 28)
                    Text("Send to Dr.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                    if currentTest.sendToDoctor {
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark.circle.fill").font(.caption)
                            Text("Consented")
                        }
                        .font(.caption.bold())
                        .foregroundStyle(.teal)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Capsule().fill(Color.teal.opacity(0.12)))
                    } else {
                        Text("No").font(.subheadline.bold()).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .glassCard()
            .padding(.horizontal, 20)
        }
    }

    @ViewBuilder
    private func detailRow(icon: String, label: String, value: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(accentColor.gradient)
                .frame(width: 28)
            Text(label).font(.subheadline).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.subheadline.bold()).multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    // MARK: Home Collection Card

    private var homeCollectionCard: some View {
        let steps = HomeCollectionStatus.allCases
        let currentIdx = currentTest.homeCollectionStatus.map { steps.firstIndex(of: $0) ?? 0 } ?? -1

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionHeader(title: "Home Collection", icon: "house.fill")
                Spacer()
                Button {
                    showHomeCollectionSheet = true
                } label: {
                    Text("Manage")
                        .font(.caption.bold())
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .foregroundStyle(.white)
                        .background(Capsule().fill(Color.orange))
                }
            }
            .padding(.horizontal, 20)

            // 6-step timeline
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(steps.enumerated()), id: \.offset) { idx, step in
                    let isDone    = idx < currentIdx
                    let isCurrent = idx == currentIdx
                    let color: Color = isCurrent ? .orange : isDone ? .teal : .secondary.opacity(0.4)
                    HStack(alignment: .top, spacing: 12) {
                        VStack(spacing: 0) {
                            ZStack {
                                Circle()
                                    .fill(isCurrent ? Color.orange : isDone ? Color.teal : Color.secondary.opacity(0.15))
                                    .frame(width: 28, height: 28)
                                Image(systemName: isDone ? "checkmark" : step.icon)
                                    .font(.caption.bold())
                                    .foregroundStyle(isDone || isCurrent ? .white : color)
                            }
                            if idx < steps.count - 1 {
                                Rectangle()
                                    .fill(isDone ? Color.teal.opacity(0.5) : Color.secondary.opacity(0.15))
                                    .frame(width: 2, height: 28)
                            }
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(step.displayName)
                                .font(.subheadline)
                                .fontWeight(isCurrent ? .semibold : .regular)
                                .foregroundStyle(isCurrent ? .primary : isDone ? .secondary : .tertiary)
                            if isCurrent {
                                Text("Current status")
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

            // Address if present
            if let addr = currentTest.homeAddress, !addr.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "location.fill").foregroundStyle(.orange)
                    Text(addr).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Link(destination: URL(string: "maps://?q=\(addr.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")")!) {
                        Image(systemName: "arrow.triangle.turn.up.right.diamond.fill")
                            .font(.caption)
                            .foregroundStyle(.teal)
                    }
                }
                .padding(.horizontal, 20)
            }
        }
    }

    // MARK: Processing Card

    private var processingCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Processing", icon: "person.badge.clock.fill")
                .padding(.horizontal, 20)

            VStack(alignment: .leading, spacing: 0) {
                timelineStep(
                    icon: "checkmark.circle.fill",
                    color: .teal,
                    title: "Sample received",
                    subtitle: currentTest.acceptedAt.map { "Started \($0.relativeDateString)" },
                    isLast: true
                )
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 16)
            .glassCard()
            .padding(.horizontal, 20)
        }
    }

    private func timelineStep(icon: String, color: Color, title: String, subtitle: String?, isLast: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundStyle(color.gradient)
                if !isLast {
                    Rectangle()
                        .fill(color.opacity(0.3))
                        .frame(width: 2)
                        .padding(.top, 4)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.bold())
                if let sub = subtitle {
                    Text(sub).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
    }

    // MARK: Actions

    @ViewBuilder
    private var actionSection: some View {
        VStack(spacing: 12) {
            switch currentTest.status {
            case .pending:
                Button {
                    Task { await acceptTest() }
                } label: {
                    HStack {
                        if isAccepting { ProgressView().tint(.white) }
                        else { Image(systemName: "checkmark.circle.fill") }
                        Text(isAccepting ? "Marking…" : "Sample Collected — Start Processing")
                            .font(.headline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .buttonStyle(.glassProminent)
                .tint(Color.teal.gradient)
                .disabled(isAccepting || isCancelling)

                Button(role: .destructive) {
                    showCancelConfirm = true
                } label: {
                    HStack {
                        Image(systemName: "xmark.circle")
                        Text("Cannot Collect — Cancel")
                            .font(.subheadline.weight(.medium))
                    }
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .buttonStyle(.glassProminent)
                .tint(Color.red.opacity(0.8).gradient)
                .disabled(isAccepting || isCancelling)

            case .processing:
                Button {
                    showUploadResults = true
                } label: {
                    HStack {
                        Image(systemName: "arrow.up.doc.fill")
                        Text("Upload Results")
                            .font(.headline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .buttonStyle(.glassProminent)
                .tint(Color.teal.gradient)

            case .completed:
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
                    Text("Results uploaded successfully")
                        .font(.subheadline.bold()).foregroundStyle(.green)
                }
                .frame(maxWidth: .infinity)
                .padding(16)
                .glassCard()

            case .cancelled:
                HStack(spacing: 8) {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
                    Text("Test was cancelled")
                        .font(.subheadline.bold()).foregroundStyle(.red)
                }
                .frame(maxWidth: .infinity)
                .padding(16)
                .glassCard()
            }
        }
        .padding(.horizontal, 20)
    }


    // MARK: Actions Logic

    private func acceptTest() async {
        guard let token = auth.currentAccessToken else { return }
        isAccepting = true
        actionError = nil
        let acceptedAt = Date()
        do {
            try await LabResultService.shared.updateLabTestStatus(
                labTestId: currentTest.id,
                status: .processing,
                accessToken: token,
                acceptedByLabStaffId: auth.currentUserId,
                acceptedAt: acceptedAt
            )
            await MainActor.run {
                withAnimation(.spring(response: 0.3)) {
                    currentTest.status = .processing
                    currentTest.acceptedByLabStaffId = auth.currentUserId
                    currentTest.acceptedAt = acceptedAt
                    if let idx = dataStore.labTests.firstIndex(where: { $0.id == currentTest.id }) {
                        dataStore.labTests[idx] = currentTest
                    }
                }
            }
            HapticService.success()
        } catch {
            actionError = error.localizedDescription
            HapticService.error()
        }
        isAccepting = false
    }

    private func cancelTest() async {
        guard let token = auth.currentAccessToken else { return }
        isCancelling = true
        actionError = nil
        do {
            try await LabResultService.shared.updateLabTestStatus(
                labTestId: currentTest.id,
                status: .cancelled,
                accessToken: token
            )
            await MainActor.run {
                withAnimation(.spring(response: 0.3)) {
                    currentTest.status = .cancelled
                    if let idx = dataStore.labTests.firstIndex(where: { $0.id == currentTest.id }) {
                        dataStore.labTests[idx] = currentTest
                    }
                }
            }
            HapticService.success()
        } catch {
            actionError = error.localizedDescription
            HapticService.error()
        }
        isCancelling = false
    }
}

// MARK: - History View

struct LabHistoryView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService

    @Binding var showProfile: Bool
    @State private var searchText = ""
    @State private var selectedFilter: HistoryFilter = .all
    @State private var isLoading = false
    @State private var loadError: String?

    enum HistoryFilter: String, CaseIterable {
        case all = "All"
        case completed = "Completed"
        case cancelled = "Cancelled"
    }

    private let accentColor: Color = .teal

    private var historyTests: [HMSLabTest] {
        var base = dataStore.labTests
            .filter { $0.status == .completed || $0.status == .cancelled }
            .sorted { $0.updatedAt > $1.updatedAt }

        switch selectedFilter {
        case .all:       break
        case .completed: base = base.filter { $0.status == .completed }
        case .cancelled: base = base.filter { $0.status == .cancelled }
        }

        if !searchText.isEmpty {
            let query = searchText.lowercased()
            base = base.filter { test in
                let patientName = dataStore.patient(for: test.patientId)?.fullName ?? ""
                return test.testName.lowercased().contains(query)
                    || patientName.lowercased().contains(query)
            }
        }

        return base
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let loadError {
                        Text(loadError)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .padding(.horizontal, 20)
                    }

                    // Summary bar
                    HStack {
                        Text("\(historyTests.count) test\(historyTests.count == 1 ? "" : "s")")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        if isLoading {
                            ProgressView().scaleEffect(0.8)
                        }
                    }
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0)

                    if historyTests.isEmpty {
                        EmptyStateView(
                            icon: "clock.arrow.circlepath",
                            title: "No Tests Found",
                            message: searchText.isEmpty
                                ? "Completed and cancelled tests will appear here."
                                : "No tests match \"\(searchText)\"."
                        )
                        .padding(.top, 30)
                        .animateOnAppear(delay: 0.05)
                    } else {
                        LazyVStack(spacing: 10) {
                            ForEach(Array(historyTests.enumerated()), id: \.element.id) { index, test in
                                NavigationLink(destination: LabTestDetailView(labTest: test)) {
                                    LabHistoryCard(labTest: test)
                                }
                                .buttonStyle(.plain)
                                .animateOnAppear(delay: Double(index) * 0.03)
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
                    center: .top, startRadius: 10, endRadius: 1000
                )
                .ignoresSafeArea()
            }
            .navigationTitle("History")
            .searchable(text: $searchText, prompt: "Search by test or patient name")
//            .toolbar {
////                ProfileToolbarButton(showProfile: $showProfile)
//                ToolbarItem(placement: .topBarTrailing) {
//                    Menu {
//                        Picker("Filter", selection: $selectedFilter) {
//                            ForEach(HistoryFilter.allCases, id: \.self) { f in
//                                Text(f.rawValue).tag(f)
//                            }
//                        }
//                    } label: {
//                        Image(systemName: selectedFilter == .all
//                              ? "line.3.horizontal.decrease.circle"
//                              : "line.3.horizontal.decrease.circle.fill")
//                        .foregroundStyle(selectedFilter == .all ? Color.secondary : accentColor)
//                    }
//                }
//            }
            .refreshable { await loadHistory() }
            .task { await loadHistory() }
        }
    }

    @MainActor
    private func loadHistory() async {
        guard let token = auth.currentAccessToken else { return }
        isLoading = true
        loadError = nil
        do {
            try await dataStore.refreshLabStaffData(accessToken: token, includeHistory: true)
        } catch {
            loadError = "Could not load history."
        }
        isLoading = false
    }
}

// MARK: - Lab History Card (Read-Only)

private struct LabHistoryCard: View {
    let labTest: HMSLabTest
    @EnvironmentObject var dataStore: HMSDataStore

    private var patient: HMSPatient? { dataStore.patient(for: labTest.patientId) }

    private var statusColor: Color {
        labTest.status == .completed ? .green : .red
    }

    private var statusText: String {
        labTest.status == .completed ? "Completed" : "Cancelled"
    }

    var body: some View {
        HStack(spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                ProfileAvatarView(
                    initials: patient?.initials ?? "?",
                    size: 42,
                    color: statusColor
                )

                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .top) {
                        Text(labTest.testName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Text(statusText)
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 6).padding(.vertical, 3)
                            .foregroundStyle(statusColor)
                            .background(Capsule().fill(statusColor.opacity(0.15)))
                    }

                    Text(patient?.fullName ?? "Unknown Patient")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)

                    WrappingHStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 3) {
                            Image(systemName: "calendar")
                            Text(labTest.updatedAt.mediumDateString)
                        }
                        if labTest.collectionType == .home {
                            HStack(spacing: 3) {
                                Image(systemName: "house.fill")
                                Text("Home")
                            }
                        } else {
                            HStack(spacing: 3) {
                                Image(systemName: "building.2.fill")
                                Text("Lab Visit")
                            }
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                }
            }

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 4) // Slight horizontal bump since glassCard has 20pt padding
        .glassCard(cornerRadius: 24)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(labTest.testName), \(patient?.fullName ?? "Unknown"), \(statusText)")
    }
}

// MARK: - Home Collection Management Sheet

struct HomeCollectionManagementSheet: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService
    @Environment(\.dismiss) private var dismiss

    @Binding var labTest: HMSLabTest
    @State private var isUpdating = false
    @State private var errorMessage: String?

    private let steps = HomeCollectionStatus.allCases
    private let accentColor: Color = .orange

    private var currentIdx: Int {
        labTest.homeCollectionStatus.map { steps.firstIndex(of: $0) ?? 0 } ?? 0
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // Timeline
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(steps.enumerated()), id: \.offset) { idx, step in
                            let isDone    = idx < currentIdx
                            let isCurrent = idx == currentIdx
                            let color: Color = isCurrent ? .orange : isDone ? .teal : .secondary.opacity(0.35)

                            HStack(alignment: .top, spacing: 14) {
                                VStack(spacing: 0) {
                                    ZStack {
                                        Circle()
                                            .fill(isCurrent ? Color.orange : isDone ? Color.teal : Color.secondary.opacity(0.12))
                                            .frame(width: 36, height: 36)
                                        Image(systemName: isDone ? "checkmark" : step.icon)
                                            .font(.subheadline.bold())
                                            .foregroundStyle(isDone || isCurrent ? .white : color)
                                    }
                                    if idx < steps.count - 1 {
                                        Rectangle()
                                            .fill(isDone ? Color.teal.opacity(0.4) : Color.secondary.opacity(0.12))
                                            .frame(width: 2, height: 36)
                                    }
                                }

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(step.displayName)
                                        .font(.subheadline)
                                        .fontWeight(isCurrent ? .semibold : .regular)
                                        .foregroundStyle(isCurrent ? .primary : isDone ? .secondary : .tertiary)
                                    if isCurrent {
                                        Text("Current status")
                                            .font(.caption2).foregroundStyle(.orange)
                                    }
                                }
                                .padding(.top, 8)
                                Spacer()
                            }
                            .padding(.horizontal, 20)
                        }
                    }
                    .padding(.vertical, 12)
                    .glassCard()
                    .padding(.horizontal, 20)

                    // Advance status button
                    if let nextStatus = labTest.homeCollectionStatus?.next {
                        Button {
                            Task { await advanceStatus(to: nextStatus) }
                        } label: {
                            HStack {
                                if isUpdating {
                                    ProgressView().tint(.white)
                                } else {
                                    Image(systemName: nextStatus.icon)
                                }
                                Text(isUpdating ? "Updating…" : nextStatus.actionLabel)
                                    .font(.headline.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .controlSize(.large)
                        .buttonStyle(.glassProminent)
                        .tint(Color.orange.gradient)
                        .disabled(isUpdating)
                        .padding(.horizontal, 20)
                    } else if labTest.homeCollectionStatus == .deliveredToLab {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.seal.fill").foregroundStyle(.teal)
                            Text("Sample delivered to lab — processing can begin")
                                .font(.subheadline.bold()).foregroundStyle(.teal)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(16)
                        .glassCard()
                        .padding(.horizontal, 20)
                    }

                    if let err = errorMessage {
                        Text(err).font(.caption).foregroundStyle(.red).padding(.horizontal, 20)
                    }

                    Spacer(minLength: 40)
                }
                .padding(.top, 12)
            }
            .background {
                RadialGradient(
                    colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                    center: .top, startRadius: 10, endRadius: 800
                )
                .ignoresSafeArea()
            }
            .navigationTitle("Home Collection")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func advanceStatus(to newStatus: HomeCollectionStatus) async {
        guard let token = auth.currentAccessToken else { return }
        isUpdating = true
        errorMessage = nil
        do {
            try await LabResultService.shared.updateHomeCollectionStatus(
                labTestId: labTest.id,
                status: newStatus,
                accessToken: token
            )
            await MainActor.run {
                withAnimation(.spring(response: 0.4)) {
                    labTest.homeCollectionStatus = newStatus
                    if newStatus == .deliveredToLab {
                        labTest.status = .processing
                    }
                    if let idx = dataStore.labTests.firstIndex(where: { $0.id == labTest.id }) {
                        dataStore.labTests[idx] = labTest
                    }
                }
            }
            HapticService.success()
        } catch {
            errorMessage = error.localizedDescription
            HapticService.error()
        }
        isUpdating = false
    }
}

// MARK: - Profile View

struct LabProfileView: View {
    @EnvironmentObject var auth: AuthService
    @Environment(\.dismiss) private var dismiss
    @State private var showSignOutConfirmation = false
    private let accentColor: Color = .teal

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
                        VStack(spacing: 4) {
                            Text(auth.currentUserName).font(.title2.bold())
                            Text("Lab Technician").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 20)
                    .padding(.bottom, 8)
                    .animateOnAppear(delay: 0)

                    VStack(alignment: .leading, spacing: 4) {
                        SectionHeader(title: "Settings", icon: "gearshape.fill")
                            .padding(.horizontal, 20)
                        VStack(spacing: 0) {
                            SettingsRow(icon: "person.text.rectangle", title: "Profile", color: .teal)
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
            }
            .background {
                RadialGradient(
                    colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                    center: .top, startRadius: 10, endRadius: 1000
                )
                .ignoresSafeArea()
            }
            .navigationTitle("Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog("Sign out?", isPresented: $showSignOutConfirmation, titleVisibility: .visible) {
                Button("Sign Out", role: .destructive) { auth.triggerSignOut() }
            }
        }
    }
}


// MARK: - Date Extension

private extension Date {
    var timeAgoShort: String {
        let seconds = Int(Date().timeIntervalSince(self))
        if seconds < 60 { return "just now" }
        let mins = seconds / 60
        if mins < 60 { return "\(mins)m ago" }
        return "\(mins / 60)h ago"
    }
}

// MARK: - Preview

#Preview {
    LabContentView()
        .environmentObject(AuthService())
        .environmentObject(HMSDataStore())
}
