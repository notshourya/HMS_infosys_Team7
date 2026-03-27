//
//  AdminInventoryView.swift
//  HMS
//
//  Hospital Management System — Admin Inventory Management
//

import SwiftUI

struct AdminInventoryView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService
    @Environment(\.dismiss) var dismiss

    @State private var searchText = ""
    @State private var showLowStockOnly = false
    private let accentColor: Color = .teal

    private var filteredInventory: [InventoryItem] {
        var list = dataStore.inventory
        if showLowStockOnly {
            list = list.filter { $0.stockQuantity <= $0.reorderThreshold }
        }
        if !searchText.isEmpty {
            list = list.filter { $0.medicationName.localizedCaseInsensitiveContains(searchText) }
        }
        return list.sorted { $0.medicationName < $1.medicationName }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // Stats
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            DashboardStatPill(icon: "shippingbox.fill", label: "Total Items", value: "\(dataStore.inventory.count)", color: .blue)
                            DashboardStatPill(icon: "exclamationmark.triangle.fill", label: "Low Stock", value: "\(dataStore.lowStockItems.count)", color: .orange)
                            DashboardStatPill(icon: "number.circle.fill", label: "Total Units", value: "\(dataStore.inventory.reduce(0) { $0 + $1.stockQuantity })", color: .green)
                        }
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0)

                    // Toggle
                    HStack {
                        Toggle(isOn: $showLowStockOnly.animation(.spring(response: 0.3))) {
                            Label("Low Stock Only", systemImage: "exclamationmark.triangle.fill")
                                .font(.subheadline)
                        }
                        .tint(.orange)
                    }
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0.05)

                    // Inventory List
                    LazyVStack(spacing: 12) {
                        ForEach(Array(filteredInventory.enumerated()), id: \.element.id) { index, item in
                            inventoryCard(item)
                                .animateOnAppear(delay: 0.1 + Double(index) * 0.04)
                        }
                    }
                    .padding(.horizontal, 20)

                    if filteredInventory.isEmpty {
                        EmptyStateView(
                            icon: "shippingbox",
                            title: "No Items",
                            message: "No inventory items match the current filter."
                        )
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
            .refreshable {
                if let token = auth.currentAccessToken {
                    await dataStore.refreshInventoryData(accessToken: token)
                }
            }
            .task {
                if let token = auth.currentAccessToken {
                    await dataStore.refreshInventoryData(accessToken: token)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close", role: .destructive) {
                        dismiss()
                    }
                    .tint(.red)
                }
            }
        }
    }

    @ViewBuilder
    private func inventoryCard(_ item: InventoryItem) -> some View {
        let isLow = item.stockQuantity <= item.reorderThreshold

        VStack(spacing: 0) {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill((isLow ? Color.red : Color.green).opacity(0.15))
                        .frame(width: 44, height: 44)
                    Image(systemName: "pill.fill")
                        .font(.body)
                        .foregroundStyle((isLow ? Color.red : Color.green).gradient)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(item.medicationName)
                        .font(.headline)
                    Text("Unit: \(item.unit) • Reorder at: \(item.reorderThreshold)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 4) {
                    Text("\(item.stockQuantity)")
                        .font(.title3.bold().monospacedDigit())
                        .foregroundStyle(isLow ? .red : .primary)
                    Text("in stock")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(14)

            if isLow {
                Divider()
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Text("Below reorder threshold (\(item.reorderThreshold))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        // Reorder
                    } label: {
                        Text("Reorder")
                            .font(.caption.bold())
                    }
                    .buttonStyle(.bordered)
                    .tint(.orange)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
        .glassCard()
    }
}

#Preview {
    AdminInventoryView()
        .environmentObject(HMSDataStore())
        .environmentObject(AuthService())
}
