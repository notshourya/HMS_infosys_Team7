//
//  SupabaseAppointmentService.swift
//  HMS
//
//  Supabase-backed appointment, doctor, department, and availability APIs.
//

import Foundation
import os

enum SupabaseAppointmentClientError: Error, LocalizedError {
    case notConfigured
    case invalidResponse
    case decodeFailed
    case conflict
    case network(String)

    nonisolated var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Supabase is not configured."
        case .invalidResponse:
            return "Supabase returned an invalid response."
        case .decodeFailed:
            return "Failed to decode Supabase response."
        case .conflict:
            return "This time slot is no longer available."
        case .network(let message):
            return message
        }
    }
}

// 1. Definition is only Sendable
nonisolated struct SupabaseAppointmentRecord: Sendable {
    let id: UUID
    let patientId: UUID
    let doctorId: UUID
    let startsAt: Date
    let endsAt: Date
    let status: String
    let reason: String?
    let notes: String?
    let createdAt: Date
    let updatedAt: Date
}

// 2. Codable conformance moved to an extension to force nonisolated synthesis
nonisolated extension SupabaseAppointmentRecord: Codable {}

actor SupabaseAppointmentService {
    static let shared = SupabaseAppointmentService()

    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let iso8601: ISO8601DateFormatter

    private init() {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        self.iso8601 = formatter

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            let primary = ISO8601DateFormatter()
            primary.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let withFraction = primary.date(from: raw) {
                return withFraction
            }
            let fallback = ISO8601DateFormatter()
            fallback.formatOptions = [.withInternetDateTime]
            if let parsed = fallback.date(from: raw) {
                return parsed
            }
            let dateOnly = DateFormatter()
            dateOnly.locale = Locale(identifier: "en_US_POSIX")
            dateOnly.dateFormat = "yyyy-MM-dd"
            if let parsed = dateOnly.date(from: raw) {
                return parsed
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid ISO8601 date: \(raw)")
        }
        self.decoder = decoder

        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        self.encoder = encoder
    }

    func fetchDepartments(accessToken: String) async throws -> [Department] {
        let records: [DepartmentRecord] = try await get(
            path: "rest/v1/departments",
            queryItems: [
                URLQueryItem(name: "select", value: "id,name,description"),
                URLQueryItem(name: "is_active", value: "eq.true"),
                URLQueryItem(name: "order", value: "name.asc")
            ],
            accessToken: accessToken
        )

        return records.map {
            let generatedKeywords = Self.derivedKeywords(name: $0.name, description: $0.description)
            return Department(
                id: $0.id,
                name: $0.name,
                description: $0.description,
                departmentType: .medical,
                isActive: true,
                symptomKeywords: generatedKeywords,
                createdAt: Date(),
                updatedAt: Date()
            )
        }
    }

    func fetchDoctors(accessToken: String) async throws -> [HMSDoctor] {
        let profiles: [ProfileRecord] = try await get(
            path: "rest/v1/profiles",
            queryItems: [
                URLQueryItem(name: "select", value: "id,full_name,is_active"),
                URLQueryItem(name: "role", value: "eq.doctor"),
                URLQueryItem(name: "is_active", value: "eq.true")
            ],
            accessToken: accessToken
        )
        guard !profiles.isEmpty else { return [] }

        let staffRows: [StaffRecord] = try await get(
            path: "rest/v1/doctor_accounts",
            queryItems: [
                URLQueryItem(name: "select", value: "user_id,department_id,designation,license_no"),
                URLQueryItem(name: "user_id", value: "in.(\(profiles.map { $0.id.uuidString.lowercased() }.joined(separator: ",")))")
            ],
            accessToken: accessToken
        )

        let staffByUserId = Dictionary(uniqueKeysWithValues: staffRows.map { ($0.userId, $0) })
        return profiles.map { profile in
            let staff = staffByUserId[profile.id]
            return HMSDoctor(
                id: profile.id,
                name: profile.fullName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                    ? (profile.fullName ?? "Doctor")
                    : "Doctor",
                departmentId: staff?.departmentId ?? UUID(),
                designation: staff?.designation ?? "Doctor",
                registrationNumber: staff?.licenseNo,
                tags: [],
                availabilitySchedule: nil,
                isActive: profile.isActive ?? true,
                weeklyMinHours: 40
            )
        }
    }

    func fetchPatients(accessToken: String, patientIds: [UUID]) async throws -> [HMSPatient] {
        let uniquePatientIds = Array(Set(patientIds))
        guard !uniquePatientIds.isEmpty else { return [] }

        let profiles: [ProfileRecord] = try await get(
            path: "rest/v1/profiles",
            queryItems: [
                URLQueryItem(name: "select", value: "id,full_name,is_active"),
                URLQueryItem(name: "id", value: "in.(\(uniquePatientIds.map { $0.uuidString.lowercased() }.joined(separator: ",")))")
            ],
            accessToken: accessToken
        )

        let patientRows: [PatientAccountRecord] = try await get(
            path: "rest/v1/patient_accounts",
            queryItems: [
                URLQueryItem(name: "select", value: "user_id,dob,gender,blood_type"),
                URLQueryItem(name: "user_id", value: "in.(\(uniquePatientIds.map { $0.uuidString.lowercased() }.joined(separator: ",")))")
            ],
            accessToken: accessToken
        )

        let patientByUserId = Dictionary(uniqueKeysWithValues: patientRows.map { ($0.userId, $0) })
        let fallbackDOB = Calendar.current.date(byAdding: .year, value: -30, to: Date()) ?? Date()

        return profiles.map { profile in
            let patient = patientByUserId[profile.id]
            return HMSPatient(
                id: profile.id,
                name: profile.fullName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                    ? (profile.fullName ?? "Patient")
                    : "Patient",
                dob: patient?.dob ?? fallbackDOB,
                gender: patient?.gender ?? "Unknown",
                bloodType: patient?.bloodType,
                encryptedProfile: nil,
                healthkitConsent: false
            )
        }
    }

    /// Lightweight patient fetch using only the profiles table (no patient_accounts).
    /// Used as fallback when patient_accounts RLS blocks the caller (e.g. lab staff).
    func fetchPatientProfiles(accessToken: String, patientIds: [UUID]) async throws -> [HMSPatient] {
        let uniqueIds = Array(Set(patientIds))
        guard !uniqueIds.isEmpty else { return [] }

        let profiles: [ProfileRecord] = try await get(
            path: "rest/v1/profiles",
            queryItems: [
                URLQueryItem(name: "select", value: "id,full_name,is_active"),
                URLQueryItem(name: "id", value: "in.(\(uniqueIds.map { $0.uuidString.lowercased() }.joined(separator: ",")))")
            ],
            accessToken: accessToken
        )

        let fallbackDOB = Calendar.current.date(byAdding: .year, value: -30, to: Date()) ?? Date()
        return profiles.map { profile in
            HMSPatient(
                id: profile.id,
                name: profile.fullName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                    ? (profile.fullName ?? "Patient")
                    : "Patient",
                dob: fallbackDOB,
                gender: "Unknown",
                bloodType: nil,
                encryptedProfile: nil,
                healthkitConsent: false
            )
        }
    }

    func fetchDoctorAppointments(accessToken: String, doctorId: UUID) async throws -> [SupabaseAppointmentRecord] {
        try await get(
            path: "rest/v1/appointments",
            queryItems: [
                URLQueryItem(name: "select", value: "id,patient_id,doctor_id,starts_at,ends_at,status,reason,notes,created_at,updated_at"),
                URLQueryItem(name: "doctor_id", value: "eq.\(doctorId.uuidString.lowercased())"),
                URLQueryItem(name: "starts_at", value: "gte.\(iso8601.string(from: Calendar.current.startOfDay(for: Date())))"),
                URLQueryItem(name: "order", value: "starts_at.asc")
            ],
            accessToken: accessToken
        )
    }

    func fetchPatientAppointments(accessToken: String, patientId: UUID) async throws -> [SupabaseAppointmentRecord] {
        let rows: [SupabaseAppointmentRecord] = try await get(
            path: "rest/v1/appointments",
            queryItems: [
                URLQueryItem(name: "select", value: "id,patient_id,doctor_id,starts_at,ends_at,status,reason,notes,created_at,updated_at"),
                URLQueryItem(name: "patient_id", value: "eq.\(patientId.uuidString.lowercased())"),
                URLQueryItem(name: "order", value: "starts_at.asc")
            ],
            accessToken: accessToken
        )
        return rows
    }

    func fetchAvailableTimeSlots(
        accessToken: String,
        doctorId: UUID,
        on date: Date,
        slotMinutes: Int = 30
    ) async throws -> [String] {
        let dayStart = Calendar.current.startOfDay(for: date)
        guard let dayEnd = Calendar.current.date(byAdding: .day, value: 1, to: dayStart) else {
            return []
        }

        let availabilityRows: [AvailabilityRecord] = try await get(
            path: "rest/v1/doctor_availability",
            queryItems: [
                URLQueryItem(name: "select", value: "doctor_id,start_time,end_time,status"),
                URLQueryItem(name: "doctor_id", value: "eq.\(doctorId.uuidString.lowercased())"),
                URLQueryItem(name: "status", value: "eq.available"),
                URLQueryItem(name: "start_time", value: "lt.\(iso8601.string(from: dayEnd))"),
                URLQueryItem(name: "end_time", value: "gt.\(iso8601.string(from: dayStart))"),
                URLQueryItem(name: "order", value: "start_time.asc")
            ],
            accessToken: accessToken
        )

        let bookedRows: [SupabaseAppointmentRecord] = try await get(
            path: "rest/v1/appointments",
            queryItems: [
                URLQueryItem(name: "select", value: "id,patient_id,doctor_id,starts_at,ends_at,status,reason,notes,created_at,updated_at"),
                URLQueryItem(name: "doctor_id", value: "eq.\(doctorId.uuidString.lowercased())"),
                URLQueryItem(name: "starts_at", value: "gte.\(iso8601.string(from: dayStart))"),
                URLQueryItem(name: "starts_at", value: "lt.\(iso8601.string(from: dayEnd))"),
                URLQueryItem(name: "status", value: "in.(booked,completed)")
            ],
            accessToken: accessToken
        )

        let bookedStartTimes = Set(bookedRows.map { slotFormatter.string(from: $0.startsAt) })
        var slots: [String] = []

        for row in availabilityRows {
            var cursor = max(row.startTime, dayStart)
            let interval = TimeInterval(slotMinutes * 60)
            while cursor.addingTimeInterval(interval) <= min(row.endTime, dayEnd) {
                let slot = slotFormatter.string(from: cursor)
                if !bookedStartTimes.contains(slot) {
                    slots.append(slot)
                }
                cursor = cursor.addingTimeInterval(interval)
            }
        }

        return Array(Set(slots)).sorted { lhs, rhs in
            guard let l = slotFormatter.date(from: lhs), let r = slotFormatter.date(from: rhs) else { return lhs < rhs }
            return l < r
        }
    }

    func bookAppointment(
        accessToken: String,
        doctorId: UUID,
        startsAt: Date,
        endsAt: Date,
        reason: String?,
        notes: String?
    ) async throws -> SupabaseAppointmentRecord {
        let rpcPayload = BookAppointmentRPCPayload(
            pDoctorId: doctorId,
            pStartsAt: iso8601.string(from: startsAt),
            pEndsAt: iso8601.string(from: endsAt),
            pReason: reason,
            pNotes: notes
        )

        if let booked: SupabaseAppointmentRecord = try await post(
            path: "rest/v1/rpc/book_appointment",
            queryItems: [],
            body: rpcPayload,
            accessToken: accessToken,
            allowConflictAsNil: false
        ) {
            return booked
        }
        throw SupabaseAppointmentClientError.invalidResponse
    }

    func updateAppointmentStatus(
        accessToken: String,
        appointmentId: UUID,
        status: String,
        reason: String? = nil
    ) async throws {
        let payload = UpdateAppointmentPayload(status: status, notes: reason)
        let updated: [AppointmentStatusContext] = try await patch(
            path: "rest/v1/appointments",
            queryItems: [
                URLQueryItem(name: "id", value: "eq.\(appointmentId.uuidString.lowercased())"),
                URLQueryItem(name: "select", value: "id,patient_id,doctor_id,starts_at")
            ],
            body: payload,
            accessToken: accessToken
        )

        if let context = updated.first {
            try await sendPatientStatusNotificationIfNeeded(
                accessToken: accessToken,
                appointment: context,
                status: status,
                reason: reason
            )
        }
    }

    func cancelAppointment(
        accessToken: String,
        appointmentId: UUID,
        reason: String? = nil
    ) async throws {
        let payload = CancelAppointmentRPCPayload(
            pAppointmentId: appointmentId,
            pReason: reason
        )
        try await postVoid(
            path: "rest/v1/rpc/cancel_appointment",
            queryItems: [],
            body: payload,
            accessToken: accessToken
        )
    }

    func rescheduleAppointment(
        accessToken: String,
        appointmentId: UUID,
        newSlotId: UUID,
        reason: String? = nil
    ) async throws {
        let payload = RescheduleAppointmentRPCPayload(
            pAppointmentId: appointmentId,
            pNewSlotId: newSlotId,
            pReason: reason
        )
        try await postVoid(
            path: "rest/v1/rpc/reschedule_appointment",
            queryItems: [],
            body: payload,
            accessToken: accessToken
        )
    }

    func requestAppointmentReschedule(
        accessToken: String,
        appointmentId: UUID,
        doctorName: String,
        reason: String? = nil
    ) async throws {
        let payload = RequestAppointmentRescheduleRPCPayload(
            pAppointmentId: appointmentId,
            pDoctorName: normalizedDoctorName(doctorName),
            pReason: reason
        )

        try await postVoid(
            path: "rest/v1/rpc/request_appointment_reschedule",
            queryItems: [],
            body: payload,
            accessToken: accessToken
        )
    }

    // MARK: - HTTP Helpers

    private func get<T: Decodable>(
        path: String,
        queryItems: [URLQueryItem],
        accessToken: String
    ) async throws -> T {
        var request = try makeRequest(path: path, queryItems: queryItems, method: "GET", accessToken: accessToken)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, http) = try await execute(request)
        guard (200...299).contains(http.statusCode) else {
            throw mapHTTPError(data: data, statusCode: http.statusCode, context: path)
        }
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw SupabaseAppointmentClientError.decodeFailed
        }
    }

    private func post<T: Decodable, Body: Encodable>(
        path: String,
        queryItems: [URLQueryItem],
        body: Body,
        accessToken: String,
        allowConflictAsNil: Bool
    ) async throws -> T? {
        var request = try makeRequest(path: path, queryItems: queryItems, method: "POST", accessToken: accessToken)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try encoder.encode(body)

        let (data, http) = try await execute(request)
        if allowConflictAsNil && (http.statusCode == 409 || http.statusCode == 406) {
            return nil
        }
        guard (200...299).contains(http.statusCode) else {
            throw mapHTTPError(data: data, statusCode: http.statusCode, context: path)
        }
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw SupabaseAppointmentClientError.decodeFailed
        }
    }

    private func postVoid<Body: Encodable>(
        path: String,
        queryItems: [URLQueryItem],
        body: Body,
        accessToken: String
    ) async throws {
        var request = try makeRequest(path: path, queryItems: queryItems, method: "POST", accessToken: accessToken)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try encoder.encode(body)

        let (data, http) = try await execute(request)
        guard (200...299).contains(http.statusCode) else {
            throw mapHTTPError(data: data, statusCode: http.statusCode, context: path)
        }
    }

    private func patch<T: Decodable, Body: Encodable>(
        path: String,
        queryItems: [URLQueryItem],
        body: Body,
        accessToken: String
    ) async throws -> T {
        var request = try makeRequest(path: path, queryItems: queryItems, method: "PATCH", accessToken: accessToken)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("return=representation", forHTTPHeaderField: "Prefer")
        request.httpBody = try encoder.encode(body)

        let (data, http) = try await execute(request)
        guard (200...299).contains(http.statusCode) else {
            throw mapHTTPError(data: data, statusCode: http.statusCode, context: path)
        }
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw SupabaseAppointmentClientError.decodeFailed
        }
    }

    private func makeRequest(
        path: String,
        queryItems: [URLQueryItem],
        method: String,
        accessToken: String
    ) throws -> URLRequest {
        guard let baseURL = SupabaseConfig.url, !SupabaseConfig.anonKey.isEmpty else {
            throw SupabaseAppointmentClientError.notConfigured
        }

        var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)
        components?.queryItems = queryItems
        guard let url = components?.url else {
            throw SupabaseAppointmentClientError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        return request
    }

    private func execute(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw SupabaseAppointmentClientError.invalidResponse
            }
            return (data, http)
        } catch {
            throw SupabaseAppointmentClientError.network(error.localizedDescription)
        }
    }

    private func mapHTTPError(data: Data, statusCode: Int, context: String) -> SupabaseAppointmentClientError {
        let body = String(data: data, encoding: .utf8) ?? "<non-utf8>"
        Logger.auth.error("[SupabaseAppointmentService] \(context, privacy: .public) failed HTTP \(statusCode, privacy: .public). body=\(body, privacy: .public)")

        if body.localizedCaseInsensitiveContains("doctor_not_available") {
            return .network("Doctor is not available at the selected time.")
        }
        if body.localizedCaseInsensitiveContains("appointment_not_reschedulable") {
            return .network("This appointment cannot be rescheduled in its current state.")
        }
        if body.localizedCaseInsensitiveContains("appointment_not_found") {
            return .network("Appointment not found.")
        }
        if body.localizedCaseInsensitiveContains("forbidden") {
            return .network("You are not allowed to change this appointment.")
        }
        if body.localizedCaseInsensitiveContains("invalid_doctor") {
            return .network("Selected doctor is not available for booking.")
        }
        if body.localizedCaseInsensitiveContains("only_patients_can_book") {
            return .network("Only patient accounts can book appointments.")
        }
        if body.localizedCaseInsensitiveContains("invalid_time_window") {
            return .network("Invalid appointment time. Please choose another slot.")
        }
        if body.localizedCaseInsensitiveContains("not_authenticated") {
            return .network("Session expired. Please sign in again.")
        }
        if statusCode == 409 || statusCode == 406 || body.localizedCaseInsensitiveContains("slot_conflict") {
            return .conflict
        }
        if statusCode == 401 || statusCode == 403 {
            return .network("You are not authorized for this action.")
        }
        return .network("Request failed (HTTP \(statusCode)).")
    }

    private func sendPatientStatusNotificationIfNeeded(
        accessToken: String,
        appointment: AppointmentStatusContext,
        status: String,
        reason: String?
    ) async throws {
        let normalizedStatus = status.lowercased()
        guard let notification = notificationContent(
            for: normalizedStatus,
            appointment: appointment,
            reason: reason
        ) else {
            return
        }

        let payload = InAppNotificationInsertPayload(
            userId: appointment.patientId,
            type: notification.type,
            title: notification.title,
            body: notification.body,
            payload: NotificationPayload(
                appointmentId: appointment.id,
                doctorId: appointment.doctorId
            )
        )

        try await postVoid(
            path: "rest/v1/in_app_notifications",
            queryItems: [],
            body: payload,
            accessToken: accessToken
        )
    }

    private func notificationContent(
        for status: String,
        appointment: AppointmentStatusContext,
        reason: String?
    ) -> (type: String, title: String, body: String)? {
        switch status {
        case "cancelled":
            let suffix = trimmedReason(reason).map { ": \($0)" } ?? "."
            return (
                "appointment_cancelled",
                "Appointment Cancelled",
                "Your appointment has been cancelled\(suffix)"
            )
        case "rescheduled":
            return (
                "appointment_rescheduled",
                "Appointment Rescheduled",
                "Your appointment has been moved to \(formattedAppointmentDate(appointment.startsAt))."
            )
        case "declined":
            let suffix = trimmedReason(reason).map { ": \($0)" } ?? "."
            return (
                "appointment_cancelled",
                "Appointment Cancelled",
                "Your appointment request was declined by the doctor\(suffix)"
            )
        default:
            return nil
        }
    }

    private func formattedAppointmentDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MMM d 'at' h:mm a"
        return formatter.string(from: date)
    }

    private func normalizedDoctorName(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Your doctor" }
        return trimmed.lowercased().hasPrefix("dr.") ? trimmed : "Dr. \(trimmed)"
    }

    private func trimmedReason(_ reason: String?) -> String? {
        let trimmed = reason?.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed?.isEmpty == false ? trimmed : nil
    }

    private var slotFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "h:mm a"
        formatter.timeZone = TimeZone(secondsFromGMT: 0) // Slots stored as nominal UTC
        return formatter
    }
    
    // MARK: - DTOs

    private struct DepartmentRecord: Decodable {
        let id: UUID
        let name: String
        let description: String?
    }

    private struct ProfileRecord: Decodable {
        let id: UUID
        let fullName: String?
        let isActive: Bool?
    }

    private struct StaffRecord: Decodable {
        let userId: UUID
        let departmentId: UUID?
        let designation: String?
        let licenseNo: String?
    }

    private struct PatientAccountRecord: Decodable {
        let userId: UUID
        let dob: Date?
        let gender: String?
        let bloodType: String?
    }

    private struct AvailabilityRecord: Decodable {
        let doctorId: UUID
        let startTime: Date
        let endTime: Date
        let status: String
    }

    private struct BookAppointmentRPCPayload: Encodable, Sendable {
        let pDoctorId: UUID
        let pStartsAt: String
        let pEndsAt: String
        let pReason: String?
        let pNotes: String?
    }

    private struct CancelAppointmentRPCPayload: Encodable, Sendable {
        let pAppointmentId: UUID
        let pReason: String?
    }

    private struct RescheduleAppointmentRPCPayload: Encodable, Sendable {
        let pAppointmentId: UUID
        let pNewSlotId: UUID
        let pReason: String?
    }

    private struct RequestAppointmentRescheduleRPCPayload: Encodable, Sendable {
        let pAppointmentId: UUID
        let pDoctorName: String
        let pReason: String?
    }

    private struct UpdateAppointmentPayload: Encodable, Sendable {
        let status: String
        let notes: String?
    }

    private struct AppointmentStatusContext: Decodable, Sendable {
        let id: UUID
        let patientId: UUID
        let doctorId: UUID
        let startsAt: Date
    }

    private struct InAppNotificationInsertPayload: Encodable, Sendable {
        let userId: UUID
        let type: String
        let title: String
        let body: String
        let payload: NotificationPayload
    }

    private struct NotificationPayload: Encodable, Sendable {
        let appointmentId: UUID
        let doctorId: UUID?
    }

    private struct AppointmentIDOnly: Decodable, Sendable {
        let id: UUID
    }
}

private extension SupabaseAppointmentService {
    static func derivedKeywords(name: String, description: String?) -> [String] {
        let raw = "\(name) \(description ?? "")".lowercased()
        let tokens = raw
            .components(separatedBy: CharacterSet.alphanumerics.union(.whitespaces).inverted)
            .joined(separator: " ")
            .split(separator: " ")
            .map(String.init)
            .filter { $0.count >= 3 }
        return Array(Set(tokens)).sorted()
    }
}
