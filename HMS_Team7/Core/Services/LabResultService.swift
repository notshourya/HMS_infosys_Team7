//
//  LabResultService.swift
//  HMS_Team7
//
//  Manages lab results, consent-based doctor access, and medical history entries.
//  Default access: patient only. Doctor must request; patient must approve.
//

import Foundation

enum LabResultServiceError: Error, LocalizedError {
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

actor LabResultService {
    static let shared = LabResultService()
    private init() {}

    // MARK: - Fetch Lab Test Requests

    private let labTestSelect =
        "id,patient_id,prescription_id,prescription_item_id,prescribing_doctor_id," +
        "test_name,collection_type,scheduled_date,time_slot,home_address,send_to_doctor," +
        "estimated_turnaround,urgency,status,payment_status,accepted_by_lab_staff_id,accepted_at," +
        "home_collection_status,collector_id,collector_assigned_at,en_route_at," +
        "arrived_at,sample_collected_at,delivered_to_lab_at,created_at,updated_at"

    private let labResultSummarySelect =
        "id,lab_test_id,patient_id,prescribing_doctor_id,result_summary,doctor_key," +
        "pdf_storage_path,delivered_to_patient_at,delivered_to_doctor_at,created_at"

    private let labResultFullSelect =
        "id,lab_test_id,patient_id,prescribing_doctor_id,result_summary,result_ciphertext," +
        "patient_key,doctor_key,lab_key,lab_key_deleted_at,pdf_storage_path,pdf_path," +
        "delivered_to_patient_at,delivered_to_doctor_at,created_at"

    private let labResultAccessRequestSelect =
        "id,lab_result_id,lab_test_id,patient_id,doctor_id,reason,status,requested_at,responded_at"

    private let medicalHistorySelect =
        "id,patient_id,event_type,title,summary,event_date,ordering_doctor_id,prescription_id,lab_result_id,created_at"

    private let auditLogSelect =
        "id,lab_result_id,lab_test_id,patient_id,actor_id,event_type,metadata,created_at"

    private let doctorLabNoteSelect =
        "id,lab_result_id,lab_test_id,doctor_id,patient_id,note_ciphertext,patient_key,doctor_key,created_at,updated_at"

    /// Patient: fetch their own tests (includes cancelled so they can see history)
    func fetchLabTests(patientId: UUID, accessToken: String) async throws -> [HMSLabTest] {
        let url = try restURL(
            table: "lab_tests",
            query: "select=\(labTestSelect)&patient_id=eq.\(patientId)&order=created_at.desc"
        )
        return try await get(url: url, accessToken: accessToken)
    }

    /// Lab staff: fetch all tests (active + history, excluding hard-deleted)
    func fetchAllLabTests(accessToken: String) async throws -> [HMSLabTest] {
        let url = try restURL(
            table: "lab_tests",
            query: "select=\(labTestSelect)&order=urgency.desc,created_at.asc"
        )
        return try await get(url: url, accessToken: accessToken)
    }

    /// Lab staff: fetch only queue-relevant tests for frequent polling.
    func fetchActiveLabTests(accessToken: String) async throws -> [HMSLabTest] {
        let url = try restURL(
            table: "lab_tests",
            query: "select=\(labTestSelect)&status=in.(pending,booked,processing)&order=urgency.desc,created_at.asc"
        )
        return try await get(url: url, accessToken: accessToken)
    }

    func updateLabTestStatus(
        labTestId: UUID,
        status: LabTestStatus,
        accessToken: String,
        acceptedByLabStaffId: UUID? = nil,
        acceptedAt: Date? = nil
    ) async throws {
        let patchURL = try restURL(table: "lab_tests", query: "id=eq.\(labTestId)")
        var body: [String: Any] = [
            "status":     status.rawValue,
            "updated_at": iso8601(Date())
        ]
        if let v = acceptedByLabStaffId { body["accepted_by_lab_staff_id"] = v.uuidString }
        if let v = acceptedAt           { body["accepted_at"] = iso8601(v) }
        try await patch(url: patchURL, body: body, accessToken: accessToken)
    }

    // MARK: - Patient Cancel / Reschedule

    func cancelLabTest(labTestId: UUID, accessToken: String) async throws {
        let url = try restURL(table: "lab_tests", query: "id=eq.\(labTestId)")
        try await patch(url: url, body: [
            "status":     LabTestStatus.cancelled.rawValue,
            "updated_at": iso8601(Date())
        ], accessToken: accessToken)
    }

    func rescheduleLabTest(
        labTestId: UUID,
        newDate: Date,
        newSlot: String?,
        accessToken: String
    ) async throws {
        let url = try restURL(table: "lab_tests", query: "id=eq.\(labTestId)")
        var body: [String: Any] = [
            "scheduled_date": iso8601(newDate),
            "updated_at":     iso8601(Date())
        ]
        if let slot = newSlot { body["time_slot"] = slot }
        try await patch(url: url, body: body, accessToken: accessToken)
    }

    // MARK: - Home Collection Workflow

    func assignCollector(
        labTestId: UUID,
        collectorId: UUID,
        accessToken: String
    ) async throws {
        let url = try restURL(table: "lab_tests", query: "id=eq.\(labTestId)")
        try await patch(url: url, body: [
            "collector_id":            collectorId.uuidString,
            "home_collection_status":  HomeCollectionStatus.collectorAssigned.rawValue,
            "collector_assigned_at":   iso8601(Date()),
            "updated_at":              iso8601(Date())
        ], accessToken: accessToken)
    }

    func updateHomeCollectionStatus(
        labTestId: UUID,
        status: HomeCollectionStatus,
        accessToken: String
    ) async throws {
        let url = try restURL(table: "lab_tests", query: "id=eq.\(labTestId)")
        var body: [String: Any] = [
            "home_collection_status": status.rawValue,
            "updated_at":             iso8601(Date())
        ]
        // Stamp the relevant timestamp
        switch status {
        case .enRoute:          body["en_route_at"]         = iso8601(Date())
        case .arrived:          body["arrived_at"]          = iso8601(Date())
        case .sampleCollected:  body["sample_collected_at"] = iso8601(Date())
        case .deliveredToLab:
            body["delivered_to_lab_at"] = iso8601(Date())
            // Automatically move lab test to processing
            body["status"] = LabTestStatus.processing.rawValue
        default: break
        }
        try await patch(url: url, body: body, accessToken: accessToken)
    }

    /// Fetch all active home collection tests for lab staff
    func fetchHomeCollectionTests(accessToken: String) async throws -> [HMSLabTest] {
        let url = try restURL(
            table: "lab_tests",
            query: "select=\(labTestSelect)&collection_type=eq.home&status=in.(pending,booked,processing)&order=created_at.asc"
        )
        return try await get(url: url, accessToken: accessToken)
    }

    /// Fetch tests assigned to a specific collector
    func fetchCollectorTests(collectorId: UUID, accessToken: String) async throws -> [HMSLabTest] {
        let url = try restURL(
            table: "lab_tests",
            query: "select=\(labTestSelect)&collector_id=eq.\(collectorId)&status=in.(pending,booked,processing)&order=created_at.asc"
        )
        return try await get(url: url, accessToken: accessToken)
    }

    // MARK: - Save Lab Test Request

    func saveLabTest(_ labTest: HMSLabTest, accessToken: String) async throws -> HMSLabTest {
        var body: [String: Any] = [
            "id":                     labTest.id.uuidString,
            "patient_id":             labTest.patientId.uuidString,
            "prescribing_doctor_id":  labTest.prescribingDoctorId.uuidString,
            "test_name":              labTest.testName,
            "collection_type":        labTest.collectionType.rawValue,
            "scheduled_date":         iso8601(labTest.scheduledDate),
            "send_to_doctor":         labTest.sendToDoctor,
            "urgency":                labTest.urgency.rawValue,
            "status":                 labTest.status.rawValue,
            "payment_status":         labTest.paymentStatus.rawValue,
            "prescription_id":        labTest.prescriptionId.uuidString,
        ]
        if let v = labTest.prescriptionItemId   { body["prescription_item_id"]    = v.uuidString }
        if let v = labTest.timeSlot             { body["time_slot"]               = v }
        if let v = labTest.homeAddress          { body["home_address"]            = v }
        if let v = labTest.estimatedTurnaround  { body["estimated_turnaround"]    = v }
        if let v = labTest.acceptedByLabStaffId { body["accepted_by_lab_staff_id"] = v.uuidString }
        if let v = labTest.acceptedAt           { body["accepted_at"]             = iso8601(v) }

        let url = try restURL(table: "lab_tests", query: "select=\(labTestSelect)")
        let rows = try await post(url: url, body: body, accessToken: accessToken)
        guard let row = rows.first else { throw LabResultServiceError.saveFailed("No row returned") }
        return try decode(HMSLabTest.self, from: row)
    }

    // MARK: - Save Lab Result (lab staff uploads)

    func saveLabResult(
        labTestId: UUID,
        patientId: UUID,
        prescribingDoctorId: UUID?,
        parameters: [LabResultParameter],
        accessToken: String
    ) async throws -> HMSLabResult {
        let parametersJSON = try JSONSerialization.data(withJSONObject:
            parameters.map { p -> [String: Any] in
                var d: [String: Any] = ["test_parameter": p.testParameter, "value": p.value]
                if let v = p.unit           { d["unit"] = v }
                if let v = p.referenceRange { d["reference_range"] = v }
                if let v = p.flag           { d["flag"] = v.rawValue }
                return d
            }
        )
        let parametersAny = try JSONSerialization.jsonObject(with: parametersJSON)

        var body: [String: Any] = [
            "lab_test_id":           labTestId.uuidString,
            "patient_id":            patientId.uuidString,
            "result_summary":        parametersAny,
            "delivered_to_patient_at": iso8601(Date()),
        ]
        if let docId = prescribingDoctorId { body["prescribing_doctor_id"] = docId.uuidString }

        let url = try restURL(table: "lab_results", query: "select=\(labResultSummarySelect)")
        let rows = try await post(url: url, body: body, accessToken: accessToken)
        guard let row = rows.first else { throw LabResultServiceError.saveFailed("No row returned") }

        // Update lab_test status to completed
        let statusURL = try restURL(table: "lab_tests", query: "id=eq.\(labTestId)")
        try await patch(url: statusURL, body: ["status": "completed"], accessToken: accessToken)

        // Auto-create medical history entry
        let resultId = (row["id"] as? String).flatMap(UUID.init) ?? UUID()
        try? await saveMedicalHistoryEntry(
            patientId: patientId,
            title: parameters.first?.testParameter.components(separatedBy: " ").first ?? "Lab Test",
            summary: buildSummary(parameters),
            orderingDoctorId: prescribingDoctorId,
            labResultId: resultId,
            accessToken: accessToken
        )

        return try decode(HMSLabResult.self, from: row)
    }

    // MARK: - Fetch Results

    func fetchLabResultSummaries(patientId: UUID, accessToken: String) async throws -> [HMSLabResult] {
        let url = try restURL(
            table: "lab_results",
            query: "select=\(labResultSummarySelect)&patient_id=eq.\(patientId)&order=created_at.desc"
        )
        return try await get(url: url, accessToken: accessToken)
    }

    func fetchLabResult(labTestId: UUID, accessToken: String) async throws -> HMSLabResult? {
        let url = try restURL(table: "lab_results", query: "select=\(labResultFullSelect)&lab_test_id=eq.\(labTestId)&limit=1")
        let results: [HMSLabResult] = try await get(url: url, accessToken: accessToken)
        return results.first
    }

    // MARK: - Access Requests (Doctor → Patient)

    /// Doctor requests access to a specific lab result.
    func requestAccess(
        labResultId: UUID,
        labTestId: UUID,
        patientId: UUID,
        doctorId: UUID,
        reason: String?,
        accessToken: String
    ) async throws -> LabResultAccessRequest {
        var body: [String: Any] = [
            "lab_result_id": labResultId.uuidString,
            "lab_test_id":   labTestId.uuidString,
            "patient_id":    patientId.uuidString,
            "doctor_id":     doctorId.uuidString,
            "status":        "pending",
        ]
        if let r = reason, !r.isEmpty { body["reason"] = r }

        let url = try restURL(table: "lab_result_access_requests", query: "select=\(labResultAccessRequestSelect)")
        let rows = try await post(url: url, body: body, accessToken: accessToken)
        guard let row = rows.first else { throw LabResultServiceError.saveFailed("No row returned") }
        return try decode(LabResultAccessRequest.self, from: row)
    }

    /// Patient approves or denies a doctor's access request.
    func respondToAccessRequest(
        requestId: UUID,
        approved: Bool,
        accessToken: String
    ) async throws {
        let patchURL = try restURL(table: "lab_result_access_requests", query: "id=eq.\(requestId)")
        let status = approved ? "approved" : "denied"
        try await patch(url: patchURL, body: ["status": status, "responded_at": iso8601(Date())], accessToken: accessToken)
    }

    /// Fetch pending access requests for a patient.
    func fetchAccessRequests(patientId: UUID, accessToken: String) async throws -> [LabResultAccessRequest] {
        let url = try restURL(table: "lab_result_access_requests",
                              query: "select=\(labResultAccessRequestSelect)&patient_id=eq.\(patientId)&status=eq.pending&order=requested_at.desc")
        return try await get(url: url, accessToken: accessToken)
    }

    /// Fetch access requests made by a doctor.
    func fetchMyAccessRequests(doctorId: UUID, accessToken: String) async throws -> [LabResultAccessRequest] {
        let url = try restURL(table: "lab_result_access_requests",
                              query: "select=\(labResultAccessRequestSelect)&doctor_id=eq.\(doctorId)&order=requested_at.desc")
        return try await get(url: url, accessToken: accessToken)
    }

    // MARK: - Medical History

    func fetchMedicalHistory(patientId: UUID, accessToken: String) async throws -> [MedicalHistoryEntry] {
        let url = try restURL(table: "medical_history_entries",
                              query: "select=\(medicalHistorySelect)&patient_id=eq.\(patientId)&order=event_date.desc")
        return try await get(url: url, accessToken: accessToken)
    }

    func createMedicalDocumentEntry(
        patientId: UUID,
        title: String,
        metadata: MedicalRecordAttachmentMetadata,
        accessToken: String
    ) async throws -> MedicalHistoryEntry {
        let summaryData = try JSONEncoder().encode(metadata)
        guard let summary = String(data: summaryData, encoding: .utf8) else {
            throw LabResultServiceError.saveFailed("Could not encode document metadata")
        }

        let body: [String: Any] = [
            "patient_id": patientId.uuidString,
            "event_type": "document_upload",
            "title": title,
            "summary": summary,
            "event_date": iso8601(Date())
        ]

        let url = try restURL(table: "medical_history_entries", query: "select=\(medicalHistorySelect)")
        let rows = try await post(url: url, body: body, accessToken: accessToken)
        guard let row = rows.first else { throw LabResultServiceError.saveFailed("No row returned") }
        return try decode(MedicalHistoryEntry.self, from: row)
    }

    private func saveMedicalHistoryEntry(
        patientId: UUID,
        title: String,
        summary: String,
        orderingDoctorId: UUID?,
        labResultId: UUID,
        accessToken: String
    ) async throws {
        var body: [String: Any] = [
            "patient_id":  patientId.uuidString,
            "event_type":  "lab_result",
            "title":       title,
            "summary":     summary,
            "event_date":  iso8601(Date()),
            "lab_result_id": labResultId.uuidString,
        ]
        if let docId = orderingDoctorId { body["ordering_doctor_id"] = docId.uuidString }
        let url = try restURL(table: "medical_history_entries", query: nil)
        try await post(url: url, body: body, accessToken: accessToken)
    }

    // MARK: - Public Key Fetch

    /// Fetch a user's P-256 public key from profiles (used for E2EE key wrapping)
    func fetchPublicKey(userId: UUID, accessToken: String) async throws -> Data? {
        let url = try restURL(
            table: "profiles",
            query: "select=public_key&id=eq.\(userId)&limit=1"
        )
        let rows: [[String: Any]] = try await getRaw(url: url, accessToken: accessToken)
        guard let row = rows.first,
              let base64 = row["public_key"] as? String,
              let data = Data(base64Encoded: base64) else { return nil }
        return data
    }

    // MARK: - Save Encrypted Result

    func saveEncryptedResult(
        labTestId: UUID,
        patientId: UUID,
        prescribingDoctorId: UUID?,
        ciphertextBase64: String,
        patientKey: String?,
        doctorKey: String?,
        labKey: String?,
        pdfStoragePath: String?,
        legacyParameters: [LabResultParameter],
        accessToken: String
    ) async throws -> HMSLabResult {
        let parametersJSON = try JSONSerialization.data(withJSONObject:
            legacyParameters.map { p -> [String: Any] in
                var d: [String: Any] = ["test_parameter": p.testParameter, "value": p.value]
                if let v = p.unit           { d["unit"] = v }
                if let v = p.referenceRange { d["reference_range"] = v }
                if let v = p.flag           { d["flag"] = v.rawValue }
                return d
            }
        )
        let parametersAny = try JSONSerialization.jsonObject(with: parametersJSON)

        var body: [String: Any] = [
            "lab_test_id":              labTestId.uuidString,
            "patient_id":               patientId.uuidString,
            "result_ciphertext":        ciphertextBase64,
            "result_summary":           parametersAny,
            "delivered_to_patient_at":  iso8601(Date()),
        ]
        if let docId = prescribingDoctorId { body["prescribing_doctor_id"] = docId.uuidString }
        if let k = patientKey              { body["patient_key"] = k }
        if let k = doctorKey               { body["doctor_key"] = k }
        if let k = labKey                  { body["lab_key"] = k }
        if let p = pdfStoragePath          { body["pdf_storage_path"] = p }

        let url = try restURL(table: "lab_results", query: "select=\(labResultSummarySelect)")
        let rows = try await post(url: url, body: body, accessToken: accessToken)
        guard let row = rows.first else { throw LabResultServiceError.saveFailed("No row returned") }

        // Update lab_test status to completed
        let statusURL = try restURL(table: "lab_tests", query: "id=eq.\(labTestId)")
        try await patch(url: statusURL, body: ["status": "completed"], accessToken: accessToken)

        // Auto-create medical history entry
        let resultId = (row["id"] as? String).flatMap(UUID.init) ?? UUID()
        let paramCount = legacyParameters.count
        let abnormalCount = legacyParameters.filter { $0.flag == .high || $0.flag == .low || $0.flag == .critical }.count
        let summary = abnormalCount == 0
            ? "\(paramCount) parameter\(paramCount == 1 ? "" : "s"), all normal"
            : "\(paramCount) parameter\(paramCount == 1 ? "" : "s"), \(abnormalCount) abnormal"

        try? await saveMedicalHistoryEntry(
            patientId: patientId,
            title: legacyParameters.first?.testParameter.components(separatedBy: " ").first ?? "Lab Test",
            summary: summary,
            orderingDoctorId: prescribingDoctorId,
            labResultId: resultId,
            accessToken: accessToken
        )

        return try decode(HMSLabResult.self, from: row)
    }

    // MARK: - Delete Lab Key (after patient first views)

    func deleteLabKey(labResultId: UUID, accessToken: String) async throws {
        let url = try restURL(table: "lab_results", query: "id=eq.\(labResultId)")
        try await patch(url: url, body: [
            "lab_key": NSNull(),
            "lab_key_deleted_at": iso8601(Date())
        ], accessToken: accessToken)
    }

    // MARK: - Upload to Storage

    func uploadToStorage(path: String, data: Data, accessToken: String) async throws {
        guard let base = SupabaseConfig.url else { throw LabResultServiceError.notConfigured }
        let url = base.appendingPathComponent("storage/v1/object/lab-results/\(path)")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        req.httpBody = data
        let (respData, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let body = String(data: respData, encoding: .utf8) ?? ""
            throw LabResultServiceError.saveFailed("Storage upload failed: \(body)")
        }
    }

    func downloadFromStorage(path: String, accessToken: String) async throws -> Data {
        guard let base = SupabaseConfig.url else { throw LabResultServiceError.notConfigured }
        let url = base.appendingPathComponent("storage/v1/object/lab-results/\(path)")
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw LabResultServiceError.network("Storage download failed: \(body)")
        }
        return data
    }

