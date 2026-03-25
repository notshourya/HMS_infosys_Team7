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

        let decoder = JSONDecoder.supabase
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            // Some RPCs may return a raw number or string; try decoding from raw.
            Logger.billing.error("[SupabaseBilling] Decode failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }
}

// MARK: - Edge Function response

struct StripePaymentIntentResponse: Codable, Sendable {
    let billId: UUID
    let paymentId: UUID?
    let stripePaymentIntentId: String
    let clientSecret: String
    let amount: Int
    let currency: String

    enum CodingKeys: String, CodingKey {
        case billId = "bill_id"
        case paymentId = "payment_id"
        case stripePaymentIntentId = "stripe_payment_intent_id"
        case clientSecret = "client_secret"
        case amount
        case currency
    }
}

// MARK: - Decoder helpers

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

private extension JSONDecoder {
    static var supabase: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { d in
            let c = try d.singleValueContainer()
            let s = try c.decode(String.self)
            // Supabase typically returns ISO8601 with fractional seconds.
            if let date = ISO8601DateFormatter.supabase.date(from: s) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Invalid date: \(s)")
        }
        return decoder
    }
}

private extension ISO8601DateFormatter {
    static let supabase: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
}

private extension Logger {
    static let billing = Logger(subsystem: "HMS", category: "Billing")
}

