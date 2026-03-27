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
    /// Minimum hours per week set by admin in doctor_accounts.weekly_min_hours
    var weeklyMinHours: Int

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

    nonisolated init(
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

    nonisolated init(from decoder: Decoder) throws {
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
    /// Linked doctor_slot (set when patient books a concrete slot)
    var slotId: UUID?
    /// True when this appointment was created as a follow-up to a completed one
    var isFollowUp: Bool
    var createdAt: Date
    var updatedAt: Date

    /// Alias for scheduledDate — used by views for convenience
    nonisolated var scheduledAt: Date { scheduledDate }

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

    enum CodingKeys: String, CodingKey {
        case id
        case patientId = "patient_id"
        case doctorId = "doctor_id"
        case appointmentId = "appointment_id"
        case level
        case scope
        case grantedAt = "granted_at"
        case revokedAt = "revoked_at"
        case isActive = "is_active"
    }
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
    var appointmentId: UUID?
    var doctorId: UUID
    var patientId: UUID
    var diagnosis: String?
    var doctorNotes: String?
    var validUntil: Date
    var status: PrescriptionStatus
    var version: Int
    var parentPrescriptionId: UUID?
    var createdAt: Date
    var updatedAt: Date

    // Nested — populated via PostgREST ?select=*,prescription_medications(*),prescription_lab_tests(*)
    var medications: [PrescriptionMedication]
    var labTests: [PrescriptionLabTest]

    // Scan (optional encrypted image/PDF)
    var scanPath: String?    // Storage object path: {userId}/{prescriptionId}.enc
    var scanKey: String?     // Base64 AES-256-GCM symmetric key (row protected by RLS)

    var isExpired: Bool { validUntil < Date() || status == .expired || status == .superseded }
    var isActive: Bool { !isExpired }
    var hasScan: Bool { scanPath != nil }

    enum CodingKeys: String, CodingKey {
        case id
        case appointmentId       = "appointment_id"
        case doctorId            = "doctor_id"
        case patientId           = "patient_id"
        case diagnosis
        case doctorNotes         = "doctor_notes"
        case validUntil          = "valid_until"
        case status
        case version
        case parentPrescriptionId = "parent_prescription_id"
        case createdAt           = "created_at"
        case updatedAt           = "updated_at"
        case medications         = "prescription_medications"
        case labTests            = "prescription_lab_tests"
        case scanPath            = "scan_path"
        case scanKey             = "scan_key"
    }

    nonisolated init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id                    = try c.decode(UUID.self, forKey: .id)
        appointmentId         = try c.decodeIfPresent(UUID.self, forKey: .appointmentId)
        doctorId              = try c.decode(UUID.self, forKey: .doctorId)
        patientId             = try c.decode(UUID.self, forKey: .patientId)
        diagnosis             = try c.decodeIfPresent(String.self, forKey: .diagnosis)
        doctorNotes           = try c.decodeIfPresent(String.self, forKey: .doctorNotes)
        validUntil            = try c.decode(Date.self, forKey: .validUntil)
        let rawStatus         = try c.decode(String.self, forKey: .status)
        status                = PrescriptionStatus(rawValue: rawStatus) ?? .active
        version               = try c.decode(Int.self, forKey: .version)
        parentPrescriptionId  = try c.decodeIfPresent(UUID.self, forKey: .parentPrescriptionId)
        createdAt             = try c.decode(Date.self, forKey: .createdAt)
        updatedAt             = try c.decode(Date.self, forKey: .updatedAt)
        medications           = try c.decodeIfPresent([PrescriptionMedication].self, forKey: .medications) ?? []
        labTests              = try c.decodeIfPresent([PrescriptionLabTest].self, forKey: .labTests) ?? []
        scanPath              = try c.decodeIfPresent(String.self, forKey: .scanPath)
        scanKey               = try c.decodeIfPresent(String.self, forKey: .scanKey)
    }

    init(id: UUID = UUID(), appointmentId: UUID? = nil, doctorId: UUID, patientId: UUID,
         diagnosis: String? = nil, doctorNotes: String? = nil,
         validUntil: Date, status: PrescriptionStatus = .active,
         version: Int = 1, parentPrescriptionId: UUID? = nil,
         createdAt: Date = Date(), updatedAt: Date = Date(),
         medications: [PrescriptionMedication] = [], labTests: [PrescriptionLabTest] = [],
         scanPath: String? = nil, scanKey: String? = nil) {
        self.id = id; self.appointmentId = appointmentId; self.doctorId = doctorId
        self.patientId = patientId; self.diagnosis = diagnosis; self.doctorNotes = doctorNotes
        self.validUntil = validUntil; self.status = status; self.version = version
        self.parentPrescriptionId = parentPrescriptionId; self.createdAt = createdAt
        self.updatedAt = updatedAt; self.medications = medications; self.labTests = labTests
        self.scanPath = scanPath; self.scanKey = scanKey
    }
}