    // MARK: - Audit Log

    func logAuditEvent(
        labResultId: UUID?,
        labTestId: UUID?,
        patientId: UUID,
        actorId: UUID,
        eventType: LabAuditEventType,
        metadata: [String: String]? = nil,
        accessToken: String
    ) async throws {
        var body: [String: Any] = [
            "patient_id":  patientId.uuidString,
            "actor_id":    actorId.uuidString,
            "event_type":  eventType.rawValue,
        ]
        if let id = labResultId { body["lab_result_id"] = id.uuidString }
        if let id = labTestId   { body["lab_test_id"] = id.uuidString }
        if let meta = metadata  { body["metadata"] = meta }

        let url = try restURL(table: "lab_result_audit_log", query: "select=id")
        try await post(url: url, body: body, accessToken: accessToken)
    }

    func fetchAuditLog(accessToken: String, labResultId: UUID? = nil, patientId: UUID? = nil) async throws -> [LabResultAuditEntry] {
        var query = "select=\(auditLogSelect)&order=created_at.desc"
        if let id = labResultId { query += "&lab_result_id=eq.\(id)" }
        if let id = patientId   { query += "&patient_id=eq.\(id)" }
        let url = try restURL(table: "lab_result_audit_log", query: query)
        return try await get(url: url, accessToken: accessToken)
    }

