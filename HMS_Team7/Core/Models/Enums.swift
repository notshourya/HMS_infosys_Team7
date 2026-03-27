//
//  Enums.swift
//  HMS
//
//  Hospital Management System — Enums
//

import Foundation
import SwiftUI

// MARK: - User Roles

enum UserRole: String, Codable, CaseIterable, Identifiable {
    case patient
    case doctor
    case nurse
    case labStaff = "lab_staff"
    case pharmacyStaff = "pharmacy_staff"
    case admin

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .patient: "Patient"
        case .doctor: "Doctor"
        case .nurse: "Nurse"
        case .labStaff: "Lab Staff"
        case .pharmacyStaff: "Pharmacy Staff"
        case .admin: "Admin"
        }
    }

    var icon: String {
        switch self {
        case .patient: "person.fill"
        case .doctor: "stethoscope"
        case .nurse: "cross.vial.fill"
        case .labStaff: "flask.fill"
        case .pharmacyStaff: "cross.case.fill"
        case .admin: "gearshape.fill"
        }
    }

    var color: Color {
        switch self {
        case .patient: .blue
        case .doctor: .green
        case .nurse: .mint
        case .admin: .purple
        case .labStaff: .orange
        case .pharmacyStaff: .pink
        }
    }
}

// MARK: - Appointment

enum AppointmentStatus: String, Codable {
    case pending
    case confirmed
    case declined
    case inProgress = "in_progress"
    case completed
    case followUpPending = "follow_up_pending"
    case cancelled
    case rescheduled

    nonisolated var displayName: String {
        switch self {
        case .pending: "Pending"
        case .confirmed: "Confirmed"
        case .declined: "Declined"
        case .inProgress: "In Progress"
        case .completed: "Completed"
        case .followUpPending: "Follow-up Pending"
        case .cancelled: "Cancelled"
        case .rescheduled: "Rescheduled"
        }
    }

    var icon: String {
        switch self {
        case .pending: "clock.fill"
        case .confirmed: "calendar.badge.checkmark"
        case .declined: "xmark.circle.fill"
        case .inProgress: "play.circle.fill"
        case .completed: "checkmark.seal.fill"
        case .followUpPending: "arrow.uturn.backward.circle.fill"
        case .cancelled: "minus.circle.fill"
        case .rescheduled: "arrow.triangle.2.circlepath"
        }
    }
}

// MARK: - Consent

enum ConsentLevel: String, Codable, CaseIterable {
    case none
    case selected
    case fullAccess = "full_access"

    var displayName: String {
        switch self {
        case .none: "No Access"
        case .selected: "Selected Data"
        case .fullAccess: "Full Access"
        }
    }

    var description: String {
        switch self {
        case .none: "Doctor cannot view any of your medical data"
        case .selected: "Share only the categories you choose"
        case .fullAccess: "Doctor can view all your medical records"
        }
    }
}

enum ConsentScope: String, Codable, CaseIterable, Identifiable {
    case medicalHistory = "medical_history"
    case prescriptions
    case testResults = "test_results"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .medicalHistory: "Medical History"
        case .prescriptions: "Prescriptions"
        case .testResults: "Test Results"
        }
    }

    var icon: String {
        switch self {
        case .medicalHistory: "clock.arrow.circlepath"
        case .prescriptions: "doc.text.fill"
        case .testResults: "testtube.2"
        }
    }
}

// MARK: - Medical Records

enum RecordType: String, Codable {
    case scannedHistory = "scanned_history"
    case labResult = "lab_result"
    case prescription
    case healthkitSync = "healthkit_sync"
}

enum RecordSource: String, Codable {
    case patientUpload = "patient_upload"
    case doctorUpload = "doctor_upload"
    case labUpload = "lab_upload"
    case system
}

// MARK: - Prescriptions

enum PrescriptionStatus: String, Codable {
    case active
    case superseded
    case expired
}

enum PrescriptionItemType: String, Codable {
    case medication
    case labTest = "lab_test"
}

// MARK: - Payment & Orders

enum PaymentStatus: String, Codable {
    case pending
    case paid
    case refunded
    case failed

    var displayName: String {
        switch self {
        case .pending: "Pending"
        case .paid: "Paid"
        case .refunded: "Refunded"
        case .failed: "Failed"
        }
    }
}

enum OrderStatus: String, Codable {
    case placed
    case processing
    case ready
    case dispensed
    case cancelled
}

enum BillingOrderType: String, Codable {
    case medication
    case labTest = "lab_test"
}

enum BillingStatus: String, Codable {
    case pending
    case completed
    case refunded
    case failed
}

// MARK: - Lab

enum CollectionType: String, Codable {
    case lab
    case home
}

