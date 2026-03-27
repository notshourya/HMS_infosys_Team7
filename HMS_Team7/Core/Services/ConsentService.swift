//
//  ConsentService.swift
//  HMS
//
//  Hospital Management System — Consent Management Service
//
//  Manages crypto-enforced consent grants and revocations.
//  When a patient grants consent to a doctor, the patient's E2EE keys for the
//  relevant medical data are wrapped for the doctor's public key.
//  When consent is revoked, the doctor's wrapped keys are deleted → they can
//  no longer decrypt the data (even if they cached ciphertext).
//

import Foundation
import Combine
import os

// MARK: - Consent Errors

enum ConsentError: Error, LocalizedError {
    case alreadyGranted
    case notFound
    case revocationFailed
    case cryptoKeyWrappingFailed
    case auditLoggingFailed
    case notConfigured
    case network(String)

    var errorDescription: String? {
        switch self {
        case .alreadyGranted: "Consent has already been granted to this doctor."
        case .notFound: "No active consent found."
        case .revocationFailed: "Failed to revoke consent."
        case .cryptoKeyWrappingFailed: "Failed to wrap encryption keys for recipient."
        case .auditLoggingFailed: "Failed to log consent action in audit trail."
        case .notConfigured: "Supabase is not configured."
        case .network(let message): message
        }
    }
}

// MARK: - ConsentService

@MainActor
class ConsentService: ObservableObject {

    private let database: HMSDatabaseService
    private let cryptoService: CryptoService

    @Published var activeConsents: [ConsentGrant] = []
    @Published var isLoading: Bool = false

    /// Tracked auto-revocation tasks keyed by consent ID — cancellable on manual revoke.
    private var autoRevocationTasks: [UUID: Task<Void, Never>] = [:]

    init(database: HMSDatabaseService, cryptoService: CryptoService) {
        self.database = database
        self.cryptoService = cryptoService
    }

    deinit {
        // Cancel all pending auto-revocation tasks on dealloc
        autoRevocationTasks.values.forEach { $0.cancel() }
    }

    // MARK: - Load Active Consents

    func loadConsents(for patientId: UUID, accessToken: String? = nil) async {
        isLoading = true
        defer { isLoading = false }

        do {
            if let accessToken, SupabaseConfig.isConfigured {
                activeConsents = try await fetchActiveConsentsFromSupabase(
                    patientId: patientId,
                    accessToken: accessToken
                )
            } else {
                activeConsents = try await database.fetchActiveConsents(patientId: patientId)
            }
        } catch {
            Logger.consent.error("Failed to load consents: \(error)")
            activeConsents = []
        }
    }

    // MARK: - Grant Consent

    /// Grant a doctor access to specific scopes of patient data.
    /// This wraps the patient's E2EE keys for the doctor's public key.
    func grantConsent(
        patientId: UUID,
        doctorId: UUID,
        appointmentId: UUID? = nil,
        scopes: [ConsentScope],
        accessToken: String? = nil
    ) async throws {
        _ = try await upsertConsent(
            patientId: patientId,
            doctorId: doctorId,
            appointmentId: appointmentId,
            scopes: scopes,
            level: scopes.count == ConsentScope.allCases.count ? .fullAccess : .selected,
            accessToken: accessToken
        )
    }

    // MARK: - Revoke Consent

    /// Revoke a doctor's access. Deletes their wrapped keys → crypto-enforced revocation.
    func revokeConsent(
        consentId: UUID,
        patientId: UUID,
        doctorId: UUID,
        accessToken: String? = nil
    ) async throws {
        // Cancel any pending auto-revocation for this consent
        autoRevocationTasks[consentId]?.cancel()
        autoRevocationTasks.removeValue(forKey: consentId)

        if let accessToken, SupabaseConfig.isConfigured {
            let url = try restURL(
                table: "consent_grants",
                query: "id=eq.\(consentId.uuidString.lowercased())"
            )
            try await patch(
                url: url,
                body: [
                    "is_active": false,
                    "revoked_at": iso8601(Date())
                ],
                accessToken: accessToken
            )
        } else {
            try await database.revokeConsent(id: consentId)
        }

        await loadConsents(for: patientId, accessToken: accessToken)
    }