    // MARK: - Doctor Lab Notes (E2EE)

    func saveDoctorNote(
        labResultId: UUID,
        labTestId: UUID,
        doctorId: UUID,
        patientId: UUID,
        noteCiphertext: String,
        patientKey: String,
        doctorKey: String,
        accessToken: String
    ) async throws -> DoctorLabNote {
        let body: [String: Any] = [
            "lab_result_id":   labResultId.uuidString,
            "lab_test_id":     labTestId.uuidString,
            "doctor_id":       doctorId.uuidString,
            "patient_id":      patientId.uuidString,
            "note_ciphertext": noteCiphertext,
            "patient_key":     patientKey,
            "doctor_key":      doctorKey,
        ]
        let url = try restURL(table: "doctor_lab_notes", query: "select=\(doctorLabNoteSelect)")
        let rows = try await post(url: url, body: body, accessToken: accessToken)
        guard let first = rows.first else { throw LabResultServiceError.saveFailed("No row returned") }
        return try decode(DoctorLabNote.self, from: first)
    }

    func fetchDoctorNotes(labResultId: UUID, accessToken: String) async throws -> [DoctorLabNote] {
        let url = try restURL(
            table: "doctor_lab_notes",
            query: "select=\(doctorLabNoteSelect)&lab_result_id=eq.\(labResultId)&order=created_at.desc"
        )
        return try await get(url: url, accessToken: accessToken)
    }