enum LabTestStatus: String, Codable {
    case pending
    case processing
    case completed
    case cancelled

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let rawValue = try container.decode(String.self)
        switch rawValue {
        case "pending", "booked":                       self = .pending
        case "processing", "sample_collected", "accepted": self = .processing
        case "completed", "results_ready", "delivered": self = .completed
        case "cancelled", "deleted":                    self = .cancelled
        default:                                        self = .pending
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

// MARK: - Home Collection Status

enum HomeCollectionStatus: String, Codable, CaseIterable, Sendable {
    case pending           = "pending"
    case collectorAssigned = "collector_assigned"
    case enRoute           = "en_route"
    case arrived           = "arrived"
    case sampleCollected   = "sample_collected"
    case deliveredToLab    = "delivered_to_lab"

    var displayName: String {
        switch self {
        case .pending:           "Awaiting Assignment"
        case .collectorAssigned: "Collector Assigned"
        case .enRoute:           "En Route"
        case .arrived:           "Collector Arrived"
        case .sampleCollected:   "Sample Collected"
        case .deliveredToLab:    "Delivered to Lab"
        }
    }

    var icon: String {
        switch self {
        case .pending:           "clock.fill"
        case .collectorAssigned: "person.badge.clock.fill"
        case .enRoute:           "car.fill"
        case .arrived:           "mappin.circle.fill"
        case .sampleCollected:   "cross.vial.fill"
        case .deliveredToLab:    "building.2.fill"
        }
    }

    var color: Color {
        switch self {
        case .pending:           .secondary
        case .collectorAssigned: .blue
        case .enRoute:           .orange
        case .arrived:           .yellow
        case .sampleCollected:   .teal
        case .deliveredToLab:    .green
        }
    }

    /// The next step in the progression, or nil if terminal
    var next: HomeCollectionStatus? {
        switch self {
        case .pending:           return .collectorAssigned
        case .collectorAssigned: return .enRoute
        case .enRoute:           return .arrived
        case .arrived:           return .sampleCollected
        case .sampleCollected:   return .deliveredToLab
        case .deliveredToLab:    return nil
        }
    }

    /// CTA label for the action button that advances to `next`
    var actionLabel: String {
        switch self {
        case .pending:           return "Assign Collector"
        case .collectorAssigned: return "Mark En Route"
        case .enRoute:           return "Mark Arrived"
        case .arrived:           return "Mark Sample Collected"
        case .sampleCollected:   return "Mark Delivered to Lab"
        case .deliveredToLab:    return "Start Processing"
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let rawValue = try container.decode(String.self)
        self = HomeCollectionStatus(rawValue: rawValue) ?? .pending
    }
}

enum LabTestUrgency: String, Codable, CaseIterable {
    case normal
    case high
    case emergency

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let rawValue = try container.decode(String.self)

        switch rawValue {
        case "emergency", "critical":
            self = .emergency
        case "high", "urgent", "stat":
            self = .high
        default:
            self = .normal
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    var displayName: String {
        switch self {
        case .normal:    "Normal"
        case .high:      "Urgent"
        case .emergency: "Emergency"
        }
    }

    var color: Color {
        switch self {
        case .normal:    .blue
        case .high:      .orange
        case .emergency: .red
        }
    }

    var weight: Int {
        switch self {
        case .emergency: 200
        case .high: 100
        case .normal: 0
        }
    }
}

/// Extended flag for lab report parameters (richer than LabResultFlag)
enum LabParamFlag: String, Codable, CaseIterable, Sendable {
    case normal
    case borderlineLow  = "borderline_low"
    case low
    case borderlineHigh = "borderline_high"
    case high
    case critical
    case positive
    case negative
    case reactive
    case nonReactive    = "non_reactive"

    var displayName: String {
        switch self {
        case .normal:          "Normal"
        case .borderlineLow:   "Borderline Low"
        case .low:             "Low"
        case .borderlineHigh:  "Borderline High"
        case .high:            "High"
        case .critical:        "Critical"
        case .positive:        "Positive"
        case .negative:        "Negative"
        case .reactive:        "Reactive"
        case .nonReactive:     "Non-Reactive"
        }
    }

    var color: Color {
        switch self {
        case .normal, .negative, .nonReactive: .green
        case .borderlineLow, .borderlineHigh:  .yellow
        case .low:                             .orange
        case .high:                            .orange
        case .critical:                        .red
        case .positive, .reactive:             .red
        }
    }

    var icon: String {
        switch self {
        case .normal, .negative, .nonReactive: "checkmark.circle.fill"
        case .borderlineLow:                    "arrow.down.circle"
        case .low:                              "arrow.down.circle.fill"
        case .borderlineHigh:                   "arrow.up.circle"
        case .high:                             "arrow.up.circle.fill"
        case .critical:                         "exclamationmark.triangle.fill"
        case .positive, .reactive:              "exclamationmark.circle.fill"
        }
    }

    var isAbnormal: Bool {
        switch self {
        case .normal, .negative, .nonReactive: false
        default: true
        }
    }

    /// Bridge to legacy LabResultFlag
    var asLabResultFlag: LabResultFlag {
        switch self {
        case .high, .borderlineHigh: .high
        case .low, .borderlineLow:   .low
        case .critical:              .critical
        case .positive, .reactive:   .high
        default:                     .normal
        }
    }
}

/// Audit event types for lab result access log
enum LabAuditEventType: String, Codable, Sendable {
    case uploaded
    case patientViewed   = "patient_viewed"
    case doctorViewed    = "doctor_viewed"
    case keyDeleted      = "key_deleted"
    case accessRequested = "access_requested"
    case accessApproved  = "access_approved"
    case accessDenied    = "access_denied"

    var displayName: String {
        switch self {
        case .uploaded:         "Result Uploaded"
        case .patientViewed:    "Viewed by Patient"
        case .doctorViewed:     "Viewed by Doctor"
        case .keyDeleted:       "Lab Access Revoked"
        case .accessRequested:  "Access Requested"
        case .accessApproved:   "Access Approved"
        case .accessDenied:     "Access Denied"
        }
    }

    var icon: String {
        switch self {
        case .uploaded:         "icloud.and.arrow.up.fill"
        case .patientViewed:    "eye.fill"
        case .doctorViewed:     "stethoscope"
        case .keyDeleted:       "lock.slash.fill"
        case .accessRequested:  "person.badge.key.fill"
        case .accessApproved:   "checkmark.shield.fill"
        case .accessDenied:     "xmark.shield.fill"
        }
    }

    var color: Color {
        switch self {
        case .uploaded:         .purple
        case .patientViewed:    .blue
        case .doctorViewed:     .teal
        case .keyDeleted:       .red
        case .accessRequested:  .orange
        case .accessApproved:   .green
        case .accessDenied:     .red
        }
    }
}

// MARK: - Reminders & Calendar

enum ReminderType: String, Codable {
    case medication
    case custom
    case followUp = "follow_up"
    case appointment
}

enum CalendarEventType: String, Codable {
    case medication
    case appointment
    case followUp = "follow_up"
    case labTest = "lab_test"
    case custom
}

// MARK: - Health

enum HealthMetricSource: String, Codable {
    case healthkit
    case manual
}

// MARK: - Schedule / Slots

enum TemplateStatus: String, Codable, CaseIterable {
    case pending
    case approved
    case modified
    case rejected

    var displayName: String {
        switch self {
        case .pending:  "Pending Review"
        case .approved: "Approved"
        case .modified: "Returned – Needs Edit"
        case .rejected: "Rejected"
        }
    }

    var color: Color {
        switch self {
        case .pending:  .orange
        case .approved: .green
        case .modified: .blue
        case .rejected: .red
        }
    }

    var icon: String {
        switch self {
        case .pending:  "clock.fill"
        case .approved: "checkmark.seal.fill"
        case .modified: "arrow.uturn.backward.circle.fill"
        case .rejected: "xmark.circle.fill"
        }
    }
}

enum SlotStatus: String, Codable, CaseIterable {
    case available
    case booked
    case blocked
    case completed

    var displayName: String {
        switch self {
        case .available: "Available"
        case .booked:    "Booked"
        case .blocked:   "Blocked"
        case .completed: "Completed"
        }
    }

    var color: Color {
        switch self {
        case .available: .green
        case .booked:    .blue
        case .blocked:   .red
        case .completed: .secondary
        }
    }
}

enum NotificationType: String, Codable {
    case appointmentBooked      = "appointment_booked"
    case appointmentRescheduled = "appointment_rescheduled"
    case appointmentRescheduleRequested = "appointment_reschedule_requested"
    case appointmentCancelled   = "appointment_cancelled"
    case followUpMarked         = "follow_up_marked"
    case slotRequestReviewed    = "slot_request_reviewed"
    case slotAutoCancelled      = "slot_auto_cancelled"
    // Prescription notifications
    case prescriptionCreated    = "prescription_created"
    // Lab result notifications
    case labResultReady         = "lab_result_ready"
    case labResultsReady        = "lab_results_ready"
    case labResultAccessRequest = "lab_result_access_request"
    case labResultAccessGranted = "lab_result_access_granted"
    case labResultAccessDenied  = "lab_result_access_denied"
    case recordAccessRequested  = "record_access_requested"
    // Lab test booking notifications (for lab staff)
    case labTestBooked          = "lab_test_booked"
    case labTestCancelled       = "lab_test_cancelled"
    case labTestRescheduled     = "lab_test_rescheduled"
    // Doctor note notifications
    case doctorNoteAdded        = "doctor_note_added"

    var icon: String {
        switch self {
        case .appointmentBooked:      "calendar.badge.plus"
        case .appointmentRescheduled: "arrow.triangle.2.circlepath"
        case .appointmentRescheduleRequested: "bell.badge"
        case .appointmentCancelled:   "calendar.badge.minus"
        case .followUpMarked:         "arrow.uturn.backward.circle.fill"
        case .slotRequestReviewed:    "checkmark.seal.fill"
        case .slotAutoCancelled:      "exclamationmark.triangle.fill"
        case .prescriptionCreated:    "doc.text.fill"
        case .labResultReady:         "testtube.2"
        case .labResultsReady:        "testtube.2"
        case .labResultAccessRequest: "person.badge.key.fill"
        case .labResultAccessGranted: "checkmark.shield.fill"
        case .labResultAccessDenied:  "xmark.shield.fill"
        case .recordAccessRequested:  "person.badge.key.fill"
        case .labTestBooked:          "testtube.2"
        case .labTestCancelled:       "xmark.circle.fill"
        case .labTestRescheduled:     "calendar.badge.clock"
        case .doctorNoteAdded:        "note.text"
        }
    }

    var color: Color {
        switch self {
        case .appointmentBooked:      .green
        case .appointmentRescheduled: .blue
        case .appointmentRescheduleRequested: .orange
        case .appointmentCancelled:   .red
        case .followUpMarked:         .orange
        case .slotRequestReviewed:    .teal
        case .slotAutoCancelled:      .red
        case .prescriptionCreated:    .green
        case .labResultReady:         .teal
        case .labResultsReady:        .teal
        case .labResultAccessRequest: .orange
        case .labResultAccessGranted: .green
        case .labResultAccessDenied:  .red
        case .recordAccessRequested:  .orange
        case .labTestBooked:          .teal
        case .labTestCancelled:       .red
        case .labTestRescheduled:     .blue
        case .doctorNoteAdded:        .purple
        }
    }
}

// MARK: - Auth State

enum AuthState: Equatable, Identifiable {
    case welcome
    case login
    case signUp
    case staffLogin
    case staffOTPChallenge
    case onboardingCarousel
    case onboardingPersonal
    case onboardingMedical
    case onboardingRecords
    case onboardingHealth
    case onboardingWatch

    var id: String {
        switch self {
        case .welcome: "welcome"
        case .login: "login"
        case .signUp: "signUp"
        case .staffLogin: "staffLogin"
        case .staffOTPChallenge: "staffOTPChallenge"
        case .onboardingCarousel: "onboardingCarousel"
        case .onboardingPersonal: "onboardingPersonal"
        case .onboardingMedical: "onboardingMedical"
        case .onboardingRecords: "onboardingRecords"
        case .onboardingHealth: "onboardingHealth"
        case .onboardingWatch: "onboardingWatch"
        }
    }

    /// Current step index for progress bar (0-based, nil for non-onboarding states)
    var onboardingStep: Int? {
        switch self {
        case .onboardingPersonal: 0
        case .onboardingHealth: 1
        case .onboardingMedical: 2
        case .onboardingRecords: 3
        case .onboardingWatch: 4
        default: nil
        }
    }

    static let totalOnboardingSteps = 5
}

// MARK: - Auth Error

enum AuthError: Error, LocalizedError {
    case invalidCredentials
    case invalidEmail
    case invalidEmployeeCode
    case passwordMismatch
    case weakPassword
    case networkError
    case patientMustUseSocialLogin
    case staffMustUsePasswordLogin
    case roleMismatch
    case accountNotProvisioned
    case accountDisabled
    case supabaseNotConfigured
    case unknown

    var errorDescription: String? {
        switch self {
        case .invalidCredentials: "Invalid credentials."
        case .invalidEmail: "Please enter a valid email address."
        case .invalidEmployeeCode: "Please enter a valid employee ID."
        case .passwordMismatch: "Passwords do not match."
        case .weakPassword: "Password must be at least 8 characters."
        case .networkError: "Network unavailable. Please try again."
        case .patientMustUseSocialLogin: "Patients must use Google or Apple sign-in."
        case .staffMustUsePasswordLogin: "Staff, nurse, lab, pharmacy, and admin must use employee ID and password login."
        case .roleMismatch: "Your account role does not match the selected role."
        case .accountNotProvisioned: "Your staff account is not provisioned yet. Contact admin."
        case .accountDisabled: "Your account is disabled. Contact admin."
        case .supabaseNotConfigured: "Supabase is not configured in this build."
        case .unknown: "An unknown error occurred."
        }
    }
}
