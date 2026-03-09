//
//  AdminInstruction.swift
//  HMS
//
//  Privacy-first admin directives for role-based operational guidance.
//  These instructions must not contain plaintext patient medical data.
//

import Foundation

enum AdminInstructionPriority: String, Codable, CaseIterable, Sendable {
    case low
    case medium
    case high
    case critical

    var rank: Int {
        switch self {
        case .low: 0
        case .medium: 1
        case .high: 2
        case .critical: 3
        }
    }

    var displayName: String {
        rawValue.capitalized
    }
}

struct AdminInstruction: Codable, Identifiable, Sendable {
    let id: UUID
    var targetRole: UserRole
    var targetUserId: UUID?
    var title: String
    var body: String
    var category: String
    var priority: AdminInstructionPriority
    var requiresAcknowledgement: Bool
    var acknowledgedBy: [UUID]
    var dueAt: Date?
    var createdAt: Date
    var createdByAdminId: UUID?

    func isAcknowledged(by userId: UUID?) -> Bool {
        guard let userId else { return false }
        return acknowledgedBy.contains(userId)
    }
}

extension AdminInstruction {
    static func sampleInstructions() -> [AdminInstruction] {
        let now = Date()
        let cal = Calendar.current

        return [
            AdminInstruction(
                id: UUID(),
                targetRole: .doctor,
                targetUserId: nil,
                title: "Update Follow-up Documentation Standard",
                body: "Use structured follow-up reason templates before closing consults. Do not include non-consented patient details in shared notes.",
                category: "Clinical Governance",
                priority: .high,
                requiresAcknowledgement: true,
                acknowledgedBy: [],
                dueAt: cal.date(byAdding: .day, value: 2, to: now),
                createdAt: now,
                createdByAdminId: nil
            ),
            AdminInstruction(
                id: UUID(),
                targetRole: .doctor,
                targetUserId: nil,
                title: "Department Slot Freeze (Sunday 14:00-16:00)",
                body: "Temporary scheduling freeze due to maintenance. Reschedule non-urgent follow-ups outside frozen slots.",
                category: "Operations",
                priority: .medium,
                requiresAcknowledgement: false,
                acknowledgedBy: [],
                dueAt: cal.date(byAdding: .day, value: 4, to: now),
                createdAt: now,
                createdByAdminId: nil
            ),
        ]
    }
}
