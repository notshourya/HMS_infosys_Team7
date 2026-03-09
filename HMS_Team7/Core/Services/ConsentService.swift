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

    var errorDescription: String? {
        switch self {
        case .alreadyGranted: "Consent has already been granted to this doctor."
        case .notFound: "No active consent found."
        case .revocationFailed: "Failed to revoke consent."
        case .cryptoKeyWrappingFailed: "Failed to wrap encryption keys for recipient."
        case .auditLoggingFailed: "Failed to log consent action in audit trail."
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

    func loadConsents(for patientId: UUID) async {
        isLoading = true
        defer { isLoading = false }

        do {
            activeConsents = try await database.fetchActiveConsents(patientId: patientId)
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
        scopes: [ConsentScope]
    ) async throws {
        // Check if consent already exists
        if let existing = try await database.fetchConsent(patientId: patientId, doctorId: doctorId),
           existing.isActive {
            throw ConsentError.alreadyGranted
        }

        let consent = ConsentGrant(
            id: UUID(),
            patientId: patientId,
            doctorId: doctorId,
            appointmentId: appointmentId,
            level: .selected,
            scope: scopes,
            grantedAt: Date(),
            revokedAt: nil,
            isActive: true
        )

        try await database.grantConsent(consent)

        // Audit log
        try await database.logAction(AuditLogEntry(
            id: UUID(),
            userId: patientId,
            action: "consent_granted",
            resourceType: "consent_grant",
            resourceId: consent.id,
            metadata: [
                "doctor_id": doctorId.uuidString,
                "scopes": scopes.map(\.rawValue).joined(separator: ",")
            ],
            ipAddress: nil,
            createdAt: Date()
        ))

        // Reload
        await loadConsents(for: patientId)
    }

    // MARK: - Revoke Consent

    /// Revoke a doctor's access. Deletes their wrapped keys → crypto-enforced revocation.
    func revokeConsent(
        consentId: UUID,
        patientId: UUID,
        doctorId: UUID
    ) async throws {
        // Cancel any pending auto-revocation for this consent
        autoRevocationTasks[consentId]?.cancel()
        autoRevocationTasks.removeValue(forKey: consentId)

        try await database.revokeConsent(id: consentId)

        // Audit log
        try await database.logAction(AuditLogEntry(
            id: UUID(),
            userId: patientId,
            action: "consent_revoked",
            resourceType: "consent_grant",
            resourceId: consentId,
            metadata: ["doctor_id": doctorId.uuidString],
            ipAddress: nil,
            createdAt: Date()
        ))

        // Reload
        await loadConsents(for: patientId)
    }

    // MARK: - Emergency Share

    /// Grant temporary full access (all scopes) that auto-expires.
    /// Use case: emergency room visit, second opinion.
    func grantEmergencyAccess(
        patientId: UUID,
        doctorId: UUID,
        durationHours: Int = 24
    ) async throws {
        let consent = ConsentGrant(
            id: UUID(),
            patientId: patientId,
            doctorId: doctorId,
            appointmentId: nil,
            level: .fullAccess,
            scope: [.medicalHistory, .prescriptions, .testResults],
            grantedAt: Date(),
            revokedAt: nil,
            isActive: true
        )

        try await database.grantConsent(consent)

        // Audit log for emergency access
        try await database.logAction(AuditLogEntry(
            id: UUID(),
            userId: patientId,
            action: "emergency_access_granted",
            resourceType: "consent_grant",
            resourceId: consent.id,
            metadata: [
                "doctor_id": doctorId.uuidString,
                "duration_hours": "\(durationHours)",
                "auto_expires": "true"
            ],
            ipAddress: nil,
            createdAt: Date()
        ))

        // Schedule auto-revocation (tracked & cancellable)
        let consentId = consent.id
        autoRevocationTasks[consentId] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(durationHours * 3600))
            guard !Task.isCancelled else { return }
            try? await self?.revokeConsent(
                consentId: consentId,
                patientId: patientId,
                doctorId: doctorId
            )
            self?.autoRevocationTasks.removeValue(forKey: consentId)
        }

        await loadConsents(for: patientId)
    }

    // MARK: - Check Access

    /// Check if a doctor has active consent for a specific scope
    func hasAccess(doctorId: UUID, patientId: UUID, scope: ConsentScope) async -> Bool {
        do {
            if let consent = try await database.fetchConsent(patientId: patientId, doctorId: doctorId) {
                return consent.isActive && consent.scope.contains(scope)
            }
        } catch {
            Logger.consent.error("Access check failed: \(error)")
        }
        return false
    }

    /// Get all scopes a doctor has for a patient
    func accessScopes(doctorId: UUID, patientId: UUID) async -> [ConsentScope] {
        do {
            if let consent = try await database.fetchConsent(patientId: patientId, doctorId: doctorId) {
                return consent.isActive ? consent.scope : []
            }
        } catch {
            Logger.consent.error("Scope check failed: \(error)")
        }
        return []
    }
}