// MARK: - Prescription Medication

struct PrescriptionMedication: Codable, Identifiable, Sendable {
    let id: UUID
    var prescriptionId: UUID
    var medicationName: String
    var dosage: String
    var frequency: String
    var frequencyPerDay: Int?
    var durationDays: Int?
    var totalQuantity: Int?
    var instructions: String?
    var createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case prescriptionId  = "prescription_id"
        case medicationName  = "medication_name"
        case dosage, frequency
        case frequencyPerDay = "frequency_per_day"
        case durationDays    = "duration_days"
        case totalQuantity   = "total_quantity"
        case instructions
        case createdAt       = "created_at"
    }

    init(id: UUID = UUID(), prescriptionId: UUID, medicationName: String,
         dosage: String, frequency: String, frequencyPerDay: Int? = nil,
         durationDays: Int? = nil, totalQuantity: Int? = nil,
         instructions: String? = nil, createdAt: Date = Date()) {
        self.id = id; self.prescriptionId = prescriptionId
        self.medicationName = medicationName; self.dosage = dosage
        self.frequency = frequency; self.frequencyPerDay = frequencyPerDay
        self.durationDays = durationDays
        self.totalQuantity = totalQuantity ?? (frequencyPerDay.flatMap { f in durationDays.map { f * $0 } })
        self.instructions = instructions; self.createdAt = createdAt
    }
}

// MARK: - Prescription Lab Test

