//
//  SupabaseModels.swift
//  HMS
//
//  Hospital Management System — Supabase-Backed Codable Models
//

import Foundation

// MARK: - App User

struct AppUser: Codable, Identifiable, Sendable {
    let id: UUID
    var email: String
    var role: UserRole
    var publicKey: Data?
    var keyRecoveryHash: String?
    var createdAt: Date
    var isActive: Bool
    var authId: UUID
}

// MARK: - Patient

struct HMSPatient: Codable, Identifiable, Sendable, Hashable {
    let id: UUID
    var name: String
    var dob: Date
    var gender: String
    var bloodType: String?
    var encryptedProfile: Data?
    var healthkitConsent: Bool

    var initials: String {
        let parts = name.split(separator: " ")
        let first = parts.first?.prefix(1) ?? ""
        let last = parts.count > 1 ? parts.last!.prefix(1) : ""
        return "\(first)\(last)".uppercased()
    }

    var fullName: String { name }

    var age: Int {
        Calendar.current.dateComponents([.year], from: dob, to: Date()).year ?? 0
    }
}

// MARK: - Doctor

struct HMSDoctor: Codable, Identifiable, Sendable {
    let id: UUID
    var name: String
    var departmentId: UUID
    var designation: String
    var registrationNumber: String?
    var tags: [String]
    var availabilitySchedule: [String: [[String]]]?
    var isActive: Bool

    var initials: String {
        let parts = name.split(separator: " ")
        let first = parts.first?.prefix(1) ?? ""
        let last = parts.count > 1 ? parts.last!.prefix(1) : ""
        return "\(first)\(last)".uppercased()
    }

    var fullName: String { name }
    var specialization: String { designation }
}

// MARK: - Nurse

struct HMSNurse: Codable, Identifiable, Sendable {
    let id: UUID
    var name: String
    var departmentId: UUID
    var designation: String
    var registrationNumber: String?
    var shiftSchedule: [String: [[String]]]?
    var isActive: Bool

    var initials: String {
        let parts = name.split(separator: " ")
        let first = parts.first?.prefix(1) ?? ""
        let last = parts.count > 1 ? parts.last!.prefix(1) : ""
        return "\(first)\(last)".uppercased()
    }

    var fullName: String { name }
}

// MARK: - Department

enum DepartmentType: String, Codable, CaseIterable, Sendable {
    case medical
    case staff

    var displayName: String {
        switch self {
        case .medical: "Medical"
        case .staff: "Staff"
        }
    }
}

struct Department: Codable, Identifiable, Sendable {
    let id: UUID
    var name: String
    var description: String?
    var departmentType: DepartmentType
    var isActive: Bool
    var symptomKeywords: [String]
    var createdAt: Date
    var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case description
        case departmentType = "department_type"
        case isActive = "is_active"
        case symptomKeywords = "symptom_keywords"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    init(
        id: UUID,
        name: String,
        description: String?,
        departmentType: DepartmentType,
        isActive: Bool,
        symptomKeywords: [String],
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.departmentType = departmentType
        self.isActive = isActive
        self.symptomKeywords = symptomKeywords
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        description = try container.decodeIfPresent(String.self, forKey: .description)
        departmentType = try container.decodeIfPresent(DepartmentType.self, forKey: .departmentType) ?? .medical
        isActive = try container.decodeIfPresent(Bool.self, forKey: .isActive) ?? true
        symptomKeywords = try container.decodeIfPresent([String].self, forKey: .symptomKeywords) ?? []
        let now = Date()
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? now
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? now
    }
}

// MARK: - Appointment

struct HMSAppointment: Codable, Identifiable, Sendable {
    let id: UUID
    var patientId: UUID
    var doctorId: UUID
    var departmentId: UUID
    var scheduledDate: Date
    var timeSlot: String
    var status: AppointmentStatus
    var declineReason: String?
    var followUpReason: String?
    var parentAppointmentId: UUID?
    var createdAt: Date
    var updatedAt: Date

    /// Alias for scheduledDate — used by views for convenience
    var scheduledAt: Date { scheduledDate }

    /// Reason text from follow-up or decline reasons
    var reasonText: String? { followUpReason ?? declineReason }

    /// Default duration in minutes (placeholder — can be made configurable)
    var durationMinutes: Int? { 30 }
}

// MARK: - Consent Grant

struct ConsentGrant: Codable, Identifiable, Sendable {
    let id: UUID
    var patientId: UUID
    var doctorId: UUID
    var appointmentId: UUID?
    var level: ConsentLevel
    var scope: [ConsentScope]
    var grantedAt: Date
    var revokedAt: Date?
    var isActive: Bool
}

// MARK: - Medical Record

struct MedicalRecord: Codable, Identifiable, Sendable {
    let id: UUID
    var patientId: UUID
    var recordType: RecordType
    var encryptedStructuredData: Data?
    var encryptedPdfPath: String?
    var encryptedKeys: [String: Data]?
    var ocrConfidence: Double?
    var source: RecordSource
    var createdAt: Date
    var updatedAt: Date
}