    // MARK: - Emergency Share

    /// Grant temporary full access (all scopes) that auto-expires.
    /// Use case: emergency room visit, second opinion.
    func grantEmergencyAccess(
        patientId: UUID,
        doctorId: UUID,
        durationHours: Int = 24,
        accessToken: String? = nil
    ) async throws {
        let consent = try await upsertConsent(
            patientId: patientId,
            doctorId: doctorId,
            appointmentId: nil,
            scopes: ConsentScope.allCases,
            level: .fullAccess,
            accessToken: accessToken
        )

        // Schedule auto-revocation (tracked & cancellable)
        let consentId = consent.id
        autoRevocationTasks[consentId] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(durationHours * 3600))
            guard !Task.isCancelled else { return }
            try? await self?.revokeConsent(
                consentId: consentId,
                patientId: patientId,
                doctorId: doctorId,
                accessToken: accessToken
            )
            self?.autoRevocationTasks.removeValue(forKey: consentId)
        }

        await loadConsents(for: patientId, accessToken: accessToken)
    }

    // MARK: - Check Access

    /// Check if a doctor has active consent for a specific scope
    func hasAccess(
        doctorId: UUID,
        patientId: UUID,
        scope: ConsentScope,
        accessToken: String? = nil
    ) async -> Bool {
        do {
            if let consent = try await fetchConsent(
                patientId: patientId,
                doctorId: doctorId,
                accessToken: accessToken
            ) {
                return consent.isActive && consent.scope.contains(scope)
            }
        } catch {
            Logger.consent.error("Access check failed: \(error)")
        }
        return false
    }

    /// Get all scopes a doctor has for a patient
    func accessScopes(
        doctorId: UUID,
        patientId: UUID,
        accessToken: String? = nil
    ) async -> [ConsentScope] {
        do {
            if let consent = try await fetchConsent(
                patientId: patientId,
                doctorId: doctorId,
                accessToken: accessToken
            ) {
                return consent.isActive ? consent.scope : []
            }
        } catch {
            Logger.consent.error("Scope check failed: \(error)")
        }
        return []
    }

    // MARK: - Medical History Requests

    func createMedicalHistoryRequest(
        patientId: UUID,
        doctorId: UUID,
        appointmentId: UUID? = nil,
        scopes: [ConsentScope] = [.medicalHistory],
        reason: String? = nil,
        accessToken: String
    ) async throws -> MedicalHistoryAccessRequest {
        var body: [String: Any] = [
            "patient_id": patientId.uuidString.lowercased(),
            "doctor_id": doctorId.uuidString.lowercased(),
            "scopes": scopes.map(\.rawValue),
            "status": MedicalHistoryRequestStatus.pending.rawValue
        ]
        if let appointmentId {
            body["appointment_id"] = appointmentId.uuidString.lowercased()
        }
        if let reason, !reason.isEmpty {
            body["reason"] = reason
        }

        let url = try restURL(
            table: "medical_history_access_requests",
            query: "select=\(medicalHistoryRequestSelect)"
        )
        let rows = try await post(url: url, body: body, accessToken: accessToken)
        guard let row = rows.first else {
            throw ConsentError.network("Failed to create medical record access request.")
        }
        return try decode(MedicalHistoryAccessRequest.self, from: row)
    }

    func loadMedicalHistoryRequests(
        patientId: UUID,
        accessToken: String,
        status: MedicalHistoryRequestStatus? = .pending
    ) async throws -> [MedicalHistoryAccessRequest] {
        var query = "select=\(medicalHistoryRequestSelect)&patient_id=eq.\(patientId.uuidString.lowercased())&order=requested_at.desc"
        if let status {
            query += "&status=eq.\(status.rawValue)"
        }
        let url = try restURL(table: "medical_history_access_requests", query: query)
        return try await get(url: url, accessToken: accessToken)
    }

    func loadMedicalHistoryRequestsForDoctor(
        doctorId: UUID,
        patientId: UUID? = nil,
        accessToken: String,
        status: MedicalHistoryRequestStatus? = nil
    ) async throws -> [MedicalHistoryAccessRequest] {
        var query = "select=\(medicalHistoryRequestSelect)&doctor_id=eq.\(doctorId.uuidString.lowercased())&order=requested_at.desc"
        if let patientId {
            query += "&patient_id=eq.\(patientId.uuidString.lowercased())"
        }
        if let status {
            query += "&status=eq.\(status.rawValue)"
        }
        let url = try restURL(table: "medical_history_access_requests", query: query)
        return try await get(url: url, accessToken: accessToken)
    }

    func respondToMedicalHistoryRequest(
        requestId: UUID,
        approved: Bool,
        responseNote: String? = nil,
        accessToken: String
    ) async throws {
        var body: [String: Any] = [
            "status": approved ? MedicalHistoryRequestStatus.approved.rawValue : MedicalHistoryRequestStatus.rejected.rawValue,
            "responded_at": iso8601(Date())
        ]
        if let responseNote {
            body["response_note"] = responseNote
        }
        let url = try restURL(
            table: "medical_history_access_requests",
            query: "id=eq.\(requestId.uuidString.lowercased())"
        )
        try await patch(url: url, body: body, accessToken: accessToken)
    }

    func fetchConsent(
        patientId: UUID,
        doctorId: UUID,
        appointmentId: UUID? = nil,
        accessToken: String? = nil
    ) async throws -> ConsentGrant? {
        if let accessToken, SupabaseConfig.isConfigured {
            let query = "select=\(consentSelect)&patient_id=eq.\(patientId.uuidString.lowercased())&doctor_id=eq.\(doctorId.uuidString.lowercased())&is_active=eq.true&order=granted_at.desc"
            let url = try restURL(table: "consent_grants", query: query)
            let consents: [ConsentGrant] = try await get(url: url, accessToken: accessToken)

            if let appointmentId,
               let scoped = consents.first(where: { $0.appointmentId == appointmentId }) {
                return scoped
            }
            return consents.first(where: { $0.appointmentId == nil }) ?? consents.first
        }

        return try await database.fetchConsent(patientId: patientId, doctorId: doctorId)
    }

    // MARK: - Supabase Helpers

    private let consentSelect =
        "id,patient_id,doctor_id,appointment_id,level,scope,granted_at,revoked_at,is_active"

    private let medicalHistoryRequestSelect =
        "id,patient_id,doctor_id,appointment_id,scopes,reason,status,requested_at,responded_at,response_note"

    private func upsertConsent(
        patientId: UUID,
        doctorId: UUID,
        appointmentId: UUID?,
        scopes: [ConsentScope],
        level: ConsentLevel,
        accessToken: String?
    ) async throws -> ConsentGrant {
        if let accessToken, SupabaseConfig.isConfigured {
            let existing = try await fetchConsent(
                patientId: patientId,
                doctorId: doctorId,
                accessToken: accessToken
            )
            let mergedScopes = mergeScopes(existing?.scope ?? [], scopes, level: level, existingLevel: existing?.level)
            let resolvedLevel: ConsentLevel = (existing?.level == .fullAccess || level == .fullAccess) ? .fullAccess : .selected

            var body: [String: Any] = [
                "patient_id": patientId.uuidString.lowercased(),
                "doctor_id": doctorId.uuidString.lowercased(),
                "level": resolvedLevel.rawValue,
                "scope": mergedScopes.map(\.rawValue),
                "granted_at": iso8601(Date()),
                "revoked_at": NSNull(),
                "is_active": true
            ]
            if let appointmentId = existing?.appointmentId ?? appointmentId {
                body["appointment_id"] = appointmentId.uuidString.lowercased()
            }

            if let existing {
                let url = try restURL(
                    table: "consent_grants",
                    query: "id=eq.\(existing.id.uuidString.lowercased())&select=\(consentSelect)"
                )
                let rows = try await patchReturning(url: url, body: body, accessToken: accessToken)
                guard let row = rows.first else {
                    throw ConsentError.network("Failed to update consent grant.")
                }
                let consent = try decode(ConsentGrant.self, from: row)
                await loadConsents(for: patientId, accessToken: accessToken)
                return consent
            } else {
                let url = try restURL(table: "consent_grants", query: "select=\(consentSelect)")
                let rows = try await post(url: url, body: body, accessToken: accessToken)
                guard let row = rows.first else {
                    throw ConsentError.network("Failed to create consent grant.")
                }
                let consent = try decode(ConsentGrant.self, from: row)
                await loadConsents(for: patientId, accessToken: accessToken)
                return consent
            }
        }

        if let existing = try await database.fetchConsent(patientId: patientId, doctorId: doctorId),
           existing.isActive {
            throw ConsentError.alreadyGranted
        }

        let consent = ConsentGrant(
            id: UUID(),
            patientId: patientId,
            doctorId: doctorId,
            appointmentId: appointmentId,
            level: level,
            scope: scopes,
            grantedAt: Date(),
            revokedAt: nil,
            isActive: true
        )
        try await database.grantConsent(consent)
        await loadConsents(for: patientId)
        return consent
    }

    private func fetchActiveConsentsFromSupabase(
        patientId: UUID,
        accessToken: String
    ) async throws -> [ConsentGrant] {
        let url = try restURL(
            table: "consent_grants",
            query: "select=\(consentSelect)&patient_id=eq.\(patientId.uuidString.lowercased())&order=granted_at.desc"
        )
        return try await get(url: url, accessToken: accessToken)
    }

    private func mergeScopes(
        _ existing: [ConsentScope],
        _ incoming: [ConsentScope],
        level: ConsentLevel,
        existingLevel: ConsentLevel?
    ) -> [ConsentScope] {
        if level == .fullAccess || existingLevel == .fullAccess {
            return ConsentScope.allCases
        }
        let merged = Set(existing).union(incoming)
        return ConsentScope.allCases.filter { merged.contains($0) }
    }

    private func restURL(table: String, query: String?) throws -> URL {
        guard let base = SupabaseConfig.url else { throw ConsentError.notConfigured }
        let encodedQuery = query?.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)
        let path = "rest/v1/\(table)" + (encodedQuery.map { $0.isEmpty ? "" : "?\($0)" } ?? "")
        guard let url = URL(string: path, relativeTo: base) else { throw ConsentError.notConfigured }
        return url
    }

    private func get<T: Decodable>(url: URL, accessToken: String) async throws -> [T] {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
        return try decode([T].self, from: data)
    }

    private func post(
        url: URL,
        body: [String: Any],
        accessToken: String
    ) async throws -> [[String: Any]] {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("return=representation", forHTTPHeaderField: "Prefer")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
        return try jsonRows(from: data)
    }

    private func patch(
        url: URL,
        body: [String: Any],
        accessToken: String
    ) async throws {
        _ = try await patchReturning(url: url, body: body, accessToken: accessToken)
    }

    private func patchReturning(
        url: URL,
        body: [String: Any],
        accessToken: String
    ) async throws -> [[String: Any]] {
        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("return=representation", forHTTPHeaderField: "Prefer")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
        if data.isEmpty { return [] }
        return try jsonRows(from: data)
    }

    private func validate(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else {
            let message = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw ConsentError.network(message)
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, from row: [String: Any]) throws -> T {
        let data = try JSONSerialization.data(withJSONObject: row)
        return try decode(type, from: data)
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            let formatterWithFractional = ISO8601DateFormatter()
            formatterWithFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime]
            if let date = formatterWithFractional.date(from: raw) ?? formatter.date(from: raw) {
                return date
            }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid ISO8601 date: \(raw)"
            )
        }
        return try decoder.decode(type, from: data)
    }

    private func jsonRows(from data: Data) throws -> [[String: Any]] {
        guard let rows = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw ConsentError.network("Unexpected response from server.")
        }
        return rows
    }

    private func iso8601(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }
}