struct PrescriptionLabTest: Codable, Identifiable, Sendable {
    let id: UUID
    var prescriptionId: UUID
    var testName: String
    var instructions: String?
    var urgency: LabTestUrgency
    var createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case prescriptionId = "prescription_id"
        case testName       = "test_name"
        case instructions
        case urgency
        case createdAt      = "created_at"
    }

    init(id: UUID = UUID(), prescriptionId: UUID, testName: String,
         instructions: String? = nil, urgency: LabTestUrgency = .normal,
         createdAt: Date = Date()) {
        self.id = id; self.prescriptionId = prescriptionId
        self.testName = testName; self.instructions = instructions
        self.urgency = urgency; self.createdAt = createdAt
    }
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
    var urgency: LabTestUrgency
    var acceptedByLabStaffId: UUID?
    var acceptedAt: Date?
    // Home collection workflow
    var homeCollectionStatus: HomeCollectionStatus?
    var collectorId: UUID?
    var collectorAssignedAt: Date?
    var enRouteAt: Date?
    var arrivedAt: Date?
    var sampleCollectedAt: Date?
    var deliveredToLabAt: Date?
    var createdAt: Date
    var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case patientId            = "patient_id"
        case prescriptionId       = "prescription_id"
        case prescriptionItemId   = "prescription_item_id"
        case prescribingDoctorId  = "prescribing_doctor_id"
        case testName             = "test_name"
        case collectionType       = "collection_type"
        case scheduledDate        = "scheduled_date"
        case timeSlot             = "time_slot"
        case homeAddress          = "home_address"
        case sendToDoctor         = "send_to_doctor"
        case estimatedTurnaround  = "estimated_turnaround"
        case status
        case paymentStatus        = "payment_status"
        case urgency
        case acceptedByLabStaffId = "accepted_by_lab_staff_id"
        case acceptedAt           = "accepted_at"
        case homeCollectionStatus = "home_collection_status"
        case collectorId          = "collector_id"
        case collectorAssignedAt  = "collector_assigned_at"
        case enRouteAt            = "en_route_at"
        case arrivedAt            = "arrived_at"
        case sampleCollectedAt    = "sample_collected_at"
        case deliveredToLabAt     = "delivered_to_lab_at"
        case createdAt            = "created_at"
        case updatedAt            = "updated_at"
    }

    nonisolated init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id                   = try c.decode(UUID.self, forKey: .id)
        patientId            = try c.decode(UUID.self, forKey: .patientId)
        prescriptionId       = try c.decodeIfPresent(UUID.self, forKey: .prescriptionId) ?? UUID()
        prescriptionItemId   = try c.decodeIfPresent(UUID.self, forKey: .prescriptionItemId)
        prescribingDoctorId  = try c.decodeIfPresent(UUID.self, forKey: .prescribingDoctorId) ?? UUID()
        testName             = try c.decode(String.self, forKey: .testName)
        let rawType          = try c.decodeIfPresent(String.self, forKey: .collectionType) ?? CollectionType.lab.rawValue
        collectionType       = CollectionType(rawValue: rawType) ?? .lab
        let createdAtValue   = try c.decode(Date.self, forKey: .createdAt)
        scheduledDate        = try c.decodeIfPresent(Date.self, forKey: .scheduledDate) ?? createdAtValue
        timeSlot             = try c.decodeIfPresent(String.self, forKey: .timeSlot)
        homeAddress          = try c.decodeIfPresent(String.self, forKey: .homeAddress)
        sendToDoctor         = try c.decodeIfPresent(Bool.self, forKey: .sendToDoctor) ?? false
        estimatedTurnaround  = try c.decodeIfPresent(String.self, forKey: .estimatedTurnaround)
        status               = try c.decodeIfPresent(LabTestStatus.self, forKey: .status) ?? .pending
        let rawPayment       = try c.decodeIfPresent(String.self, forKey: .paymentStatus) ?? PaymentStatus.pending.rawValue
        paymentStatus        = PaymentStatus(rawValue: rawPayment) ?? .pending
        urgency              = try c.decodeIfPresent(LabTestUrgency.self, forKey: .urgency) ?? .normal
        acceptedByLabStaffId = try c.decodeIfPresent(UUID.self, forKey: .acceptedByLabStaffId)
        acceptedAt           = try c.decodeIfPresent(Date.self, forKey: .acceptedAt)
        homeCollectionStatus = try c.decodeIfPresent(HomeCollectionStatus.self, forKey: .homeCollectionStatus)
        collectorId          = try c.decodeIfPresent(UUID.self, forKey: .collectorId)
        collectorAssignedAt  = try c.decodeIfPresent(Date.self, forKey: .collectorAssignedAt)
        enRouteAt            = try c.decodeIfPresent(Date.self, forKey: .enRouteAt)
        arrivedAt            = try c.decodeIfPresent(Date.self, forKey: .arrivedAt)
        sampleCollectedAt    = try c.decodeIfPresent(Date.self, forKey: .sampleCollectedAt)
        deliveredToLabAt     = try c.decodeIfPresent(Date.self, forKey: .deliveredToLabAt)
        createdAt            = createdAtValue
        updatedAt            = try c.decode(Date.self, forKey: .updatedAt)
    }

    init(id: UUID = UUID(), patientId: UUID, prescriptionId: UUID,
         prescriptionItemId: UUID? = nil, prescribingDoctorId: UUID,
         testName: String, collectionType: CollectionType,
         scheduledDate: Date, timeSlot: String? = nil,
         homeAddress: String? = nil, sendToDoctor: Bool = false,
         estimatedTurnaround: String? = nil,
         status: LabTestStatus = .pending, paymentStatus: PaymentStatus = .pending,
         urgency: LabTestUrgency = .normal,
         acceptedByLabStaffId: UUID? = nil, acceptedAt: Date? = nil,
         homeCollectionStatus: HomeCollectionStatus? = nil,
         collectorId: UUID? = nil,
         collectorAssignedAt: Date? = nil, enRouteAt: Date? = nil,
         arrivedAt: Date? = nil, sampleCollectedAt: Date? = nil,
         deliveredToLabAt: Date? = nil,
         createdAt: Date = Date(), updatedAt: Date = Date()) {
        self.id = id; self.patientId = patientId
        self.prescriptionId = prescriptionId
        self.prescriptionItemId = prescriptionItemId
        self.prescribingDoctorId = prescribingDoctorId
        self.testName = testName; self.collectionType = collectionType
        self.scheduledDate = scheduledDate; self.timeSlot = timeSlot
        self.homeAddress = homeAddress; self.sendToDoctor = sendToDoctor
        self.estimatedTurnaround = estimatedTurnaround
        self.status = status; self.paymentStatus = paymentStatus
        self.urgency = urgency
        self.acceptedByLabStaffId = acceptedByLabStaffId
        self.acceptedAt = acceptedAt
        self.homeCollectionStatus = homeCollectionStatus
        self.collectorId = collectorId
        self.collectorAssignedAt = collectorAssignedAt
        self.enRouteAt = enRouteAt
        self.arrivedAt = arrivedAt
        self.sampleCollectedAt = sampleCollectedAt
        self.deliveredToLabAt = deliveredToLabAt
        self.createdAt = createdAt; self.updatedAt = updatedAt
    }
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

