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
    case rejected
    case cancelled

    var displayName: String {
        rawValue.capitalized
    }
}

struct MedicalHistoryAccessRequest: Codable, Identifiable, Sendable {
    let id: UUID
    var patientId: UUID
    var doctorId: UUID
    var scopes: [ConsentScope]
    var reason: String?
    var status: MedicalHistoryRequestStatus
    var requestedAt: Date
    var respondedAt: Date?
    var responseNote: String?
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
