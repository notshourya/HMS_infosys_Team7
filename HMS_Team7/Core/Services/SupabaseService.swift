//
//  SupabaseService.swift
//  HMS
//
//  Hospital Management System — Supabase Database Service
//
//  Protocol-based design: HMSDatabaseService protocol defines the interface,
//  MockDatabaseService implements it with in-memory data for development.
//  When supabase-swift SDK is added, create SupabaseDatabaseService conforming to the same protocol.
//
//  To add Supabase SDK:
//    1. Xcode → File → Add Package Dependencies
//    2. URL: https://github.com/supabase/supabase-swift
//    3. Add "Supabase" product to target
//    4. Replace MockDatabaseService with SupabaseDatabaseService
//

import Foundation
import Combine

// MARK: - Database Service Protocol

/// Abstract interface for all database operations.
/// Decouples views/ViewModels from the concrete backend (Supabase vs. Mock).
protocol HMSDatabaseService: Sendable {

    // MARK: - Auth / Users
    func fetchUser(authId: UUID) async throws -> AppUser?
    func createUser(_ user: AppUser) async throws
    func updateUserPublicKey(userId: UUID, publicKey: Data) async throws
    func deactivateUser(userId: UUID) async throws

    // MARK: - Patients
    func fetchPatient(userId: UUID) async throws -> HMSPatient?
    func fetchAllPatients() async throws -> [HMSPatient]
    func createPatient(_ patient: HMSPatient) async throws
    func updatePatient(_ patient: HMSPatient) async throws

    // MARK: - Doctors
    func fetchDoctor(userId: UUID) async throws -> HMSDoctor?
    func fetchAllDoctors() async throws -> [HMSDoctor]
    func fetchDoctors(departmentId: UUID) async throws -> [HMSDoctor]
    func updateDoctorSchedule(doctorId: UUID, schedule: [String: [[String]]]) async throws

    // MARK: - Departments
    func fetchAllDepartments() async throws -> [Department]
    func fetchDepartment(id: UUID) async throws -> Department?
    func matchDepartments(symptoms: [String]) async throws -> [Department]

    // MARK: - Appointments
    func fetchAppointments(patientId: UUID) async throws -> [HMSAppointment]
    func fetchAppointments(doctorId: UUID) async throws -> [HMSAppointment]
    func fetchAppointmentsForDate(doctorId: UUID, date: Date) async throws -> [HMSAppointment]
    func createAppointment(_ appointment: HMSAppointment) async throws
    func updateAppointmentStatus(id: UUID, status: AppointmentStatus, reason: String?) async throws

    // MARK: - Consent
    func fetchActiveConsents(patientId: UUID) async throws -> [ConsentGrant]
    func fetchConsent(patientId: UUID, doctorId: UUID) async throws -> ConsentGrant?
    func grantConsent(_ consent: ConsentGrant) async throws
    func revokeConsent(id: UUID) async throws

    // MARK: - Medical Records
    func fetchMedicalRecords(patientId: UUID) async throws -> [MedicalRecord]
    func createMedicalRecord(_ record: MedicalRecord) async throws
    func updateMedicalRecord(_ record: MedicalRecord) async throws

    // MARK: - Prescriptions
    func fetchPrescriptions(patientId: UUID) async throws -> [HMSPrescription]
    func fetchPrescriptions(doctorId: UUID) async throws -> [HMSPrescription]
    func createPrescription(_ prescription: HMSPrescription) async throws
    func supersedePrescription(id: UUID, newPrescription: HMSPrescription) async throws

    // MARK: - Lab Tests
    func fetchLabTests(patientId: UUID) async throws -> [HMSLabTest]
    func fetchPendingLabTests() async throws -> [HMSLabTest]
    func createLabTest(_ test: HMSLabTest) async throws
    func updateLabTestStatus(id: UUID, status: LabTestStatus) async throws

    // MARK: - Lab Results
    func fetchLabResult(labTestId: UUID) async throws -> LabResult?
    func createLabResult(_ result: LabResult) async throws
    func markLabKeyDeleted(labResultId: UUID) async throws