// MARK: - Lab Result (structured + E2EE)

struct HMSLabResult: Codable, Identifiable, Sendable {
    let id: UUID
    var labTestId: UUID
    var patientId: UUID
    var prescribingDoctorId: UUID?

    // Legacy plain JSONB (pre-encryption results)
    var resultSummary: [LabResultParameter]?

    // E2EE fields
    var resultCiphertext: String?     // base64 AES-256-GCM ciphertext of LabReportTemplate JSON
    var patientKey: String?           // JSON-encoded RecipientKeyWrap, base64
    var doctorKey: String?            // JSON-encoded RecipientKeyWrap, base64 (nil if not sent to doctor)
    var labKey: String?               // JSON-encoded RecipientKeyWrap, base64 (nil after deletion)
    var labKeyDeletedAt: Date?        // When lab staff access was revoked
    var pdfStoragePath: String?       // Path in lab-results Storage bucket

    var pdfPath: String?              // Legacy
    var deliveredToPatientAt: Date?
    var deliveredToDoctorAt: Date?
    var createdAt: Date

    var isEncrypted: Bool { resultCiphertext != nil }
    var labKeyDeleted: Bool { labKeyDeletedAt != nil }

    enum CodingKeys: String, CodingKey {
        case id
        case labTestId             = "lab_test_id"
        case patientId             = "patient_id"
        case prescribingDoctorId   = "prescribing_doctor_id"
        case resultSummary         = "result_summary"
        case resultCiphertext      = "result_ciphertext"
        case patientKey            = "patient_key"
        case doctorKey             = "doctor_key"
        case labKey                = "lab_key"
        case labKeyDeletedAt       = "lab_key_deleted_at"
        case pdfStoragePath        = "pdf_storage_path"
        case pdfPath               = "pdf_path"
        case deliveredToPatientAt  = "delivered_to_patient_at"
        case deliveredToDoctorAt   = "delivered_to_doctor_at"
        case createdAt             = "created_at"
    }

    nonisolated init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id                   = try c.decode(UUID.self, forKey: .id)
        labTestId            = try c.decode(UUID.self, forKey: .labTestId)
        patientId            = try c.decode(UUID.self, forKey: .patientId)
        prescribingDoctorId  = try c.decodeIfPresent(UUID.self, forKey: .prescribingDoctorId)
        resultSummary        = try c.decodeIfPresent([LabResultParameter].self, forKey: .resultSummary)
        resultCiphertext     = try c.decodeIfPresent(String.self, forKey: .resultCiphertext)
        patientKey           = try c.decodeIfPresent(String.self, forKey: .patientKey)
        doctorKey            = try c.decodeIfPresent(String.self, forKey: .doctorKey)
        labKey               = try c.decodeIfPresent(String.self, forKey: .labKey)
        labKeyDeletedAt      = try c.decodeIfPresent(Date.self, forKey: .labKeyDeletedAt)
        pdfStoragePath       = try c.decodeIfPresent(String.self, forKey: .pdfStoragePath)
        pdfPath              = try c.decodeIfPresent(String.self, forKey: .pdfPath)
        deliveredToPatientAt = try c.decodeIfPresent(Date.self, forKey: .deliveredToPatientAt)
        deliveredToDoctorAt  = try c.decodeIfPresent(Date.self, forKey: .deliveredToDoctorAt)
        createdAt            = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
    }
}

struct LabResultParameter: Codable, Sendable {
    var testParameter: String
    var value: String
    var unit: String?
    var referenceRange: String?
    var flag: LabResultFlag?

    enum CodingKeys: String, CodingKey {
        case testParameter  = "test_parameter"
        case value, unit
        case referenceRange = "reference_range"
        case flag
    }
}

enum LabResultFlag: String, Codable, Sendable {
    case normal, high, low, critical
}

// MARK: - Lab Report Template (E2EE structured result)

