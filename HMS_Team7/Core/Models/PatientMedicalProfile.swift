//
//  PatientMedicalProfile.swift
//  HMS
//
//  Hospital Management System — Production-Grade Patient Medical Profile
//
//  Single source of truth for all patient medical data.
//  Aggregates from: Onboarding, HealthKit, Vision OCR, Prescriptions, Lab Results.
//

import Foundation

// MARK: - Core Profile

struct PatientMedicalProfile: Codable, Identifiable {
    let id: UUID
    var patientId: UUID

    // — Personal Vitals —
    var bloodType: String?
    var heightCm: Double?
    var weightKg: Double?
    var bmi: Double? {
        guard let h = heightCm, let w = weightKg, h > 0 else { return nil }
        let heightM = h / 100.0
        return (w / (heightM * heightM) * 10).rounded() / 10
    }

    // — Medical History —
    var allergies: [Allergy]
    var existingConditions: [Condition]
    var diagnoses: [Diagnosis]
    var surgicalHistory: [SurgicalRecord]
    var familyHistory: [FamilyCondition]

    // — Current Treatment —
    var currentMedications: [ProfileMedication]
    var immunizations: [Immunization]

    // — Latest Vitals Snapshot (from HealthKit) —
    var latestVitals: VitalsSnapshot?

    // — Linked Records (auto-populated UUIDs) —
    var linkedPrescriptionIds: [UUID]
    var linkedLabTestIds: [UUID]
    var linkedMedicalRecordIds: [UUID]

    // — Emergency —
    var emergencyContactName: String?
    var emergencyContactPhone: String?

    // — OCR Review Queue —
    var pendingReviewItems: [PendingReviewItem]

    // — Audit —
    var dataSourceLog: [ProfileDataSource]
    var versionHistory: [FieldVersionEntry]
    var lastUpdatedAt: Date
    var createdAt: Date

    // CodingKeys to exclude computed bmi
    enum CodingKeys: String, CodingKey {
        case id, patientId
        case bloodType, heightCm, weightKg
        case allergies, existingConditions, diagnoses, surgicalHistory, familyHistory
        case currentMedications, immunizations
        case latestVitals
        case linkedPrescriptionIds, linkedLabTestIds, linkedMedicalRecordIds
        case emergencyContactName, emergencyContactPhone
        case pendingReviewItems
        case dataSourceLog, versionHistory, lastUpdatedAt, createdAt
    }
}

// MARK: - Allergy

struct Allergy: Codable, Identifiable, Hashable {
    let id: UUID
    var name: String
    var severity: AllergySeverity?
    var source: ProfileSourceType
    var addedAt: Date

    static func == (lhs: Allergy, rhs: Allergy) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

enum AllergySeverity: String, Codable, CaseIterable {
    case mild, moderate, severe

    var displayName: String { rawValue.capitalized }

    var color: String {
        switch self {
        case .mild: return "yellow"
        case .moderate: return "orange"
        case .severe: return "red"
        }
    }
}

// MARK: - Condition

struct Condition: Codable, Identifiable {
    let id: UUID
    var name: String
    var icd10Code: String?
    var diagnosedDate: Date?
    var source: ProfileSourceType
    var isCurrent: Bool
}

// MARK: - Diagnosis

struct Diagnosis: Codable, Identifiable {
    let id: UUID
    var name: String
    var icd10Code: String?
    var diagnosedDate: Date?
    var source: ProfileSourceType
    var confidence: Double?         // OCR confidence (nil = manual/certain)
    var isCurrent: Bool
}

// MARK: - Medication (Profile-level)

struct ProfileMedication: Codable, Identifiable {
    let id: UUID
    var name: String
    var rxNormCode: String?
    var dosageValue: Double?
    var dosageUnit: String?         // "mg", "ml", "mcg"
    var frequency: String?
    var route: String?              // "oral", "topical", "injection"
    var source: ProfileSourceType
    var isActive: Bool
    var startDate: Date?
    var endDate: Date?
}

// MARK: - Surgical Record

struct SurgicalRecord: Codable, Identifiable {
    let id: UUID
    var procedure: String
    var date: Date?
    var source: ProfileSourceType
}

// MARK: - Family Condition

struct FamilyCondition: Codable, Identifiable {
    let id: UUID
    var condition: String
    var relationship: String        // "father", "mother", "sibling"
}

// MARK: - Immunization

struct Immunization: Codable, Identifiable {
    let id: UUID
    var name: String
    var date: Date?
    var source: ProfileSourceType
}

// MARK: - Vitals Snapshot (HealthKit 26+ types)

struct VitalsSnapshot: Codable {
    // Vital Signs
    var heartRate: Double?
    var restingHeartRate: Double?
    var bpSystolic: Double?
    var bpDiastolic: Double?
    var bloodOxygen: Double?
    var bloodGlucose: Double?
    var bodyTemperature: Double?
    var respiratoryRate: Double?
    var hrv: Double?
    var atrialFibBurden: Double?