// MARK: - Prescription

struct HMSPrescription: Codable, Identifiable, Sendable {
    let id: UUID
    var appointmentId: UUID
    var doctorId: UUID
    var patientId: UUID
    var version: Int
    var parentPrescriptionId: UUID?
    var encryptedPdfPath: String
    var encryptedStructuredData: Data
    var encryptedKeys: [String: Data]
    var validUntil: Date
    var status: PrescriptionStatus
    var createdAt: Date
    var updatedAt: Date
}

// MARK: - Medication Order

struct MedicationOrder: Codable, Identifiable, Sendable {
    let id: UUID
    var prescriptionId: UUID
    var patientId: UUID
    var medicationName: String
    var quantityOrdered: Int
    var paymentStatus: PaymentStatus
    var orderStatus: OrderStatus
    var createdAt: Date
    var updatedAt: Date
}

// MARK: - Lab Test

struct HMSLabTest: Codable, Identifiable, Sendable {
    let id: UUID
    var patientId: UUID
    var prescriptionId: UUID
    var prescriptionItemId: UUID?
    var prescribingDoctorId: UUID
    var testName: String
    var collectionType: CollectionType
    var scheduledDate: Date
    var timeSlot: String?
    var homeAddress: String?
    var sendToDoctor: Bool
    var estimatedTurnaround: String?
    var status: LabTestStatus
    var paymentStatus: PaymentStatus
    var createdAt: Date
    var updatedAt: Date
}

// MARK: - Lab Result

struct LabResult: Codable, Identifiable, Sendable {
    let id: UUID
    var labTestId: UUID
    var patientId: UUID
    var encryptedPdfPath: String?
    var encryptedStructuredData: Data?
    var encryptedKeys: [String: Data]?
    var deliveredToPatientAt: Date?
    var deliveredToDoctorAt: Date?
    var labKeyDeletedAt: Date?
    var createdAt: Date
    var updatedAt: Date
}

// MARK: - Inventory

struct InventoryItem: Codable, Identifiable, Sendable {
    let id: UUID
    var medicationName: String
    var stockQuantity: Int
    var unit: String
    var reorderThreshold: Int
    var lastRestockedAt: Date?
    var updatedAt: Date

    /// Convenience aliases used by views
    var name: String { medicationName }
    var currentStock: Int { stockQuantity }
    var minimumStock: Int { reorderThreshold }
}

// MARK: - Billing

struct BillingRecord: Codable, Identifiable, Sendable {
    let id: UUID
    var patientId: UUID
    var orderType: BillingOrderType
    var referenceId: UUID
    var amount: Decimal
    var paymentMethod: String
    var transactionId: String
    var status: BillingStatus
    var createdAt: Date
    var updatedAt: Date
}

// MARK: - Audit Log

struct AuditLogEntry: Codable, Identifiable, Sendable {
    let id: UUID
    var userId: UUID
    var action: String
    var resourceType: String
    var resourceId: UUID
    var metadata: [String: String]?
    var ipAddress: String?
    var createdAt: Date
}

// MARK: - Staff Management

struct StaffManagement: Codable, Identifiable, Sendable {
    let id: UUID
    var userId: UUID
    var departmentId: UUID?
    var shiftSchedule: [String: [[String]]]?
    var roleDetail: String
    var managedBy: UUID
    var createdAt: Date
}

// MARK: - Reminder

struct HMSReminder: Codable, Identifiable, Sendable {
    let id: UUID
    var patientId: UUID
    var prescriptionItemId: UUID?
    var type: ReminderType
    var title: String
    var timeOfDay: String
    var startDate: Date
    var endDate: Date
    var prescribedEndDate: Date?
    var recurrence: String
    var prescribedQuantity: Int?
    var purchasedQuantity: Int
    var isActive: Bool
    var notificationIds: [String]
    var createdAt: Date

    /// Computed scheduled date/time from startDate + timeOfDay
    var scheduledAt: Date {
        let parts = timeOfDay.split(separator: ":").compactMap { Int($0) }
        guard parts.count >= 2 else { return startDate }
        return Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: startDate) ?? startDate
    }

    /// Human-readable description
    var body: String {
        switch type {
        case .medication: "\(recurrence.replacingOccurrences(of: "_", with: " ").capitalized)"
        case .custom: "Custom reminder"
        case .followUp: "Follow-up reminder"
        case .appointment: "Appointment reminder"
        }
    }
}

// MARK: - Calendar Event

struct HMSCalendarEvent: Codable, Identifiable, Sendable {
    let id: UUID
    var patientId: UUID
    var reminderId: UUID?
    var appointmentId: UUID?
    var title: String
    var eventType: CalendarEventType
    var date: Date
    var time: String?
    var isAllDay: Bool
    var colorTag: String?
    var notes: String?
    var isCompleted: Bool
    var createdAt: Date
}