struct LabReportTemplate: Codable, Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    var panelName: String
    var labName: String?
    var labNumber: String?
    var reportedBy: String?
    var verifiedBy: String?
    var pathologist: String?
    var department: String?
    var collectedAt: Date?
    var reportedAt: Date
    var labNotes: String?
    var sections: [LabReportSection]

    var allParameters: [LabReportParameter] {
        sections.flatMap(\.parameters)
    }
    var abnormalCount: Int {
        allParameters.filter(\.flag.isAbnormal).count
    }
    var parameterCount: Int { allParameters.count }
}

struct LabReportSection: Codable, Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    var title: String
    var parameters: [LabReportParameter]
}

struct LabReportParameter: Codable, Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    var name: String
    var value: LabParamValue
    var unit: String?
    var referenceRange: String?
    var flag: LabParamFlag
    var method: String?
    var note: String?
}

// MARK: - Lab Parameter Value (union type)

enum LabParamValue: Codable, Equatable, Sendable {
    case numeric(Double)
    case text(String)
    case semiQuant(String)     // "+", "++", "+++", "Trace", "None"
    case ratio(Double, Double)

    var displayString: String {
        switch self {
        case .numeric(let v):
            return v.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(v)) : String(format: "%.2f", v)
        case .text(let s):
            return s
        case .semiQuant(let s):
            return s
        case .ratio(let n, let d):
            let ns = n.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(n)) : String(format: "%.1f", n)
            let ds = d.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(d)) : String(format: "%.1f", d)
            return "\(ns):\(ds)"
        }
    }

    var numericValue: Double? {
        if case .numeric(let v) = self { return v }
        return nil
    }

    enum CodingKeys: String, CodingKey {
        case type, numericValue, textValue, numerator, denominator
    }

    nonisolated func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .numeric(let v):
            try c.encode("numeric", forKey: .type)
            try c.encode(v, forKey: .numericValue)
        case .text(let s):
            try c.encode("text", forKey: .type)
            try c.encode(s, forKey: .textValue)
        case .semiQuant(let s):
            try c.encode("semiquant", forKey: .type)
            try c.encode(s, forKey: .textValue)
        case .ratio(let n, let d):
            try c.encode("ratio", forKey: .type)
            try c.encode(n, forKey: .numerator)
            try c.encode(d, forKey: .denominator)
        }
    }

    nonisolated init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = (try? c.decode(String.self, forKey: .type)) ?? "text"
        switch type {
        case "numeric":
            let v = try c.decode(Double.self, forKey: .numericValue)
            self = .numeric(v)
        case "semiquant":
            let s = (try? c.decode(String.self, forKey: .textValue)) ?? ""
            self = .semiQuant(s)
        case "ratio":
            let n = try c.decode(Double.self, forKey: .numerator)
            let d = try c.decode(Double.self, forKey: .denominator)
            self = .ratio(n, d)
        default:
            let s = (try? c.decode(String.self, forKey: .textValue)) ?? ""
            self = .text(s)
        }
    }
}

// MARK: - Lab Result Audit Entry

struct LabResultAuditEntry: Codable, Identifiable, Sendable {
    let id: UUID
    var labResultId: UUID?
    var labTestId: UUID?
    var patientId: UUID
    var actorId: UUID
    var eventType: LabAuditEventType
    var metadata: [String: String]?
    var createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case labResultId = "lab_result_id"
        case labTestId   = "lab_test_id"
        case patientId   = "patient_id"
        case actorId     = "actor_id"
        case eventType   = "event_type"
        case metadata
        case createdAt   = "created_at"
    }

    nonisolated init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id           = try c.decode(UUID.self, forKey: .id)
        labResultId  = try c.decodeIfPresent(UUID.self, forKey: .labResultId)
        labTestId    = try c.decodeIfPresent(UUID.self, forKey: .labTestId)
        patientId    = try c.decode(UUID.self, forKey: .patientId)
        actorId      = try c.decode(UUID.self, forKey: .actorId)
        let rawType  = try c.decode(String.self, forKey: .eventType)
        eventType    = LabAuditEventType(rawValue: rawType) ?? .uploaded
        metadata     = try c.decodeIfPresent([String: String].self, forKey: .metadata)
        createdAt    = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
    }
}

// MARK: - Lab Result Access Request

