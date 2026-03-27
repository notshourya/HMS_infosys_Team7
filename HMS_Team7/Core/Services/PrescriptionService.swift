//
//  PrescriptionService.swift
//  HMS_Team7
//
//  Supabase REST API calls for prescriptions, medications, and lab tests.
//

import Foundation
import os

enum PrescriptionServiceError: Error, LocalizedError {
    case notConfigured
    case network(String)
    case decodeFailed(String)
    case saveFailed(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:        return "Supabase is not configured."
        case .network(let m):       return m
        case .decodeFailed(let m):  return "Decode failed: \(m)"
        case .saveFailed(let m):    return "Save failed: \(m)"
        }
    }
}

actor PrescriptionService {
    static let shared = PrescriptionService()
    private init() {}

    // MARK: - Fetch

    func fetchPrescriptions(patientId: UUID, accessToken: String) async throws -> [HMSPrescription] {
        let url = try restURL(
            table: "prescriptions",
            query: "select=*,prescription_medications(*),prescription_lab_tests(*)&patient_id=eq.\(patientId)&order=created_at.desc"
        )
        return try await get(url: url, accessToken: accessToken)
    }

    func fetchPrescriptions(doctorId: UUID, accessToken: String) async throws -> [HMSPrescription] {
        let url = try restURL(
            table: "prescriptions",
            query: "select=*,prescription_medications(*),prescription_lab_tests(*)&doctor_id=eq.\(doctorId)&order=created_at.desc"
        )
        return try await get(url: url, accessToken: accessToken)
    }

    // MARK: - Save

    /// Saves prescription header + all medications + all lab tests.
    /// Returns the saved prescription with its server-assigned ID.
    func savePrescription(
        appointmentId: UUID?,
        doctorId: UUID,
        patientId: UUID,
        diagnosis: String?,
        doctorNotes: String?,
        validUntil: Date,
        version: Int,
        parentPrescriptionId: UUID?,
        medications: [PrescriptionMedication],
        labTests: [PrescriptionLabTest],
        scanPath: String? = nil,
        scanKey: String? = nil,
        accessToken: String
    ) async throws -> HMSPrescription {

        // 1. Insert prescription header
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        var headerBody: [String: Any] = [
            "doctor_id":   doctorId.uuidString,
            "patient_id":  patientId.uuidString,
            "valid_until": iso.string(from: validUntil),
            "status":      "active",
            "version":     version,
        ]
        if let apptId = appointmentId { headerBody["appointment_id"] = apptId.uuidString }
        if let diag = diagnosis, !diag.isEmpty { headerBody["diagnosis"] = diag }
        if let notes = doctorNotes, !notes.isEmpty { headerBody["doctor_notes"] = notes }
        if let parentId = parentPrescriptionId { headerBody["parent_prescription_id"] = parentId.uuidString }
        if let path = scanPath, !path.isEmpty { headerBody["scan_path"] = path }
        if let key = scanKey, !key.isEmpty { headerBody["scan_key"] = key }

        let headerURL = try restURL(table: "prescriptions", query: "select=id")
        let savedHeader = try await post(url: headerURL, body: headerBody, accessToken: accessToken)

        guard let prescriptionIdStr = savedHeader.first?["id"] as? String,
              let prescriptionId = UUID(uuidString: prescriptionIdStr) else {
            throw PrescriptionServiceError.saveFailed("No prescription ID returned")
        }

        // 2. Insert medications
        // PostgREST PGRST102: all rows in a batch must have identical keys — use NSNull() for missing optionals
        if !medications.isEmpty {
            let medsBody: [[String: Any]] = medications.map { med in
                [
                    "prescription_id":  prescriptionId.uuidString,
                    "medication_name":  med.medicationName,
                    "dosage":           med.dosage,
                    "frequency":        med.frequency,
                    "frequency_per_day": med.frequencyPerDay as Any? ?? NSNull(),
                    "duration_days":    med.durationDays as Any? ?? NSNull(),
                    "total_quantity":   med.totalQuantity as Any? ?? NSNull(),
                    "instructions":     (med.instructions?.isEmpty == false ? med.instructions! : NSNull()) as Any,
                ]
            }
            let medsURL = try restURL(table: "prescription_medications", query: nil)
            try await post(url: medsURL, body: medsBody, accessToken: accessToken)
        }

        // 3. Insert lab tests
        if !labTests.isEmpty {
            let labsBody: [[String: Any]] = labTests.map { test in
                [
                    "prescription_id": prescriptionId.uuidString,
                    "test_name":       test.testName,
                    "instructions":    (test.instructions?.isEmpty == false ? test.instructions! : NSNull()) as Any,
                    "urgency":         test.urgency.rawValue,
                ]
            }
            let labsURL = try restURL(table: "prescription_lab_tests", query: nil)
            try await post(url: labsURL, body: labsBody, accessToken: accessToken)
        }

        // 4. If amending, supersede the parent
        if let parentId = parentPrescriptionId {
            let patchURL = try restURL(table: "prescriptions", query: "id=eq.\(parentId)")
            try await patch(url: patchURL, body: ["status": "superseded"], accessToken: accessToken)
        }

        // 5. Fetch the full prescription with nested items and return it
        let fetchURL = try restURL(
            table: "prescriptions",
            query: "select=*,prescription_medications(*),prescription_lab_tests(*)&id=eq.\(prescriptionId)"
        )
        let results: [HMSPrescription] = try await get(url: fetchURL, accessToken: accessToken)
        guard let saved = results.first else {
            throw PrescriptionServiceError.saveFailed("Could not re-fetch saved prescription")
        }

        try? await savePrescriptionHistoryEntry(
            prescription: saved,
            accessToken: accessToken
        )

        return saved
    }

    // MARK: - Expire stale prescriptions (call on fetch)

    func expireIfNeeded(_ prescriptions: [HMSPrescription], accessToken: String) async {
        let now = Date()
        let stale = prescriptions.filter { $0.status == .active && $0.validUntil < now }
        for rx in stale {
            guard let url = try? restURL(table: "prescriptions", query: "id=eq.\(rx.id)") else { continue }
            try? await patch(url: url, body: ["status": "expired"], accessToken: accessToken)
        }
    }

    // MARK: - Private helpers

    private func restURL(table: String, query: String?) throws -> URL {
        guard let base = SupabaseConfig.url else { throw PrescriptionServiceError.notConfigured }
        let path = base.appendingPathComponent("rest/v1/\(table)")
        guard var comps = URLComponents(url: path, resolvingAgainstBaseURL: false) else {
            throw PrescriptionServiceError.notConfigured
        }
        if let q = query, !q.isEmpty {
            comps.percentEncodedQuery = q
        }
        guard let url = comps.url else { throw PrescriptionServiceError.notConfigured }
        return url
    }

    private func makeRequest(url: URL, method: String, accessToken: String) -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        return req
    }

    private func get<T: Decodable>(url: URL, accessToken: String) async throws -> T {
        var req = makeRequest(url: url, method: "GET", accessToken: accessToken)
        req.setValue("return=representation", forHTTPHeaderField: "Prefer")

        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw PrescriptionServiceError.network("GET failed: \(body)")
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let s = try decoder.singleValueContainer().decode(String.self)
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let d = iso.date(from: s) { return d }
            iso.formatOptions = [.withInternetDateTime]
            if let d = iso.date(from: s) { return d }
            throw DecodingError.dataCorruptedError(in: try decoder.singleValueContainer(),
                debugDescription: "Cannot parse date: \(s)")
        }

        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw PrescriptionServiceError.decodeFailed(error.localizedDescription)
        }
    }

    @discardableResult
    private func post(url: URL, body: Any, accessToken: String) async throws -> [[String: Any]] {
        var req = makeRequest(url: url, method: "POST", accessToken: accessToken)
        req.setValue("return=representation", forHTTPHeaderField: "Prefer")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let bodyStr = String(data: data, encoding: .utf8) ?? ""
            throw PrescriptionServiceError.saveFailed("POST failed: \(bodyStr)")
        }

        return (try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]) ?? []
    }

    private func patch(url: URL, body: [String: Any], accessToken: String) async throws {
        var req = makeRequest(url: url, method: "PATCH", accessToken: accessToken)
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (_, _) = try await URLSession.shared.data(for: req)
    }

    private func savePrescriptionHistoryEntry(
        prescription: HMSPrescription,
        accessToken: String
    ) async throws {
        let medicationCount = prescription.medications.count
        let labCount = prescription.labTests.count
        var parts: [String] = []
        if medicationCount > 0 {
            parts.append("\(medicationCount) medication\(medicationCount == 1 ? "" : "s")")
        }
        if labCount > 0 {
            parts.append("\(labCount) lab test\(labCount == 1 ? "" : "s")")
        }
        let summary = parts.isEmpty ? "Prescription issued" : parts.joined(separator: " • ")

        var body: [String: Any] = [
            "patient_id": prescription.patientId.uuidString,
            "event_type": "prescription",
            "title": prescription.diagnosis?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                ? prescription.diagnosis!
                : "Prescription",
            "summary": summary,
            "event_date": iso8601(prescription.createdAt),
            "prescription_id": prescription.id.uuidString
        ]
        body["ordering_doctor_id"] = prescription.doctorId.uuidString

        let url = try restURL(table: "medical_history_entries", query: nil)
        _ = try await post(url: url, body: body, accessToken: accessToken)
    }

    private func iso8601(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }
}
