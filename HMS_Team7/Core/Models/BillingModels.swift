import Foundation

// MARK: - Billing Domain (Supabase-backed)

struct ConsultationBill: Codable, Identifiable, Sendable {
    let id: UUID
    let consultationId: UUID
    let patientId: UUID
    let status: Status
    let createdAt: Date

    enum Status: String, Codable, Sendable {
        case open
        case locked
        case paid
        case cancelled
    }

    enum CodingKeys: String, CodingKey {
        case id
        case consultationId = "consultation_id"
        case patientId = "patient_id"
        case status
        case createdAt = "created_at"
    }
}

struct ConsultationBillItem: Codable, Identifiable, Sendable {
    let id: UUID
    let billId: UUID
    let itemType: ItemType
    let referenceId: UUID?
    let description: String
    let quantity: Int
    let unitPrice: Decimal
    let totalPrice: Decimal
    let status: Status
    let createdAt: Date

    enum ItemType: String, Codable, Sendable {
        case consultation
        case medicine
        case labTest = "lab_test"
    }

    enum Status: String, Codable, Sendable {
        case active
        case removed
    }

    enum CodingKeys: String, CodingKey {
        case id
        case billId = "bill_id"
        case itemType = "item_type"
        case referenceId = "reference_id"
        case description
        case quantity
        case unitPrice = "unit_price"
        case totalPrice = "total_price"
        case status
        case createdAt = "created_at"
    }
}

struct ConsultationPayment: Codable, Identifiable, Sendable {
    let id: UUID
    let billId: UUID
    let stripePaymentIntentId: String
    let amount: Decimal
    let status: Status
    let createdAt: Date

    enum Status: String, Codable, Sendable {
        case created
        case processing
        case succeeded
        case failed
        case refunded
    }

    enum CodingKeys: String, CodingKey {
        case id
        case billId = "bill_id"
        case stripePaymentIntentId = "stripe_payment_intent_id"
        case amount
        case status
        case createdAt = "created_at"
    }
}

struct ConsultationInvoice: Codable, Identifiable, Sendable {
    let id: UUID
    let billId: UUID
    let invoiceNumber: String
    let finalAmount: Decimal
    let itemsSnapshotJSON: [String: AnyCodable]
    let paidAt: Date
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case billId = "bill_id"
        case invoiceNumber = "invoice_number"
        case finalAmount = "final_amount"
        case itemsSnapshotJSON = "items_snapshot_json"
        case paidAt = "paid_at"
        case createdAt = "created_at"
    }
}

// MARK: - AnyCodable (minimal)

struct AnyCodable: Codable, Sendable {
    let value: Any

    init(_ value: Any) { self.value = value }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            value = NSNull()
        } else if let b = try? container.decode(Bool.self) {
            value = b
        } else if let i = try? container.decode(Int.self) {
            value = i
        } else if let d = try? container.decode(Double.self) {
            value = d
        } else if let s = try? container.decode(String.self) {
            value = s
        } else if let a = try? container.decode([AnyCodable].self) {
            value = a.map(\.value)
        } else if let o = try? container.decode([String: AnyCodable].self) {
            value = o.mapValues(\.value)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch value {
        case is NSNull:
            try container.encodeNil()
        case let b as Bool:
            try container.encode(b)
        case let i as Int:
            try container.encode(i)
        case let d as Double:
            try container.encode(d)
        case let s as String:
            try container.encode(s)
        case let a as [Any]:
            try container.encode(a.map(AnyCodable.init))
        case let o as [String: Any]:
            try container.encode(o.mapValues(AnyCodable.init))
        default:
            try container.encode(String(describing: value))
        }
    }
}