struct LabResultAccessRequest: Codable, Identifiable, Sendable {
    let id: UUID
    var labResultId: UUID
    var labTestId: UUID
    var patientId: UUID
    var doctorId: UUID
    var reason: String?
    var status: LabResultAccessStatus
    var requestedAt: Date
    var respondedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id
        case labResultId  = "lab_result_id"
        case labTestId    = "lab_test_id"
        case patientId    = "patient_id"
        case doctorId     = "doctor_id"
        case reason, status
        case requestedAt  = "requested_at"
        case respondedAt  = "responded_at"
    }

    nonisolated init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id          = try c.decode(UUID.self, forKey: .id)
        labResultId = try c.decode(UUID.self, forKey: .labResultId)
        labTestId   = try c.decode(UUID.self, forKey: .labTestId)
        patientId   = try c.decode(UUID.self, forKey: .patientId)
        doctorId    = try c.decode(UUID.self, forKey: .doctorId)
        reason      = try c.decodeIfPresent(String.self, forKey: .reason)
        let rawStatus = try c.decode(String.self, forKey: .status)
        status      = LabResultAccessStatus(rawValue: rawStatus) ?? .pending
        requestedAt = try c.decodeIfPresent(Date.self, forKey: .requestedAt) ?? Date()
        respondedAt = try c.decodeIfPresent(Date.self, forKey: .respondedAt)
    }
}

enum LabResultAccessStatus: String, Codable, Sendable {
    case pending, approved, denied, cancelled
}

struct MedicalRecordAttachmentMetadata: Codable, Hashable, Sendable {
    let fileName: String
    let fileExtension: String
    let storagePath: String
    let encryptionKey: String
    let fileSizeBytes: Int
    let source: String
    let uploadedAt: String

    enum CodingKeys: String, CodingKey {
        case fileName
        case fileExtension
        case storagePath
        case encryptionKey
        case fileSizeBytes
        case source
        case uploadedAt
    }

    init(
        fileName: String,
        fileExtension: String,
        storagePath: String,
        encryptionKey: String,
        fileSizeBytes: Int,
        source: String,
        uploadedAt: String
    ) {
        self.fileName = fileName
        self.fileExtension = fileExtension
        self.storagePath = storagePath
        self.encryptionKey = encryptionKey
        self.fileSizeBytes = fileSizeBytes
        self.source = source
        self.uploadedAt = uploadedAt
    }

    nonisolated init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        fileName = try c.decode(String.self, forKey: .fileName)
        fileExtension = try c.decode(String.self, forKey: .fileExtension)
        storagePath = try c.decode(String.self, forKey: .storagePath)
        encryptionKey = try c.decode(String.self, forKey: .encryptionKey)
        fileSizeBytes = try c.decode(Int.self, forKey: .fileSizeBytes)
        source = try c.decode(String.self, forKey: .source)
        uploadedAt = try c.decode(String.self, forKey: .uploadedAt)
    }

    nonisolated func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(fileName, forKey: .fileName)
        try c.encode(fileExtension, forKey: .fileExtension)
        try c.encode(storagePath, forKey: .storagePath)
        try c.encode(encryptionKey, forKey: .encryptionKey)
        try c.encode(fileSizeBytes, forKey: .fileSizeBytes)
        try c.encode(source, forKey: .source)
        try c.encode(uploadedAt, forKey: .uploadedAt)
    }
}

// MARK: - Medical History Entry

