//
//  InventoryService.swift
//  HMS
//
//  Hospital Management System — Inventory Management Service
//
//  Manages: Stock tracking, reorder alerts, stock decrement (atomic),
//  low-stock monitoring, restock operations.
//

import Foundation
import Combine
import os

// MARK: - Inventory Errors

enum InventoryError: Error, LocalizedError {
    case itemNotFound
    case insufficientStock(available: Int, requested: Int)
    case restockFailed
    case negativQuantity

    var errorDescription: String? {
        switch self {
        case .itemNotFound: "Inventory item not found."
        case .insufficientStock(let available, let requested):
            "Insufficient stock: \(available) available, \(requested) requested."
        case .restockFailed: "Failed to restock item."
        case .negativQuantity: "Quantity cannot be negative."
        }
    }
}

// MARK: - Reorder Alert

struct ReorderAlert: Identifiable {
    let id: UUID
    let item: InventoryItem
    let currentStock: Int
    let threshold: Int
    let deficit: Int
    let createdAt: Date

    var urgency: AlertUrgency {
        if currentStock == 0 { return .critical }
        if currentStock <= threshold / 2 { return .high }
        return .medium
    }
}

enum AlertUrgency: String, CaseIterable {
    case critical
    case high
    case medium

    var displayName: String {
        switch self {
        case .critical: "Critical"
        case .high: "High"
        case .medium: "Medium"
        }
    }

    var icon: String {
        switch self {
        case .critical: "exclamationmark.triangle.fill"
        case .high: "exclamationmark.circle.fill"
        case .medium: "info.circle.fill"
        }
    }
}

// MARK: - InventoryService

@MainActor
class InventoryService: ObservableObject {

    private let database: HMSDatabaseService

    @Published var inventory: [InventoryItem] = []
    @Published var reorderAlerts: [ReorderAlert] = []
    @Published var isLoading: Bool = false

    init(database: HMSDatabaseService) {
        self.database = database
    }

    // MARK: - Load Inventory

    func loadInventory() async {
        isLoading = true
        defer { isLoading = false }

        do {
            inventory = try await database.fetchAllInventory()
            updateReorderAlerts()
        } catch {
            Logger.inventory.error("Failed to load inventory: \(error)")
        }
    }

    func loadLowStockItems() async -> [InventoryItem] {
        do {
            return try await database.fetchLowStockItems()
        } catch {
            Logger.inventory.error("Failed to load low stock: \(error)")
            return []
        }
    }

    // MARK: - Stock Operations

    /// Decrement stock for a medication purchase. Validates availability first.
    func decrementStock(itemId: UUID, quantity: Int) async throws {
        guard quantity > 0 else { throw InventoryError.negativQuantity }

        guard let item = inventory.first(where: { $0.id == itemId }) else {
            throw InventoryError.itemNotFound
        }

        guard item.stockQuantity >= quantity else {
            throw InventoryError.insufficientStock(
                available: item.stockQuantity,
                requested: quantity
            )
        }

        try await database.decrementStock(itemId: itemId, by: quantity)

        // Update local state
        if let index = inventory.firstIndex(where: { $0.id == itemId }) {
            inventory[index].stockQuantity -= quantity
            inventory[index].updatedAt = Date()
        }

        updateReorderAlerts()
    }

    /// Restock an item (pharmacy staff / admin operation)
    func restockItem(itemId: UUID, additionalQuantity: Int, adminUserId: UUID) async throws {
        guard additionalQuantity > 0 else { throw InventoryError.negativQuantity }

        guard let item = inventory.first(where: { $0.id == itemId }) else {
            throw InventoryError.itemNotFound
        }

        let newQuantity = item.stockQuantity + additionalQuantity
        try await database.updateStock(itemId: itemId, quantity: newQuantity)

        // Audit log
        try await database.logAction(AuditLogEntry(
            id: UUID(),
            userId: adminUserId,
            action: "inventory_restocked",
            resourceType: "inventory_item",
            resourceId: itemId,
            metadata: [
                "medication": item.medicationName,
                "previous_stock": "\(item.stockQuantity)",
                "added": "\(additionalQuantity)",
                "new_stock": "\(newQuantity)"
            ],
            ipAddress: nil,
            createdAt: Date()
        ))

        // Update local state
        if let index = inventory.firstIndex(where: { $0.id == itemId }) {
            inventory[index].stockQuantity = newQuantity
            inventory[index].lastRestockedAt = Date()
            inventory[index].updatedAt = Date()
        }

        updateReorderAlerts()
    }

    // MARK: - Stock Availability Check

    /// Check if sufficient stock exists for an order
    func checkAvailability(medicationName: String, quantity: Int) -> (available: Bool, item: InventoryItem?) {
        guard let item = inventory.first(where: { $0.medicationName == medicationName }) else {
            return (false, nil)
        }
        return (item.stockQuantity >= quantity, item)
    }

    /// Find inventory item by medication name
    func findItem(medicationName: String) -> InventoryItem? {
        inventory.first { $0.medicationName.lowercased() == medicationName.lowercased() }
    }

    // MARK: - Reorder Alerts

    private func updateReorderAlerts() {
        reorderAlerts = inventory
            .filter { $0.stockQuantity <= $0.reorderThreshold }
            .map { item in
                ReorderAlert(
                    id: item.id,
                    item: item,
                    currentStock: item.stockQuantity,
                    threshold: item.reorderThreshold,
                    deficit: max(0, item.reorderThreshold - item.stockQuantity),
                    createdAt: Date()
                )
            }
            .sorted { $0.urgency.rawValue < $1.urgency.rawValue } // Critical first
    }

    var lowStockCount: Int {
        inventory.filter { $0.stockQuantity <= $0.reorderThreshold }.count
    }

    var outOfStockCount: Int {
        inventory.filter { $0.stockQuantity == 0 }.count
    }

    var totalItems: Int {
        inventory.count
    }

    var totalStockValue: Int {
        inventory.reduce(0) { $0 + $1.stockQuantity }
    }
}
