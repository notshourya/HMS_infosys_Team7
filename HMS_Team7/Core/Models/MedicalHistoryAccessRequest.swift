//
//  MedicalHistoryAccessRequest.swift
//  HMS
//
//  Privacy-first consent request object used for doctor->patient access requests.
//

import Foundation

enum MedicalHistoryRequestStatus: String, Codable, CaseIterable, Sendable {
    case pending
    case approved
    case rejected = "denied"
    case cancelled

    var displayName: String {
        switch self {
        case .rejected:
            return "Rejected"
        default:
            return rawValue.capitalized
        }
    }
}

struct MedicalHistoryAccessRequest: Codable, Identifiable, Sendable {
    let id: UUID
    var patientId: UUID
    var doctorId: UUID
    var appointmentId: UUID?
    var scopes: [ConsentScope]
    var reason: String?
    var status: MedicalHistoryRequestStatus
    var requestedAt: Date
    var respondedAt: Date?
    var responseNote: String?

    enum CodingKeys: String, CodingKey {
        case id
        case patientId = "patient_id"
        case doctorId = "doctor_id"
        case appointmentId = "appointment_id"
        case scopes
        case reason
        case status
        case requestedAt = "requested_at"
        case respondedAt = "responded_at"
        case responseNote = "response_note"
    }
}

extension MedicalHistoryAccessRequest {
    static func sampleRequests() -> [MedicalHistoryAccessRequest] {
        let now = Date()
        let patient = HMSPatient.samplePatient
        let doctors = HMSDoctor.sampleDoctors

        return [
            MedicalHistoryAccessRequest(
                id: UUID(),
                patientId: patient.id,
                doctorId: doctors[1].id,
                appointmentId: nil,
                scopes: [.medicalHistory],
                reason: "Need history for follow-up treatment planning.",
                status: .pending,
                requestedAt: Calendar.current.date(byAdding: .hour, value: -5, to: now) ?? now,
                respondedAt: nil,
                responseNote: nil
            ),
        ]
    }
}
