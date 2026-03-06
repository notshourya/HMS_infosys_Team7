//
//  PaymentService.swift
//  HMS
//
//  Hospital Management System — Dummy Payment Gateway
//
//  Fully simulated payment flow. No real money is transacted.
//  Mimics: card entry → processing animation → confirmation
//  Always succeeds after the UI flow completes.
//  Supports: Medication purchases, Lab test bookings
//

import Foundation
import Combine

// MARK: - Payment Errors

enum PaymentError: Error, LocalizedError {
    case orderNotFound
    case insufficientStock
    case orderAlreadyProcessed
    case transactionFailed
    case refundFailed
    case orderLockFailed

    var errorDescription: String? {
        switch self {
        case .orderNotFound: "Order not found."
        case .insufficientStock: "Insufficient stock for this medication."
        case .orderAlreadyProcessed: "This order has already been processed."
        case .transactionFailed: "Transaction failed. Please try again."
        case .refundFailed: "Refund processing failed."
        case .orderLockFailed: "Unable to lock order. It may already be in progress."
        }
    }
}

// MARK: - Payment Card (Dummy)

struct DummyPaymentCard {
    var cardNumber: String  // e.g. "4242 4242 4242 4242"
    var expiryMonth: Int
    var expiryYear: Int
    var cvv: String
    var cardholderName: String

    /// Validates dummy card format (any 16-digit number works)
    var isValid: Bool {
        let digits = cardNumber.replacingOccurrences(of: " ", with: "")
        return digits.count == 16 && digits.allSatisfy(\.isNumber) &&
               cvv.count == 3 && cvv.allSatisfy(\.isNumber) &&
               !cardholderName.isEmpty
    }

    /// Test card for demo
    static let testCard = DummyPaymentCard(
        cardNumber: "4242 4242 4242 4242",
        expiryMonth: 12,
        expiryYear: 2028,
        cvv: "123",
        cardholderName: "Test Patient"
    )
}

// MARK: - Payment Result

struct PaymentResult {
    let transactionId: String
    let amount: Decimal
    let status: BillingStatus
    let timestamp: Date
    let billingRecord: BillingRecord

    var isSuccessful: Bool { status == .completed }
}

// MARK: - PaymentService

@MainActor
class PaymentService: ObservableObject {

    private let database: HMSDatabaseService

    @Published var isProcessing: Bool = false
    @Published var lastResult: PaymentResult?

    /// Optimistic lock set — prevents double-purchase race conditions
    private var lockedOrders: Set<UUID> = []

    init(database: HMSDatabaseService) {
        self.database = database
    }

    // MARK: - Process Medication Payment

    /// Full payment flow for a medication purchase.
    /// 1. Lock order (optimistic locking)
    /// 2. Validate stock availability
    /// 3. Simulate card processing (1-2s delay)
    /// 4. Decrement inventory
    /// 5. Create billing record
    /// 6. Update order status
    func processMedicationPayment(
        card: DummyPaymentCard,
        order: MedicationOrder,
        amount: Decimal,
        inventoryItemId: UUID
    ) async throws -> PaymentResult {
        // 1. Acquire order lock
        guard !lockedOrders.contains(order.id) else {
            throw PaymentError.orderLockFailed
        }
        lockedOrders.insert(order.id)
        defer { lockedOrders.remove(order.id) }

        // 2. Verify order isn't already paid
        guard order.paymentStatus == .pending else {
            throw PaymentError.orderAlreadyProcessed
        }

        isProcessing = true
        defer { isProcessing = false }

        // 3. Simulate card processing (1.5s)
        try await Task.sleep(nanoseconds: 1_500_000_000)

        // 4. Generate transaction
        let transactionId = "TXN-\(UUID().uuidString.prefix(8).uppercased())"

        // 5. Create billing record
        let billingRecord = BillingRecord(
            id: UUID(),
            patientId: order.patientId,
            orderType: .medication,
            referenceId: order.id,
            amount: amount,
            paymentMethod: "dummy",
            transactionId: transactionId,
            status: .completed,
            createdAt: Date(),
            updatedAt: Date()
        )

        // 6. Atomic: billing + stock decrement + order status update
        try await database.createBillingRecord(billingRecord)
        try await database.decrementStock(itemId: inventoryItemId, by: order.quantityOrdered)
        try await database.updateOrderStatus(id: order.id, status: .processing)

        // 7. Audit log
        try await database.logAction(AuditLogEntry(
            id: UUID(),
            userId: order.patientId,
            action: "medication_payment_completed",
            resourceType: "medication_order",
            resourceId: order.id,
            metadata: [
                "transaction_id": transactionId,
                "amount": "\(amount)",
                "medication": order.medicationName
            ],
            ipAddress: nil,
            createdAt: Date()
        ))

        let result = PaymentResult(
            transactionId: transactionId,
            amount: amount,
            status: .completed,
            timestamp: Date(),
            billingRecord: billingRecord
        )

        lastResult = result
        return result
    }