struct MedicalHistoryEntry: Codable, Identifiable, Sendable {
    let id: UUID
    var patientId: UUID
    var eventType: String       // "lab_result" | "prescription" | "procedure" | "diagnosis"
    var title: String
    var summary: String?
    var eventDate: Date
    var orderingDoctorId: UUID?
    var prescriptionId: UUID?
    var labResultId: UUID?
    var createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case patientId        = "patient_id"
        case eventType        = "event_type"
        case title, summary
        case eventDate        = "event_date"
        case orderingDoctorId = "ordering_doctor_id"
        case prescriptionId   = "prescription_id"
        case labResultId      = "lab_result_id"
        case createdAt        = "created_at"
    }

    init(
        id: UUID,
        patientId: UUID,
        eventType: String,
        title: String,
        summary: String?,
        eventDate: Date,
        orderingDoctorId: UUID?,
        prescriptionId: UUID?,
        labResultId: UUID?,
        createdAt: Date
    ) {
        self.id = id
        self.patientId = patientId
        self.eventType = eventType
        self.title = title
        self.summary = summary
        self.eventDate = eventDate
        self.orderingDoctorId = orderingDoctorId
        self.prescriptionId = prescriptionId
        self.labResultId = labResultId
        self.createdAt = createdAt
    }

    nonisolated init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        patientId = try c.decode(UUID.self, forKey: .patientId)
        eventType = try c.decode(String.self, forKey: .eventType)
        title = try c.decode(String.self, forKey: .title)
        summary = try c.decodeIfPresent(String.self, forKey: .summary)
        eventDate = try c.decode(Date.self, forKey: .eventDate)
        orderingDoctorId = try c.decodeIfPresent(UUID.self, forKey: .orderingDoctorId)
        prescriptionId = try c.decodeIfPresent(UUID.self, forKey: .prescriptionId)
        labResultId = try c.decodeIfPresent(UUID.self, forKey: .labResultId)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
    }

    nonisolated func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(patientId, forKey: .patientId)
        try c.encode(eventType, forKey: .eventType)
        try c.encode(title, forKey: .title)
        try c.encodeIfPresent(summary, forKey: .summary)
        try c.encode(eventDate, forKey: .eventDate)
        try c.encodeIfPresent(orderingDoctorId, forKey: .orderingDoctorId)
        try c.encodeIfPresent(prescriptionId, forKey: .prescriptionId)
        try c.encodeIfPresent(labResultId, forKey: .labResultId)
        try c.encode(createdAt, forKey: .createdAt)
    }

    var attachmentMetadata: MedicalRecordAttachmentMetadata? {
        guard let summary,
              let data = summary.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(MedicalRecordAttachmentMetadata.self, from: data)
    }

    var isUploadedDocument: Bool {
        attachmentMetadata != nil || eventType == "document_upload"
    }
}

// MARK: - Doctor Lab Notes (E2EE)

struct DoctorLabNote: Codable, Identifiable, Sendable {
    let id: UUID
    var labResultId: UUID
    var labTestId: UUID
    var doctorId: UUID
    var patientId: UUID

    // E2EE fields
    var noteCiphertext: String          // base64 AES-256-GCM ciphertext
    var patientKey: String              // JSON-encoded RecipientKeyWrap for patient
    var doctorKey: String               // JSON-encoded RecipientKeyWrap for doctor

    var createdAt: Date
    var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case labResultId    = "lab_result_id"
        case labTestId      = "lab_test_id"
        case doctorId       = "doctor_id"
        case patientId      = "patient_id"
        case noteCiphertext = "note_ciphertext"
        case patientKey     = "patient_key"
        case doctorKey      = "doctor_key"
        case createdAt      = "created_at"
        case updatedAt      = "updated_at"
    }

    nonisolated init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id              = try c.decode(UUID.self, forKey: .id)
        labResultId     = try c.decode(UUID.self, forKey: .labResultId)
        labTestId       = try c.decode(UUID.self, forKey: .labTestId)
        doctorId        = try c.decode(UUID.self, forKey: .doctorId)
        patientId       = try c.decode(UUID.self, forKey: .patientId)
        noteCiphertext  = try c.decode(String.self, forKey: .noteCiphertext)
        patientKey      = try c.decode(String.self, forKey: .patientKey)
        doctorKey       = try c.decode(String.self, forKey: .doctorKey)
        createdAt       = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt       = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
    }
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
    var roleDetail: String
    var managedBy: UUID
    var createdAt: Date
}

// MARK: - Staff Shift

/// One date-specific shift assigned by admin to a Nurse / Lab / Pharmacy staff member.
/// Maps to the `staff_shifts` table.
struct StaffShift: Codable, Identifiable, Sendable {
    let id: UUID
    var staffId: UUID
    var shiftDate: Date
    var startTime: String
    var endTime: String
    var notes: String?
    var createdAt: Date
    var updatedAt: Date  