    // Body Measurements
    var weight: Double?
    var height: Double?
    var bodyFatPct: Double?
    var leanBodyMass: Double?
    var waistCircumference: Double?

    // Metabolic
    var vo2Max: Double?

    // Activity
    var steps: Double?
    var sleepHours: Double?
    var activeEnergy: Double?
    var exerciseMinutes: Double?
    var distanceWalkRun: Double?
    var flightsClimbed: Double?
    var dietaryEnergy: Double?

    var timestamp: Date
}

// MARK: - Vital Range Validation

struct VitalRange {
    let min: Double
    let max: Double
    let unit: String

    func isPlausible(_ value: Double) -> Bool {
        value >= min && value <= max
    }
}

enum VitalRanges {
    static let ranges: [String: VitalRange] = [
        "heartRate":       VitalRange(min: 20,  max: 250,  unit: "bpm"),
        "restingHeartRate": VitalRange(min: 20, max: 150,  unit: "bpm"),
        "bpSystolic":      VitalRange(min: 50,  max: 300,  unit: "mmHg"),
        "bpDiastolic":     VitalRange(min: 20,  max: 200,  unit: "mmHg"),
        "bloodOxygen":     VitalRange(min: 50,  max: 100,  unit: "%"),
        "bloodGlucose":    VitalRange(min: 20,  max: 600,  unit: "mg/dL"),
        "bodyTemperature": VitalRange(min: 90,  max: 110,  unit: "°F"),
        "respiratoryRate": VitalRange(min: 4,   max: 60,   unit: "br/min"),
        "weight":          VitalRange(min: 1,   max: 500,  unit: "kg"),
        "height":          VitalRange(min: 30,  max: 280,  unit: "cm"),
        "hrv":             VitalRange(min: 1,   max: 300,  unit: "ms"),
        "vo2Max":          VitalRange(min: 10,  max: 100,  unit: "mL/kg/min"),
    ]

    static func validate(_ key: String, value: Double) -> Bool {
        guard let range = ranges[key] else { return true }
        return range.isPlausible(value)
    }
}

// MARK: - OCR Review Queue

struct PendingReviewItem: Codable, Identifiable {
    let id: UUID
    var fieldType: ReviewFieldType
    var extractedValue: String
    var extractedDetail: String?    // e.g. dosage for medication
    var confidence: Double
    var documentDate: String?
    var createdAt: Date

    /// Items below this threshold are flagged for special attention
    var needsAttention: Bool { confidence < 0.7 }
}

enum ReviewFieldType: String, Codable, CaseIterable {
    case diagnosis, medication, labValue, allergy

    var displayName: String {
        switch self {
        case .diagnosis: return "Diagnosis"
        case .medication: return "Medication"
        case .labValue: return "Lab Value"
        case .allergy: return "Allergy"
        }
    }

    var icon: String {
        switch self {
        case .diagnosis: return "stethoscope"
        case .medication: return "pills.fill"
        case .labValue: return "testtube.2"
        case .allergy: return "allergens.fill"
        }
    }
}

// MARK: - Version History

struct FieldVersionEntry: Codable, Identifiable {
    let id: UUID
    var fieldName: String
    var previousValue: String       // JSON-encoded old value
    var newValue: String            // JSON-encoded new value
    var source: ProfileSourceType
    var changedAt: Date
}

// MARK: - Audit Trail

struct ProfileDataSource: Codable, Identifiable {
    let id: UUID
    var source: ProfileSourceType
    var fieldUpdated: String
    var detail: String?             // e.g. "Added Amoxicillin 500mg"
    var timestamp: Date
}

enum ProfileSourceType: String, Codable, CaseIterable {
    case onboarding
    case healthkit
    case ocrScan = "ocr_scan"
    case manual
    case appointment
    case prescription
    case labResult = "lab_result"

    var displayName: String {
        switch self {
        case .onboarding: return "Onboarding"
        case .healthkit: return "HealthKit"
        case .ocrScan: return "Document Scan"
        case .manual: return "Manual Entry"
        case .appointment: return "Appointment"
        case .prescription: return "Prescription"
        case .labResult: return "Lab Result"
        }
    }

    var icon: String {
        switch self {
        case .onboarding: return "person.badge.plus"
        case .healthkit: return "heart.fill"
        case .ocrScan: return "doc.text.viewfinder"
        case .manual: return "pencil"
        case .appointment: return "stethoscope"
        case .prescription: return "pills.fill"
        case .labResult: return "testtube.2"
        }
    }
}
