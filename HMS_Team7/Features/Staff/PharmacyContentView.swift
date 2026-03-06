//
//  PharmacyContentView.swift
//  HMS
//
//  Hospital Management System — Pharmacy Staff TabView Shell
//

import SwiftUI

struct PharmacyContentView: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var dataStore: HMSDataStore

    @State private var selectedTab: PharmacyTab = .dashboard

    enum PharmacyTab: String {
        case dashboard, orders, inventory, settings

        var title: String {
            switch self {
            case .dashboard: "Dashboard"
            case .orders: "Orders"
            case .inventory: "Inventory"
            case .settings: "Settings"
            }
        }

        var icon: String {
            switch self {
            case .dashboard: "pills.fill"
            case .orders: "list.clipboard.fill"
            case .inventory: "shippingbox.fill"
            case .settings: "gearshape.fill"
            }
        }
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab(PharmacyTab.dashboard.title, systemImage: PharmacyTab.dashboard.icon, value: .dashboard) {
                PharmacyDashboardView()
            }

            Tab(PharmacyTab.orders.title, systemImage: PharmacyTab.orders.icon, value: .orders) {
                PharmacyOrdersView()
            }

            Tab(PharmacyTab.inventory.title, systemImage: PharmacyTab.inventory.icon, value: .inventory) {
                PharmacyInventoryView()
            }

            Tab(PharmacyTab.settings.title, systemImage: PharmacyTab.settings.icon, value: .settings) {
                PharmacySettingsView()
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tint(.green)
    }
}

// MARK: - Pharmacy Dashboard