    // MARK: - Medication Orders
    func fetchMedicationOrders(patientId: UUID) async throws -> [MedicationOrder]
    func fetchPendingMedicationOrders() async throws -> [MedicationOrder]
    func createMedicationOrder(_ order: MedicationOrder) async throws
    func updateOrderStatus(id: UUID, status: OrderStatus) async throws

    // MARK: - Inventory
    func fetchAllInventory() async throws -> [InventoryItem]
    func fetchLowStockItems() async throws -> [InventoryItem]
    func updateStock(itemId: UUID, quantity: Int) async throws
    func decrementStock(itemId: UUID, by amount: Int) async throws

    // MARK: - Billing
    func fetchBillingRecords(patientId: UUID) async throws -> [BillingRecord]
    func fetchAllBillingRecords() async throws -> [BillingRecord]
    func createBillingRecord(_ record: BillingRecord) async throws
    func updateBillingStatus(id: UUID, status: BillingStatus) async throws

    // MARK: - Reminders
    func fetchReminders(patientId: UUID) async throws -> [HMSReminder]
    func createReminder(_ reminder: HMSReminder) async throws
    func updateReminder(_ reminder: HMSReminder) async throws
    func deactivateReminder(id: UUID) async throws

    // MARK: - Calendar Events
    func fetchCalendarEvents(patientId: UUID, from: Date, to: Date) async throws -> [HMSCalendarEvent]
    func createCalendarEvent(_ event: HMSCalendarEvent) async throws
    func updateCalendarEvent(_ event: HMSCalendarEvent) async throws
    func deleteCalendarEvent(id: UUID) async throws

    // MARK: - Audit Log
    func logAction(_ entry: AuditLogEntry) async throws
    func fetchAuditLog(userId: UUID, limit: Int) async throws -> [AuditLogEntry]

    // MARK: - Staff Management
    func fetchStaff(departmentId: UUID?) async throws -> [StaffManagement]
    func createStaffEntry(_ staff: StaffManagement) async throws
    func updateStaffEntry(_ staff: StaffManagement) async throws
}

// MARK: - Mock Database Service