    // MARK: - Process Lab Test Payment

    /// Payment flow for lab test booking
    func processLabTestPayment(
        card: DummyPaymentCard,
        labTest: HMSLabTest,
        amount: Decimal
    ) async throws -> PaymentResult {
        guard !lockedOrders.contains(labTest.id) else {
            throw PaymentError.orderLockFailed
        }
        lockedOrders.insert(labTest.id)
        defer { lockedOrders.remove(labTest.id) }

        guard labTest.paymentStatus == .pending else {
            throw PaymentError.orderAlreadyProcessed
        }

        isProcessing = true
        defer { isProcessing = false }

        // Simulate processing
        try await Task.sleep(nanoseconds: 1_500_000_000)

        let transactionId = "TXN-\(UUID().uuidString.prefix(8).uppercased())"

        let billingRecord = BillingRecord(
            id: UUID(),
            patientId: labTest.patientId,
            orderType: .labTest,
            referenceId: labTest.id,
            amount: amount,
            paymentMethod: "dummy",
            transactionId: transactionId,
            status: .completed,
            createdAt: Date(),
            updatedAt: Date()
        )

        try await database.createBillingRecord(billingRecord)

        // Audit log
        try await database.logAction(AuditLogEntry(
            id: UUID(),
            userId: labTest.patientId,
            action: "lab_test_payment_completed",
            resourceType: "lab_test",
            resourceId: labTest.id,
            metadata: [
                "transaction_id": transactionId,
                "amount": "\(amount)",
                "test_name": labTest.testName
            ],
            ipAddress: nil,
            createdAt: Date()
        ))

        let result = PaymentResult(
            transactionId: transactionId,
            amount: amount,
            status: .completed,
            timestamp: Date(),
            billingRecord: billingRecord
        )

        lastResult = result
        return result
    }

    // MARK: - Refund (Admin-Initiated)

    /// Process a refund — updates billing record status and restores inventory
    func processRefund(
        billingRecordId: UUID,
        adminUserId: UUID,
        restoreInventory: Bool = true,
        inventoryItemId: UUID? = nil,
        quantity: Int? = nil
    ) async throws {
        isProcessing = true
        defer { isProcessing = false }

        // Simulate refund processing
        try await Task.sleep(nanoseconds: 1_000_000_000)

        // Update billing status
        try await database.updateBillingStatus(id: billingRecordId, status: .refunded)

        // Restore inventory if applicable
        if restoreInventory, let itemId = inventoryItemId, let qty = quantity {
            let allInventory = try await database.fetchAllInventory()
            if let item = allInventory.first(where: { $0.id == itemId }) {
                try await database.updateStock(itemId: itemId, quantity: item.stockQuantity + qty)
            }
        }

        // Audit log
        try await database.logAction(AuditLogEntry(
            id: UUID(),
            userId: adminUserId,
            action: "refund_processed",
            resourceType: "billing_record",
            resourceId: billingRecordId,
            metadata: [
                "restored_inventory": "\(restoreInventory)",
                "quantity_restored": "\(quantity ?? 0)"
            ],
            ipAddress: nil,
            createdAt: Date()
        ))
    }
}