struct PharmacyDashboardView: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var dataStore: HMSDataStore

    private let accentColor: Color = .green

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Pharmacy")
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
                            DashboardStatPill(icon: "clock.fill", label: "Pending", value: "\(dataStore.pendingOrders.count)", color: .orange)
                            DashboardStatPill(icon: "pills.fill", label: "Dispensed", value: "\(dataStore.medicationOrders.filter { $0.orderStatus == .dispensed }.count)", color: .green)
                            DashboardStatPill(icon: "exclamationmark.triangle.fill", label: "Low Stock", value: "\(dataStore.lowStockItems.count)", color: .red)
                            DashboardStatPill(icon: "shippingbox.fill", label: "Total Items", value: "\(dataStore.inventory.count)", color: .blue)
                        }
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.1)

                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: "Quick Actions", icon: "bolt.fill")
                            .padding(.horizontal, 20)

                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                            pharmacyAction(icon: "barcode.viewfinder", title: "Scan Rx", color: .green)
                            pharmacyAction(icon: "pills.fill", title: "Dispense", color: .blue)
                            pharmacyAction(icon: "shippingbox.fill", title: "Inventory", color: .purple)
                            pharmacyAction(icon: "arrow.triangle.2.circlepath", title: "Restock", color: .orange)
                        }
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.2)

                    // Low Stock Alerts
                    if !dataStore.lowStockItems.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader(title: "Low Stock Alerts", icon: "exclamationmark.triangle.fill")
                                .padding(.horizontal, 20)

                            ForEach(dataStore.lowStockItems) { item in
                                HStack(spacing: 12) {
                                    Image(systemName: "pill.fill")
                                        .foregroundStyle(.orange.gradient)
                                        .frame(width: 32)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.name)
                                            .font(.headline)
                                        Text("\(item.currentStock) remaining • Min: \(item.minimumStock)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button("Reorder") {}
                                        .font(.caption.bold())
                                        .buttonStyle(.bordered)
                                        .tint(.orange)
                                }
                                .padding(14)
                                .glassCard()
                                .padding(.horizontal, 20)
                            }
                        }
                        .animateOnAppear(delay: 0.3)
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
            .navigationTitle("Dashboard")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    @ViewBuilder
    private func pharmacyAction(icon: String, title: String, color: Color) -> some View {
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

// MARK: - Pharmacy Orders View

struct PharmacyOrdersView: View {
    @EnvironmentObject var dataStore: HMSDataStore

    @State private var selectedFilter: PharmOrderFilter = .all
    private let accentColor: Color = .green

    enum PharmOrderFilter: String, CaseIterable {
        case all = "All"
        case placed = "New"
        case processing = "Processing"
        case ready = "Ready"
        case dispensed = "Dispensed"
    }

    private var filteredOrders: [MedicationOrder] {
        let sorted = dataStore.medicationOrders.sorted { $0.createdAt > $1.createdAt }
        switch selectedFilter {
        case .all: return sorted
        case .placed: return sorted.filter { $0.orderStatus == .placed }
        case .processing: return sorted.filter { $0.orderStatus == .processing }
        case .ready: return sorted.filter { $0.orderStatus == .ready }
        case .dispensed: return sorted.filter { $0.orderStatus == .dispensed }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // Stats row
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            DashboardStatPill(icon: "tray.full.fill", label: "New", value: "\(dataStore.medicationOrders.filter { $0.orderStatus == .placed }.count)", color: .blue)
                            DashboardStatPill(icon: "gearshape.fill", label: "Processing", value: "\(dataStore.medicationOrders.filter { $0.orderStatus == .processing }.count)", color: .orange)
                            DashboardStatPill(icon: "checkmark.circle.fill", label: "Ready", value: "\(dataStore.medicationOrders.filter { $0.orderStatus == .ready }.count)", color: .green)
                            DashboardStatPill(icon: "shippingbox.fill", label: "Dispensed", value: "\(dataStore.medicationOrders.filter { $0.orderStatus == .dispensed }.count)", color: .teal)
                        }
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0)

                    // Filter pills
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(PharmOrderFilter.allCases, id: \.self) { filter in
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

                    // Orders list
                    if filteredOrders.isEmpty {
                        EmptyStateView(
                            icon: "list.clipboard.fill",
                            title: "No Orders",
                            message: "No medication orders match the selected filter."
                        )
                        .padding(.top, 30)
                    } else {
                        LazyVStack(spacing: 12) {
                            ForEach(Array(filteredOrders.enumerated()), id: \.element.id) { index, order in
                                pharmOrderCard(order)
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
            .navigationTitle("Orders")
        }
    }

    @ViewBuilder
    private func pharmOrderCard(_ order: MedicationOrder) -> some View {
        let patient = dataStore.patient(for: order.patientId)

        VStack(spacing: 0) {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(orderColor(order.orderStatus).opacity(0.15))
                        .frame(width: 44, height: 44)
                    Image(systemName: "pills.fill")
                        .font(.body)
                        .foregroundStyle(orderColor(order.orderStatus).gradient)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(order.medicationName)
                        .font(.headline)
                    Text("Patient: \(patient?.name ?? "Unknown")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        Text("Qty: \(order.quantityOrdered)")
                            .font(.caption)
                        Text("•")
                            .font(.caption)
                        Text(order.createdAt.relativeDateString)
                            .font(.caption)
                    }
                    .foregroundStyle(.secondary)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 4) {
                    Text(order.orderStatus.rawValue.capitalized)
                        .font(.caption2.bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .foregroundStyle(orderColor(order.orderStatus))
                        .background(Capsule().fill(orderColor(order.orderStatus).opacity(0.15)))
                    Text(order.paymentStatus.displayName)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(14)

            // Action buttons
            if order.orderStatus == .placed || order.orderStatus == .processing || order.orderStatus == .ready {
                Divider()
                HStack(spacing: 12) {
                    if order.orderStatus == .placed {
                        Button {
                            updateOrderStatus(order, to: .processing)
                        } label: {
                            Label("Process", systemImage: "gearshape.fill")
                                .font(.caption.bold())
                        }
                        .buttonStyle(.bordered)
                        .tint(.orange)
                    } else if order.orderStatus == .processing {
                        Button {
                            updateOrderStatus(order, to: .ready)
                        } label: {
                            Label("Mark Ready", systemImage: "checkmark.circle.fill")
                                .font(.caption.bold())
                        }
                        .buttonStyle(.bordered)
                        .tint(.green)
                    } else if order.orderStatus == .ready {
                        Button {
                            updateOrderStatus(order, to: .dispensed)
                        } label: {
                            Label("Dispense", systemImage: "shippingbox.fill")
                                .font(.caption.bold())
                        }
                        .buttonStyle(.bordered)
                        .tint(.teal)
                    }
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
        .glassCard()
    }

    private func orderColor(_ status: OrderStatus) -> Color {
        switch status {
        case .placed: .blue
        case .processing: .orange
        case .ready: .green
        case .dispensed: .teal
        case .cancelled: .red
        }
    }

    private func updateOrderStatus(_ order: MedicationOrder, to newStatus: OrderStatus) {
        withAnimation(.spring(response: 0.3)) {
            if let idx = dataStore.medicationOrders.firstIndex(where: { $0.id == order.id }) {
                dataStore.medicationOrders[idx].orderStatus = newStatus
                dataStore.medicationOrders[idx].updatedAt = Date()
            }
        }
    }
}

// MARK: - Pharmacy Inventory View

struct PharmacyInventoryView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var inventoryService: InventoryService
    @EnvironmentObject var auth: AuthService
    @State private var searchText = ""
    @State private var showRestockSheet = false
    @State private var restockItem: InventoryItem?
    @State private var restockQuantity = ""

    private let accentColor: Color = .green

    private var filteredInventory: [InventoryItem] {
        if searchText.isEmpty { return dataStore.inventory }
        return dataStore.inventory.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    // Stats
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            DashboardStatPill(icon: "shippingbox.fill", label: "Total", value: "\(dataStore.inventory.count)", color: .blue)
                            DashboardStatPill(icon: "exclamationmark.triangle.fill", label: "Low Stock", value: "\(dataStore.lowStockItems.count)", color: .orange)
                            DashboardStatPill(icon: "xmark.circle.fill", label: "Out of Stock", value: "\(dataStore.inventory.filter { $0.stockQuantity == 0 }.count)", color: .red)
                        }
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0)

                    ForEach(Array(filteredInventory.enumerated()), id: \.element.id) { index, item in
                        HStack(spacing: 14) {
                            Image(systemName: "pill.fill")
                                .font(.title3)
                                .foregroundStyle(item.currentStock <= item.minimumStock ? Color.red.gradient : Color.green.gradient)
                                .frame(width: 36)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name)
                                    .font(.headline)
                                HStack(spacing: 8) {
                                    Text("Unit: \(item.unit)")
                                    Text("•")
                                    Text("Min: \(item.minimumStock)")
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }

                            Spacer()

                            VStack(alignment: .trailing, spacing: 4) {
                                Text("\(item.currentStock)")
                                    .font(.headline.monospacedDigit())
                                    .contentTransition(.numericText())
                                    .foregroundStyle(item.currentStock <= item.minimumStock ? .red : .primary)
                                Text("in stock")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }

                            Button {
                                restockItem = item
                                restockQuantity = ""
                                showRestockSheet = true
                            } label: {
                                Image(systemName: "plus.circle.fill")
                                    .font(.title3)
                                    .foregroundStyle(.green.gradient)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(14)
                        .glassCard()
                        .padding(.horizontal, 20)
                        .animateOnAppear(delay: 0.05 + Double(index) * 0.04)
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
            .navigationTitle("Inventory")
            .searchable(text: $searchText, prompt: "Search medications")
            .sheet(isPresented: $showRestockSheet) {
                if let item = restockItem {
                    restockSheet(for: item)
                }
            }
        }
    }

    @ViewBuilder
    private func restockSheet(for item: InventoryItem) -> some View {
        NavigationStack {
            VStack(spacing: 24) {
                VStack(spacing: 8) {
                    Image(systemName: "shippingbox.fill")
                        .font(.system(size: 48))
                        .foregroundStyle(.green.gradient)
                    Text("Restock \(item.name)")
                        .font(.title3.bold())
                    Text("Current stock: \(item.currentStock) \(item.unit)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 20)

                FloatingTextField(icon: "number", placeholder: "Quantity to add", text: $restockQuantity, accentColor: .green)
                    .padding(.horizontal, 20)

                Button {
                    if let qty = Int(restockQuantity), qty > 0 {
                        if let idx = dataStore.inventory.firstIndex(where: { $0.id == item.id }) {
                            withAnimation {
                                dataStore.inventory[idx].stockQuantity += qty
                                dataStore.inventory[idx].lastRestockedAt = Date()
                                dataStore.inventory[idx].updatedAt = Date()
                            }
                        }
                        showRestockSheet = false
                    }
                } label: {
                    HStack {
                        Image(systemName: "plus.circle.fill")
                        Text("Restock")
                    }
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .buttonStyle(.glassProminent)
                .tint(Color.green)
                .disabled(Int(restockQuantity) ?? 0 <= 0)
                .padding(.horizontal, 20)

                Spacer()
            }
            .navigationTitle("Restock")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showRestockSheet = false }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Pharmacy Settings View

struct PharmacySettingsView: View {
    @EnvironmentObject var auth: AuthService
    @State private var showSignOutConfirmation = false
    private let accentColor: Color = .green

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
                        Text("Pharmacy Staff")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                    .glassCard()
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0)

                    VStack(alignment: .leading, spacing: 4) {
                        SectionHeader(title: "Pharmacy", icon: "pills.fill")
                            .padding(.horizontal, 20)
                        VStack(spacing: 0) {
                            SettingsRow(icon: "person.text.rectangle", title: "Profile", color: .green)
                            Divider().padding(.leading, 52)
                            SettingsRow(icon: "bell.badge.fill", title: "Notifications", color: .orange)
                            Divider().padding(.leading, 52)
                            SettingsRow(icon: "barcode.viewfinder", title: "Scanner Settings", color: .blue)
                            Divider().padding(.leading, 52)
                            SettingsRow(icon: "shippingbox.fill", title: "Reorder Thresholds", color: .purple)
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

                    Text("HMS v1.0.0 • Pharmacy Portal")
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
    PharmacyContentView()
        .environmentObject(AuthService())
        .environmentObject(HMSDataStore())
}