/// In-memory implementation for development / previews.
/// Wraps HMSDataStore so all existing mock data and views continue to work.
actor MockDatabaseService: HMSDatabaseService {

    // In-memory storage — mirrors HMSDataStore data
    private var users: [AppUser] = []
    private var patients: [HMSPatient] = HMSPatient.samplePatients
    private var doctors: [HMSDoctor] = HMSDoctor.sampleDoctors
    private var departments: [Department] = Department.sampleDepartments
    private var appointments: [HMSAppointment] = HMSAppointment.generateSampleAppointments()
    private var consents: [ConsentGrant] = []
    private var medicalRecords: [MedicalRecord] = []
    private var prescriptions: [HMSPrescription] = HMSPrescription.generateSamplePrescriptions()
    private var labTests: [HMSLabTest] = HMSLabTest.generateSampleLabTests()
    private var labResults: [LabResult] = []
    private var medicationOrders: [MedicationOrder] = MedicationOrder.generateSampleOrders()
    private var inventory: [InventoryItem] = InventoryItem.sampleInventory
    private var billingRecords: [BillingRecord] = BillingRecord.generateSampleBilling()
    private var reminders: [HMSReminder] = HMSReminder.generateSampleReminders()
    private var calendarEvents: [HMSCalendarEvent] = []
    private var auditLog: [AuditLogEntry] = []
    private var staffEntries: [StaffManagement] = []

    /// Simulated network delay
    private func simulateLatency() async {
        try? await Task.sleep(nanoseconds: 200_000_000) // 200ms
    }

    // MARK: - Auth / Users

    func fetchUser(authId: UUID) async throws -> AppUser? {
        await simulateLatency()
        return users.first { $0.authId == authId }
    }

    func createUser(_ user: AppUser) async throws {
        await simulateLatency()
        users.append(user)
    }

    func updateUserPublicKey(userId: UUID, publicKey: Data) async throws {
        await simulateLatency()
        if let index = users.firstIndex(where: { $0.id == userId }) {
            users[index].publicKey = publicKey
        }
    }

    func deactivateUser(userId: UUID) async throws {
        await simulateLatency()
        if let index = users.firstIndex(where: { $0.id == userId }) {
            users[index].isActive = false
        }
    }

    // MARK: - Patients

    func fetchPatient(userId: UUID) async throws -> HMSPatient? {
        await simulateLatency()
        return patients.first { $0.id == userId }
    }

    func fetchAllPatients() async throws -> [HMSPatient] {
        await simulateLatency()
        return patients
    }

    func createPatient(_ patient: HMSPatient) async throws {
        await simulateLatency()
        patients.append(patient)
    }

    func updatePatient(_ patient: HMSPatient) async throws {
        await simulateLatency()
        if let index = patients.firstIndex(where: { $0.id == patient.id }) {
            patients[index] = patient
        }
    }

    // MARK: - Doctors

    func fetchDoctor(userId: UUID) async throws -> HMSDoctor? {
        await simulateLatency()
        return doctors.first { $0.id == userId }
    }

    func fetchAllDoctors() async throws -> [HMSDoctor] {
        await simulateLatency()
        return doctors
    }

    func fetchDoctors(departmentId: UUID) async throws -> [HMSDoctor] {
        await simulateLatency()
        return doctors.filter { $0.departmentId == departmentId }
    }

    func updateDoctorSchedule(doctorId: UUID, schedule: [String: [[String]]]) async throws {
        await simulateLatency()
        if let index = doctors.firstIndex(where: { $0.id == doctorId }) {
            doctors[index].availabilitySchedule = schedule
        }
    }

    // MARK: - Departments

    func fetchAllDepartments() async throws -> [Department] {
        await simulateLatency()
        return departments
    }

    func fetchDepartment(id: UUID) async throws -> Department? {
        await simulateLatency()
        return departments.first { $0.id == id }
    }

    func matchDepartments(symptoms: [String]) async throws -> [Department] {
        await simulateLatency()
        let lowered = symptoms.map { $0.lowercased() }
        return departments.filter { dept in
            dept.symptomKeywords.contains { keyword in
                lowered.contains { symptom in keyword.contains(symptom) || symptom.contains(keyword) }
            }
        }
    }

    // MARK: - Appointments

    func fetchAppointments(patientId: UUID) async throws -> [HMSAppointment] {
        await simulateLatency()
        return appointments.filter { $0.patientId == patientId }
            .sorted { $0.scheduledDate > $1.scheduledDate }
    }

    func fetchAppointments(doctorId: UUID) async throws -> [HMSAppointment] {
        await simulateLatency()
        return appointments.filter { $0.doctorId == doctorId }
            .sorted { $0.scheduledDate > $1.scheduledDate }
    }

    func fetchAppointmentsForDate(doctorId: UUID, date: Date) async throws -> [HMSAppointment] {
        await simulateLatency()
        return appointments.filter { appt in
            appt.doctorId == doctorId && Calendar.current.isDate(appt.scheduledDate, inSameDayAs: date)
        }.sorted { $0.timeSlot < $1.timeSlot }
    }

    func createAppointment(_ appointment: HMSAppointment) async throws {
        await simulateLatency()
        appointments.append(appointment)
    }

    func updateAppointmentStatus(id: UUID, status: AppointmentStatus, reason: String?) async throws {
        await simulateLatency()
        if let index = appointments.firstIndex(where: { $0.id == id }) {
            appointments[index].status = status
            if status == .declined { appointments[index].declineReason = reason }
            if status == .followUpPending { appointments[index].followUpReason = reason }
            appointments[index].updatedAt = Date()
        }
    }

    // MARK: - Consent

    func fetchActiveConsents(patientId: UUID) async throws -> [ConsentGrant] {
        await simulateLatency()
        return consents.filter { $0.patientId == patientId && $0.isActive }
    }

    func fetchConsent(patientId: UUID, doctorId: UUID) async throws -> ConsentGrant? {
        await simulateLatency()
        return consents.first { $0.patientId == patientId && $0.doctorId == doctorId && $0.isActive }
    }

    func grantConsent(_ consent: ConsentGrant) async throws {
        await simulateLatency()
        consents.append(consent)
    }

    func revokeConsent(id: UUID) async throws {
        await simulateLatency()
        if let index = consents.firstIndex(where: { $0.id == id }) {
            consents[index].revokedAt = Date()
            consents[index].isActive = false
        }
    }

    // MARK: - Medical Records

    func fetchMedicalRecords(patientId: UUID) async throws -> [MedicalRecord] {
        await simulateLatency()
        return medicalRecords.filter { $0.patientId == patientId }
            .sorted { $0.createdAt > $1.createdAt }
    }

    func createMedicalRecord(_ record: MedicalRecord) async throws {
        await simulateLatency()
        medicalRecords.append(record)
    }

    func updateMedicalRecord(_ record: MedicalRecord) async throws {
        await simulateLatency()
        if let index = medicalRecords.firstIndex(where: { $0.id == record.id }) {
            medicalRecords[index] = record
        }
    }

    // MARK: - Prescriptions

    func fetchPrescriptions(patientId: UUID) async throws -> [HMSPrescription] {
        await simulateLatency()
        return prescriptions.filter { $0.patientId == patientId }
            .sorted { $0.createdAt > $1.createdAt }
    }

    func fetchPrescriptions(doctorId: UUID) async throws -> [HMSPrescription] {
        await simulateLatency()
        return prescriptions.filter { $0.doctorId == doctorId }
            .sorted { $0.createdAt > $1.createdAt }
    }

    func createPrescription(_ prescription: HMSPrescription) async throws {
        await simulateLatency()
        prescriptions.append(prescription)
    }

    func supersedePrescription(id: UUID, newPrescription: HMSPrescription) async throws {
        await simulateLatency()
        if let index = prescriptions.firstIndex(where: { $0.id == id }) {
            prescriptions[index].status = .superseded
            prescriptions[index].updatedAt = Date()
        }
        prescriptions.append(newPrescription)
    }

    // MARK: - Lab Tests

    func fetchLabTests(patientId: UUID) async throws -> [HMSLabTest] {
        await simulateLatency()
        return labTests.filter { $0.patientId == patientId }
            .sorted { $0.scheduledDate > $1.scheduledDate }
    }

    func fetchPendingLabTests() async throws -> [HMSLabTest] {
        await simulateLatency()
        return labTests.filter { $0.status == .booked || $0.status == .sampleCollected || $0.status == .processing }
    }

    func createLabTest(_ test: HMSLabTest) async throws {
        await simulateLatency()
        labTests.append(test)
    }

    func updateLabTestStatus(id: UUID, status: LabTestStatus) async throws {
        await simulateLatency()
        if let index = labTests.firstIndex(where: { $0.id == id }) {
            labTests[index].status = status
            labTests[index].updatedAt = Date()
        }
    }

    // MARK: - Lab Results

    func fetchLabResult(labTestId: UUID) async throws -> LabResult? {
        await simulateLatency()
        return labResults.first { $0.labTestId == labTestId }
    }

    func createLabResult(_ result: LabResult) async throws {
        await simulateLatency()
        labResults.append(result)
    }

    func markLabKeyDeleted(labResultId: UUID) async throws {
        await simulateLatency()
        if let index = labResults.firstIndex(where: { $0.id == labResultId }) {
            labResults[index].labKeyDeletedAt = Date()
            labResults[index].updatedAt = Date()
        }
    }

    // MARK: - Medication Orders

    func fetchMedicationOrders(patientId: UUID) async throws -> [MedicationOrder] {
        await simulateLatency()
        return medicationOrders.filter { $0.patientId == patientId }
            .sorted { $0.createdAt > $1.createdAt }
    }

    func fetchPendingMedicationOrders() async throws -> [MedicationOrder] {
        await simulateLatency()
        return medicationOrders.filter { $0.orderStatus == .placed || $0.orderStatus == .processing || $0.orderStatus == .ready }
    }

    func createMedicationOrder(_ order: MedicationOrder) async throws {
        await simulateLatency()
        medicationOrders.append(order)
    }

    func updateOrderStatus(id: UUID, status: OrderStatus) async throws {
        await simulateLatency()
        if let index = medicationOrders.firstIndex(where: { $0.id == id }) {
            medicationOrders[index].orderStatus = status
            medicationOrders[index].updatedAt = Date()
        }
    }

    // MARK: - Inventory

    func fetchAllInventory() async throws -> [InventoryItem] {
        await simulateLatency()
        return inventory
    }

    func fetchLowStockItems() async throws -> [InventoryItem] {
        await simulateLatency()
        return inventory.filter { $0.stockQuantity <= $0.reorderThreshold }
    }

    func updateStock(itemId: UUID, quantity: Int) async throws {
        await simulateLatency()
        if let index = inventory.firstIndex(where: { $0.id == itemId }) {
            inventory[index].stockQuantity = quantity
            inventory[index].lastRestockedAt = Date()
            inventory[index].updatedAt = Date()
        }
    }

    func decrementStock(itemId: UUID, by amount: Int) async throws {
        await simulateLatency()
        if let index = inventory.firstIndex(where: { $0.id == itemId }) {
            inventory[index].stockQuantity = max(0, inventory[index].stockQuantity - amount)
            inventory[index].updatedAt = Date()
        }
    }

    // MARK: - Billing

    func fetchBillingRecords(patientId: UUID) async throws -> [BillingRecord] {
        await simulateLatency()
        return billingRecords.filter { $0.patientId == patientId }
            .sorted { $0.createdAt > $1.createdAt }
    }

    func fetchAllBillingRecords() async throws -> [BillingRecord] {
        await simulateLatency()
        return billingRecords.sorted { $0.createdAt > $1.createdAt }
    }

    func createBillingRecord(_ record: BillingRecord) async throws {
        await simulateLatency()
        billingRecords.append(record)
    }

    func updateBillingStatus(id: UUID, status: BillingStatus) async throws {
        await simulateLatency()
        if let index = billingRecords.firstIndex(where: { $0.id == id }) {
            billingRecords[index].status = status
            billingRecords[index].updatedAt = Date()
        }
    }

    // MARK: - Reminders

    func fetchReminders(patientId: UUID) async throws -> [HMSReminder] {
        await simulateLatency()
        return reminders.filter { $0.patientId == patientId }
    }

    func createReminder(_ reminder: HMSReminder) async throws {
        await simulateLatency()
        reminders.append(reminder)
    }

    func updateReminder(_ reminder: HMSReminder) async throws {
        await simulateLatency()
        if let index = reminders.firstIndex(where: { $0.id == reminder.id }) {
            reminders[index] = reminder
        }
    }

    func deactivateReminder(id: UUID) async throws {
        await simulateLatency()
        if let index = reminders.firstIndex(where: { $0.id == id }) {
            reminders[index].isActive = false
        }
    }

    // MARK: - Calendar Events

    func fetchCalendarEvents(patientId: UUID, from startDate: Date, to endDate: Date) async throws -> [HMSCalendarEvent] {
        await simulateLatency()
        return calendarEvents.filter { event in
            event.patientId == patientId && event.date >= startDate && event.date <= endDate
        }.sorted { $0.date < $1.date }
    }

    func createCalendarEvent(_ event: HMSCalendarEvent) async throws {
        await simulateLatency()
        calendarEvents.append(event)
    }

    func updateCalendarEvent(_ event: HMSCalendarEvent) async throws {
        await simulateLatency()
        if let index = calendarEvents.firstIndex(where: { $0.id == event.id }) {
            calendarEvents[index] = event
        }
    }

    func deleteCalendarEvent(id: UUID) async throws {
        await simulateLatency()
        calendarEvents.removeAll { $0.id == id }
    }

    // MARK: - Audit Log

    func logAction(_ entry: AuditLogEntry) async throws {
        await simulateLatency()
        auditLog.append(entry)
    }

    func fetchAuditLog(userId: UUID, limit: Int) async throws -> [AuditLogEntry] {
        await simulateLatency()
        return Array(auditLog.filter { $0.userId == userId }
            .sorted { $0.createdAt > $1.createdAt }
            .prefix(limit))
    }

    // MARK: - Staff Management

    func fetchStaff(departmentId: UUID?) async throws -> [StaffManagement] {
        await simulateLatency()
        if let deptId = departmentId {
            return staffEntries.filter { $0.departmentId == deptId }
        }
        return staffEntries
    }

    func createStaffEntry(_ staff: StaffManagement) async throws {
        await simulateLatency()
        staffEntries.append(staff)
    }

    func updateStaffEntry(_ staff: StaffManagement) async throws {
        await simulateLatency()
        if let index = staffEntries.firstIndex(where: { $0.id == staff.id }) {
            staffEntries[index] = staff
        }
    }
}

