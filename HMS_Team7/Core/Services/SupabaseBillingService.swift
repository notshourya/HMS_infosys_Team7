import Foundation
import os

enum SupabaseBillingError: Error, LocalizedError {
    case notConfigured
    case missingAccessToken
    case invalidResponse
    case http(Int, String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Supabase is not configured."
        case .missingAccessToken:
            return "Missing access token."
        case .invalidResponse:
            return "Invalid server response."
        case .http(let code, let message):
            return "Billing request failed (HTTP \(code)): \(message)"
        }
    }
}

// MARK: - Edge Function response (Extension Trick applied)

nonisolated struct StripePaymentIntentResponse: Sendable {
    let billId: UUID
    let paymentId: UUID?
    let stripePaymentIntentId: String
    let clientSecret: String
    let amount: Int
    let currency: String
}

nonisolated extension StripePaymentIntentResponse: Codable {
    enum CodingKeys: String, CodingKey {
        case billId = "bill_id"
        case paymentId = "payment_id"
        case stripePaymentIntentId = "stripe_payment_intent_id"
        case clientSecret = "client_secret"
        case amount
        case currency
    }
}

// MARK: - Billing item model (Extension Trick applied)

/// Represents one line-item in a medication bill sent to the create_medication_bill RPC.
struct MedicationBillItem: Sendable {
    let referenceId: UUID
    let description: String
    let quantity: Int
    let unitPrice: Decimal
}

extension MedicationBillItem: Encodable {
    enum CodingKeys: String, CodingKey {
        case referenceId = "reference_id"
        case description
        case quantity
        case unitPrice   = "unit_price"
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(referenceId.uuidString.lowercased(), forKey: .referenceId)
        try container.encode(description, forKey: .description)
        try container.encode(quantity, forKey: .quantity)
        // Encode Decimal as a Double so JSON is a number, not a string
        try container.encode(NSDecimalNumber(decimal: unitPrice).doubleValue, forKey: .unitPrice)
    }
}

// MARK: - Logger (Removed unsafe flag)

private extension Logger {
    nonisolated static let billing = Logger(subsystem: "HMS", category: "Billing")
}

// MARK: - Service Actor