    func fetchDoctorNotesForPatient(patientId: UUID, accessToken: String) async throws -> [DoctorLabNote] {
        let url = try restURL(
            table: "doctor_lab_notes",
            query: "select=\(doctorLabNoteSelect)&patient_id=eq.\(patientId)&order=created_at.desc"
        )
        return try await get(url: url, accessToken: accessToken)
    }

    // MARK: - Helpers

    private func buildSummary(_ parameters: [LabResultParameter]) -> String {
        let abnormal = parameters.filter { $0.flag == .high || $0.flag == .low || $0.flag == .critical }.count
        let total = parameters.count
        if abnormal == 0 { return "\(total) parameter\(total == 1 ? "" : "s"), all normal" }
        return "\(total) parameter\(total == 1 ? "" : "s"), \(abnormal) abnormal"
    }

    private func iso8601(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: date)
    }

    private func restURL(table: String, query: String?) throws -> URL {
        guard let base = SupabaseConfig.url else { throw LabResultServiceError.notConfigured }
        let path = base.appendingPathComponent("rest/v1/\(table)")
        guard var comps = URLComponents(url: path, resolvingAgainstBaseURL: false) else {
            throw LabResultServiceError.notConfigured
        }
        if let q = query, !q.isEmpty { comps.percentEncodedQuery = q }
        guard let url = comps.url else { throw LabResultServiceError.notConfigured }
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

    private func getRaw(url: URL, accessToken: String) async throws -> [[String: Any]] {
        var req = makeRequest(url: url, method: "GET", accessToken: accessToken)
        req.setValue("return=representation", forHTTPHeaderField: "Prefer")
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw LabResultServiceError.network("GET failed: \(body)")
        }
        return (try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]) ?? []
    }

    private func get<T: Decodable>(url: URL, accessToken: String) async throws -> T {
        var req = makeRequest(url: url, method: "GET", accessToken: accessToken)
        req.setValue("return=representation", forHTTPHeaderField: "Prefer")
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw LabResultServiceError.network("GET failed: \(body)")
        }
        do { return try jsonDecoder().decode(T.self, from: data) }
        catch { throw LabResultServiceError.decodeFailed(error.localizedDescription) }
    }

    @discardableResult
    private func post(url: URL, body: Any, accessToken: String) async throws -> [[String: Any]] {
        var req = makeRequest(url: url, method: "POST", accessToken: accessToken)
        req.setValue("return=representation", forHTTPHeaderField: "Prefer")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let bodyStr = String(data: data, encoding: .utf8) ?? ""
            throw LabResultServiceError.saveFailed("POST failed: \(bodyStr)")
        }
        return (try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]) ?? []
    }

    private func patch(url: URL, body: [String: Any], accessToken: String) async throws {
        var req = makeRequest(url: url, method: "PATCH", accessToken: accessToken)
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (_, _) = try await URLSession.shared.data(for: req)
    }

    private func decode<T: Decodable>(_ type: T.Type, from dict: [String: Any]) throws -> T {
        let data = try JSONSerialization.data(withJSONObject: dict)
        return try jsonDecoder().decode(type, from: data)
    }

    private func jsonDecoder() -> JSONDecoder {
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
        return decoder
    }
}