// MARK: - Supabase Configuration

/// Configuration for Supabase connection.
/// Values are injected through Build Settings -> Info.plist keys:
///   - SUPABASE_URL
///   - SUPABASE_ANON_KEY
///   - SUPABASE_OAUTH_REDIRECT_URL
///   - SUPABASE_PASSWORD_RESET_REDIRECT_URL (optional, defaults to hms-team7://auth/reset)
/// Set them via `HMS_Team7/Config/LocalSecrets.xcconfig` (gitignored).
struct SupabaseConfig {
    private static func rawInfoValue(_ key: String) -> String {
        (Bundle.main.object(forInfoDictionaryKey: key) as? String) ?? "<nil>"
    }

    private static func infoValue(_ key: String) -> String? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: key) as? String else { return nil }
        var value = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\/", with: "/")
        if value.hasPrefix("\""), value.hasSuffix("\""), value.count >= 2 {
            value.removeFirst()
            value.removeLast()
        }
        return value.isEmpty ? nil : value
    }

    static let url: URL? = {
        guard let urlString = infoValue("SUPABASE_URL") else { return nil }
        return URL(string: urlString)
    }()

    static let anonKey: String = infoValue("SUPABASE_ANON_KEY") ?? ""
    static let oauthRedirectURL: URL? = {
        guard let redirect = infoValue("SUPABASE_OAUTH_REDIRECT_URL") else { return nil }
        return URL(string: redirect)
    }()
    static let oauthCallbackScheme: String? = oauthRedirectURL?.scheme
    static let passwordResetRedirectURL: URL = {
        guard let redirect = infoValue("SUPABASE_PASSWORD_RESET_REDIRECT_URL"),
              let parsed = URL(string: redirect) else {
            return URL(string: "hms-team7://auth/reset")!
        }
        return parsed
    }()

    static var isConfigured: Bool {
        url != nil && !anonKey.isEmpty
    }

    static var debugSummary: String {
        let parsedURL = url?.absoluteString ?? "<nil>"
        let parsedRedirect = oauthRedirectURL?.absoluteString ?? "<nil>"
        let parsedPasswordResetRedirect = passwordResetRedirectURL.absoluteString
        let anonLen = anonKey.count
        return "rawURL=\(rawInfoValue("SUPABASE_URL")) parsedURL=\(parsedURL) rawRedirect=\(rawInfoValue("SUPABASE_OAUTH_REDIRECT_URL")) parsedRedirect=\(parsedRedirect) rawPasswordResetRedirect=\(rawInfoValue("SUPABASE_PASSWORD_RESET_REDIRECT_URL")) parsedPasswordResetRedirect=\(parsedPasswordResetRedirect) anonLen=\(anonLen)"
    }

    // Storage buckets
    static let prescriptionsBucket = "prescriptions"
    static let medicalRecordsBucket = "medical-records"
    static let labResultsBucket = "lab-results"
}