    enum CodingKeys: String, CodingKey {
        case id, notes
        case staffId   = "staff_id"
        case shiftDate = "shift_date"
        case startTime = "start_time"
        case endTime   = "end_time"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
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
    nonisolated var scheduledAt: Date {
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

// MARK: - Doctor Weekly Template

/// One slot rule inside a template's `slot_rules` JSONB array.
/// dayOfWeek uses ISO numbering: 1=Monday … 7=Sunday
struct SlotRule: Codable, Identifiable {
    /// Client-side only — not persisted in JSONB
    var id: UUID = UUID()
    var dayOfWeek: Int    // 1…7
    var startTime: String // "HH:mm"
    var endTime: String   // "HH:mm"

    /// Duration in hours for this rule
    var durationHours: Double {
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm"
        guard let s = fmt.date(from: startTime),
              let e = fmt.date(from: endTime) else { return 0 }
        return max(0, e.timeIntervalSince(s) / 3600)
    }

    var dayName: String {
        switch dayOfWeek {
        case 1: "Monday"
        case 2: "Tuesday"
        case 3: "Wednesday"
        case 4: "Thursday"
        case 5: "Friday"
        case 6: "Saturday"
        case 7: "Sunday"
        default: "Day \(dayOfWeek)"
        }
    }

    enum CodingKeys: String, CodingKey {
        case dayOfWeek  = "day_of_week"
        case startTime  = "start_time"
        case endTime    = "end_time"
    }
}

struct DoctorWeeklyTemplate: Codable, Identifiable, Sendable {
    let id: UUID
    var doctorId: UUID
    var slotRules: [SlotRule]
    var totalWeeklyHours: Double
    var status: TemplateStatus
    var adminNotes: String?
    var reviewedBy: UUID?
    var reviewedAt: Date?
    var effectiveFrom: Date?
    var createdAt: Date
    var updatedAt: Date

    /// Total hours computed from rules (used for local validation before submit)
    var computedWeeklyHours: Double {
        slotRules.reduce(0) { $0 + $1.durationHours }
    }

    enum CodingKeys: String, CodingKey {
        case id, status
        case doctorId          = "doctor_id"
        case slotRules         = "slot_rules"
        case totalWeeklyHours  = "total_weekly_hours"
        case adminNotes        = "admin_notes"
        case reviewedBy        = "reviewed_by"
        case reviewedAt        = "reviewed_at"
        case effectiveFrom     = "effective_from"
        case createdAt         = "created_at"
        case updatedAt         = "updated_at"
    }
}

// MARK: - Doctor Slot

struct DoctorSlot: Codable, Identifiable, Sendable {
    let id: UUID
    var doctorId: UUID
    var templateId: UUID?
    var slotDate: Date          // DATE only — decoded as midnight UTC
    var startTime: String       // "HH:mm"
    var endTime: String         // "HH:mm"
    var status: SlotStatus
    var blockedReason: String?
    var createdAt: Date
    var updatedAt: Date

    /// Full start timestamp for the slot (combines slotDate + startTime in device timezone)
    var startDatetime: Date {
        var cal = Calendar.current
        cal.timeZone = TimeZone.current
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm"
        fmt.timeZone = TimeZone.current
        guard let t = fmt.date(from: startTime) else { return slotDate }
        let tc = cal.dateComponents([.hour, .minute], from: t)
        return cal.date(bySettingHour: tc.hour ?? 0, minute: tc.minute ?? 0, second: 0, of: slotDate) ?? slotDate
    }

    var endDatetime: Date {
        var cal = Calendar.current
        cal.timeZone = TimeZone.current
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm"
        fmt.timeZone = TimeZone.current
        guard let t = fmt.date(from: endTime) else { return slotDate }
        let tc = cal.dateComponents([.hour, .minute], from: t)
        return cal.date(bySettingHour: tc.hour ?? 0, minute: tc.minute ?? 0, second: 0, of: slotDate) ?? slotDate
    }

    var durationHours: Double {
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm"
        guard let s = fmt.date(from: startTime),
              let e = fmt.date(from: endTime) else { return 0 }
        return max(0, e.timeIntervalSince(s) / 3600)
    }

    enum CodingKeys: String, CodingKey {
        case id, status
        case doctorId      = "doctor_id"
        case templateId    = "template_id"
        case slotDate      = "slot_date"
        case startTime     = "start_time"
        case endTime       = "end_time"
        case blockedReason = "blocked_reason"
        case createdAt     = "created_at"
        case updatedAt     = "updated_at"
    }
}

// MARK: - In-App Notification

struct InAppNotification: Codable, Identifiable, Sendable {
    let id: UUID
    var userId: UUID
    var type: NotificationType
    var title: String
    var body: String
    var payload: [String: String]?
    var isRead: Bool
    var createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, type, title, body, payload
        case userId    = "user_id"
        case isRead    = "is_read"
        case createdAt = "created_at"
    }
}