/// Read-only billing queries + safe RPC calls + Edge Function calls.
/// IMPORTANT: The app must never directly insert/update/delete billing tables.
actor SupabaseBillingService {
    private let url: URL
    private let anonKey: String
    private let accessTokenProvider: @Sendable () -> String?

    init(accessTokenProvider: @escaping @Sendable () -> String?) throws {
        guard let baseURL = SupabaseConfig.url, !SupabaseConfig.anonKey.isEmpty else {
            throw SupabaseBillingError.notConfigured
        }
        self.url = baseURL
        self.anonKey = SupabaseConfig.anonKey
        self.accessTokenProvider = accessTokenProvider
    }

    // MARK: - Public API (Patient)

    func fetchMyBills() async throws -> [ConsultationBill] {
        try await get(path: "/rest/v1/bills", queryItems: [
            URLQueryItem(name: "select", value: "id,consultation_id,patient_id,status,created_at"),
            URLQueryItem(name: "order", value: "created_at.desc"),
        ])
    }

    // MARK: - Public API (Admin)

    func fetchAdminInvoices() async throws -> [AdminBillingInvoice] {
        let rows: [AdminInvoiceFetchRow] = try await get(path: "/rest/v1/invoices", queryItems: [
            URLQueryItem(
                name: "select",
                value: "id,bill_id,patient_id,invoice_number,final_amount,items_snapshot_json,paid_at,created_at"
            ),
            URLQueryItem(name: "order", value: "paid_at.desc"),
        ])

        let patientIDs = Array(Set(rows.map(\.patientId)))
        let profilesByID: [UUID: String]
        if patientIDs.isEmpty {
            profilesByID = [:]
        } else {
            let idList = patientIDs
                .map { $0.uuidString.lowercased() }
                .joined(separator: ",")
            let profiles: [AdminInvoiceProfileLookupRow] = try await get(path: "/rest/v1/profiles", queryItems: [
                URLQueryItem(name: "select", value: "id,full_name"),
                URLQueryItem(name: "id", value: "in.(\(idList))"),
            ])
            profilesByID = Dictionary(uniqueKeysWithValues: profiles.map { profile in
                let trimmedName = profile.fullName?.trimmingCharacters(in: .whitespacesAndNewlines)
                return (profile.id, (trimmedName?.isEmpty == false ? trimmedName : nil) ?? "Unknown")
            })
        }

        return rows.map { row in
            return AdminBillingInvoice(
                invoiceId: row.id,
                invoiceNumber: row.invoiceNumber,
                patientName: profilesByID[row.patientId] ?? "Unknown",
                patientId: row.patientId,
                billStatus: .paid,
                finalAmount: row.finalAmount,
                createdAt: row.paidAt ?? row.createdAt,
                itemsSnapshotJSON: row.itemsSnapshotJSON
            )
        }
    }

    /// Fetches all bills with patient_id and status — no profile join here.
    /// The ViewModel resolves names separately via fetchProfileName(userId:).
    func fetchAllBillsAdmin() async throws -> [ConsultationBill] {
        try await get(path: "/rest/v1/bills", queryItems: [
            URLQueryItem(name: "select", value: "id,consultation_id,patient_id,status,created_at"),
            URLQueryItem(name: "order",  value: "created_at.desc"),
        ])
    }

    /// Fetches final_amount from invoices only — no join to profiles, to avoid the missing FK error.
    func fetchInvoiceTotals() async throws -> [InvoiceTotalRow] {
        try await get(path: "/rest/v1/invoices", queryItems: [
            URLQueryItem(name: "select", value: "id,bill_id,final_amount,paid_at"),
        ])
    }

    /// Fetches the full_name for a given user_id from the profiles table.
    func fetchProfileName(userId: UUID) async throws -> String? {
        struct ProfileRow: Decodable { let fullName: String?; enum CodingKeys: String, CodingKey { case fullName = "full_name" } }
        let rows: [ProfileRow] = try await get(path: "/rest/v1/profiles", queryItems: [
            URLQueryItem(name: "user_id", value: "eq.\(userId.uuidString.lowercased())"),
            URLQueryItem(name: "select",  value: "full_name"),
            URLQueryItem(name: "limit",   value: "1"),
        ])
        return rows.first?.fullName
    }

    /// Fetches the first bill_item for a bill to determine the bill type.
    func fetchFirstBillItem(billId: UUID) async throws -> ConsultationBillItem? {
        let rows: [ConsultationBillItem] = try await get(path: "/rest/v1/bill_items", queryItems: [
            URLQueryItem(name: "bill_id", value: "eq.\(billId.uuidString.lowercased())"),
            URLQueryItem(name: "select", value: "id,bill_id,item_type,reference_id,description,quantity,unit_price,total_price,status,created_at"),
            URLQueryItem(name: "order",  value: "created_at.asc"),
            URLQueryItem(name: "limit",  value: "1"),
        ])
        return rows.first
    }

    func fetchBillItems(billId: UUID) async throws -> [ConsultationBillItem] {
        try await get(path: "/rest/v1/bill_items", queryItems: [
            URLQueryItem(name: "bill_id", value: "eq.\(billId.uuidString.lowercased())"),
            URLQueryItem(name: "select", value: "id,bill_id,item_type,reference_id,description,quantity,unit_price,total_price,status,created_at"),
            URLQueryItem(name: "order", value: "created_at.asc"),
        ])
    }

    func computeBillTotal(billId: UUID) async throws -> Decimal {
        let total: DecimalNumberWrapper = try await postRPC(
            function: "compute_bill_total",
            payload: ["p_bill_id": billId.uuidString.lowercased()]
        )
        return total.value.decimalValue
    }

    func createStripePaymentIntent(billId: UUID) async throws -> StripePaymentIntentResponse {
        try await postEdgeFunction(
            functionName: "create-stripe-payment-intent",
            payload: ["bill_id": billId.uuidString.lowercased()]
        )
    }

    func fetchBill(billId: UUID) async throws -> ConsultationBill? {
        let results: [ConsultationBill] = try await get(path: "/rest/v1/bills", queryItems: [
            URLQueryItem(name: "id", value: "eq.\(billId.uuidString.lowercased())"),
            URLQueryItem(name: "select", value: "id,consultation_id,patient_id,status,created_at"),
            URLQueryItem(name: "limit", value: "1"),
        ])
        return results.first
    }

    /// Returns the invoice for a bill (only exists once the bill is paid).
    func fetchInvoice(billId: UUID) async throws -> ConsultationInvoice? {
        let rows: [ConsultationInvoice] = try await get(path: "/rest/v1/invoices", queryItems: [
            URLQueryItem(name: "bill_id", value: "eq.\(billId.uuidString.lowercased())"),
            URLQueryItem(name: "select", value: "id,bill_id,invoice_number,final_amount,items_snapshot_json,paid_at,created_at"),
            URLQueryItem(name: "limit", value: "1"),
        ])
        return rows.first
    }

    /// Fetches lightweight appointment info needed for the bill detail card.
    func fetchAppointmentBrief(appointmentId: UUID) async throws -> BillAppointmentBrief? {
        let rows: [BillAppointmentBrief] = try await get(path: "/rest/v1/appointments", queryItems: [
            URLQueryItem(name: "id", value: "eq.\(appointmentId.uuidString.lowercased())"),
            URLQueryItem(name: "select", value: "id,scheduled_date,time_slot,doctor_id"),
            URLQueryItem(name: "limit", value: "1"),
        ])
        return rows.first
    }

    /// Looks up a doctor's full_name from profiles by their profile id (used for doctor_id on appointments).
    func fetchDoctorName(byId profileId: UUID) async throws -> String? {
        struct Row: Decodable { let fullName: String?; enum CodingKeys: String, CodingKey { case fullName = "full_name" } }
        // Try by profile id first, then fall back to user_id
        var rows: [Row] = try await get(path: "/rest/v1/profiles", queryItems: [
            URLQueryItem(name: "id", value: "eq.\(profileId.uuidString.lowercased())"),
            URLQueryItem(name: "select", value: "full_name"),
            URLQueryItem(name: "limit", value: "1"),
        ])
        if rows.isEmpty {
            rows = try await get(path: "/rest/v1/profiles", queryItems: [
                URLQueryItem(name: "user_id", value: "eq.\(profileId.uuidString.lowercased())"),
                URLQueryItem(name: "select", value: "full_name"),
                URLQueryItem(name: "limit", value: "1"),
            ])
        }
        return rows.first?.fullName
    }

    /// Creates a ₹200 consultation bill for an appointment and returns the new bill's UUID.
    /// Calls: POST /rest/v1/rpc/create_appointment_bill
    /// Idempotent — returns the existing open bill id if one already exists for this appointment.
    func createAppointmentBill(appointmentId: UUID, patientId: UUID) async throws -> UUID {
        let wrapper: UUIDWrapper = try await postRPC(
            function: "create_appointment_bill",
            payload: [
                "p_appointment_id": appointmentId.uuidString.lowercased(),
                "p_patient_id":     patientId.uuidString.lowercased()
            ]
        )
        return wrapper.value
    }

    /// Creates a medication bill for a set of prescribed items and returns the new bill UUID.
    /// Calls: POST /rest/v1/rpc/create_medication_bill
    func createMedicationBill(
        prescriptionId: UUID,
        patientId: UUID,
        items: [MedicationBillItem]
    ) async throws -> UUID {
        struct Payload: Encodable {
            let p_prescription_id: String
            let p_patient_id: String
            let p_items: [MedicationBillItem]
        }
        let wrapper: UUIDWrapper = try await postRPCEncodable(
            function: "create_medication_bill",
            payload: Payload(
                p_prescription_id: prescriptionId.uuidString.lowercased(),
                p_patient_id: patientId.uuidString.lowercased(),
                p_items: items
            )
        )
        return wrapper.value
    }

    /// Creates a lab test bill (single flat fee of ₹300) and returns the new bill UUID.
    /// Calls: POST /rest/v1/rpc/create_lab_bill
    func createLabBill(
        labTestId: UUID,
        patientId: UUID
    ) async throws -> UUID {
        struct Payload: Encodable {
            let p_lab_test_id: String
            let p_patient_id:  String
        }
        let wrapper: UUIDWrapper = try await postRPCEncodable(
            function: "create_lab_bill",
            payload: Payload(
                p_lab_test_id: labTestId.uuidString.lowercased(),
                p_patient_id:  patientId.uuidString.lowercased()
            )
        )
        return wrapper.value
    }

    /// Updates lab_tests row: sets payment_status = 'paid' and status = 'booked'.
    /// Must only be called after Stripe payment has completed successfully.
    func confirmLabTestBooked(labTestId: UUID) async throws {
        let token = try requireAccessToken()
        let patchURL = url
            .appendingPathComponent("rest/v1/lab_tests")
            .appending(queryItems: [
                URLQueryItem(name: "id", value: "eq.\(labTestId.uuidString.lowercased())"),
            ])

        struct Patch: Encodable {
            let payment_status: String
            let status: String
        }
        var req = buildRequest(url: patchURL, method: "PATCH", token: token)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        req.httpBody = try JSONEncoder().encode(Patch(payment_status: "paid", status: "booked"))

        let (_, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw SupabaseBillingError.http(http.statusCode, "confirmLabTestBooked failed")
        }
    }

    // MARK: - Networking

    private func requireAccessToken() throws -> String {
        guard let token = accessTokenProvider(), !token.isEmpty else {
            throw SupabaseBillingError.missingAccessToken
        }
        return token
    }

    private func buildRequest(url: URL, method: String, token: String) -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue(anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        return req
    }

    private func get<T: Decodable>(path: String, queryItems: [URLQueryItem]) async throws -> T {
        let token = try requireAccessToken()
        var components = URLComponents(url: url.appendingPathComponent(path), resolvingAgainstBaseURL: false)
        components?.queryItems = queryItems
        guard let finalURL = components?.url else { throw SupabaseBillingError.invalidResponse }

        var req = buildRequest(url: finalURL, method: "GET", token: token)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let (data, response) = try await URLSession.shared.data(for: req)
        return try decodeOrThrow(data: data, response: response)
    }

    private func postRPC<T: Decodable>(function: String, payload: [String: String]) async throws -> T {
        let token = try requireAccessToken()
        let rpcURL = url
            .appendingPathComponent("rest")
            .appendingPathComponent("v1")
            .appendingPathComponent("rpc")
            .appendingPathComponent(function)

        var req = buildRequest(url: rpcURL, method: "POST", token: token)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(payload)

        let (data, response) = try await URLSession.shared.data(for: req)
        return try decodeOrThrow(data: data, response: response)
    }

    private func postRPCEncodable<P: Encodable, T: Decodable>(function: String, payload: P) async throws -> T {
        let token = try requireAccessToken()
        let rpcURL = url
            .appendingPathComponent("rest")
            .appendingPathComponent("v1")
            .appendingPathComponent("rpc")
            .appendingPathComponent(function)

        var req = buildRequest(url: rpcURL, method: "POST", token: token)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(payload)

        let (data, response) = try await URLSession.shared.data(for: req)
        return try decodeOrThrow(data: data, response: response)
    }

    private func postEdgeFunction<T: Decodable>(functionName: String, payload: [String: String]) async throws -> T {
        let userToken = try requireAccessToken()
        let fnURL = url
            .appendingPathComponent("functions")
            .appendingPathComponent("v1")
            .appendingPathComponent(functionName)

        // Use anon key as the function JWT (so the gateway always accepts it),
        // and send the user JWT separately for row-level auth inside the function.
        var req = buildRequest(url: fnURL, method: "POST", token: anonKey)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(anonKey)", forHTTPHeaderField: "Authorization")
        req.setValue(userToken, forHTTPHeaderField: "X-Supabase-User-Token")
        req.httpBody = try JSONEncoder().encode(payload)

        let (data, response) = try await URLSession.shared.data(for: req)
        return try decodeOrThrow(data: data, response: response)
    }

    private func decodeOrThrow<T: Decodable>(data: Data, response: URLResponse) throws -> T {
        guard let http = response as? HTTPURLResponse else { throw SupabaseBillingError.invalidResponse }
        guard (200...299).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? "<non-utf8>"
            Logger.billing.error("[SupabaseBilling] HTTP \(http.statusCode, privacy: .public) body=\(body, privacy: .public)")
            throw SupabaseBillingError.http(http.statusCode, body)
        }

        let decoder = supabaseJSONDecoder()
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            Logger.billing.error("[SupabaseBilling] Decode failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    // MARK: - Private Actor DTOs & Factory Methods

    private func supabaseJSONDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { d in
            let c = try d.singleValueContainer()
            let s = try c.decode(String.self)
            
            let fWithFractional = ISO8601DateFormatter()
            fWithFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = fWithFractional.date(from: s) {
                return date
            }
            
            let fFallback = ISO8601DateFormatter()
            fFallback.formatOptions = [.withInternetDateTime]
            if let date = fFallback.date(from: s) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Invalid date: \(s)")
        }
        return decoder
    }

    private struct UUIDWrapper: Decodable, Sendable {
        let value: UUID

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            guard let uuid = UUID(uuidString: string) else {
                throw DecodingError.dataCorruptedError(
                    in: container,
                    debugDescription: "Expected UUID string, got: \(string)"
                )
            }
            value = uuid
        }
    }

    private struct DecimalNumberWrapper: Decodable {
        let value: NSDecimalNumber

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let s = try? container.decode(String.self) {
                value = NSDecimalNumber(string: s)
                return
            }
            if let d = try? container.decode(Double.self) {
                value = NSDecimalNumber(value: d)
                return
            }
            value = NSDecimalNumber(string: "0")
        }
    }

    private struct AdminInvoiceFetchRow: Decodable, Sendable {
        let id: UUID
        let billId: UUID?
        let patientId: UUID
        let invoiceNumber: String
        let finalAmount: Decimal
        let itemsSnapshotJSON: [AnyCodable]
        let paidAt: Date?
        let createdAt: Date

        enum CodingKeys: String, CodingKey {
            case id
            case billId = "bill_id"
            case patientId = "patient_id"
            case invoiceNumber = "invoice_number"
            case finalAmount = "final_amount"
            case itemsSnapshotJSON = "items_snapshot_json"
            case paidAt = "paid_at"
            case createdAt = "created_at"
        }
    }

    private struct AdminInvoiceProfileLookupRow: Decodable, Sendable {
        let id: UUID
        let fullName: String?

        enum CodingKeys: String, CodingKey {
            case id
            case fullName = "full_name"
        }
    }
}
