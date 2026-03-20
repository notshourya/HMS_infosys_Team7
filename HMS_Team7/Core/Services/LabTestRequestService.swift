//
//  LabTestRequestService.swift
//  HMS
//
//  Hospital Management System — Lab Test Request Management
//

import Foundation
import Combine

/// A cohesive view of a lab test request for the technician dashboard
struct LabTestRequestDetail: Identifiable {
    let id: UUID
    let labTest: HMSLabTest
    let patientName: String
    let prescribingDoctorName: String
    
    var urgency: LabTestUrgency { labTest.urgency }
    var status: LabTestStatus { labTest.status }
}

@MainActor
class LabTestRequestService {
    private unowned let dataStore: HMSDataStore
    
    init(dataStore: HMSDataStore) {
        self.dataStore = dataStore
    }
    
    /// Returns pending requests sorted primarily by urgency, then by date.
    func pendingRequests() -> [LabTestRequestDetail] {
        let pending = dataStore.labTests.filter { $0.status == .pending }
        
        return pending.map { buildDetail(for: $0) }
            .sorted { (lhs, rhs) in
                if lhs.urgency.weight != rhs.urgency.weight {
                    return lhs.urgency.weight > rhs.urgency.weight
                }
                return lhs.labTest.createdAt < rhs.labTest.createdAt // Older requests first
            }
    }
    
    /// Maps a raw HMSLabTest to the detailed struct needed by the UI
    private func buildDetail(for test: HMSLabTest) -> LabTestRequestDetail {
        let patient = dataStore.patient(for: test.patientId)
        let doctor = dataStore.doctor(for: test.prescribingDoctorId)
        
        return LabTestRequestDetail(
            id: test.id,
            labTest: test,
            patientName: patient?.name ?? "Unknown Patient",
            prescribingDoctorName: doctor?.name ?? "Unknown Doctor"
        )
    }
}
