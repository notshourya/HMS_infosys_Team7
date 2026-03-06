//
//  HMSDataStore.swift
//  HMS
//
//  Hospital Management System — Centralized Data Store
//

import SwiftUI
import Combine

@MainActor
class HMSDataStore: ObservableObject {
    // MARK: - Patient Data
    @Published var currentPatient: HMSPatient = HMSPatient.samplePatient
    @Published var patients: [HMSPatient] = HMSPatient.samplePatients

    // MARK: - Appointments
    @Published var appointments: [HMSAppointment] = HMSAppointment.generateSampleAppointments()

    // MARK: - Reminders
    @Published var reminders: [HMSReminder] = HMSReminder.generateSampleReminders()

    // MARK: - Doctors & Departments
    @Published var doctors: [HMSDoctor] = HMSDoctor.sampleDoctors
    @Published var departments: [Department] = Department.sampleDepartments

    // MARK: - Inventory
    @Published var inventory: [InventoryItem] = InventoryItem.sampleInventory

    // MARK: - Prescriptions
    @Published var prescriptions: [HMSPrescription] = HMSPrescription.generateSamplePrescriptions()

    // MARK: - Lab Tests
    @Published var labTests: [HMSLabTest] = HMSLabTest.generateSampleLabTests()

    // MARK: - Medication Orders
    @Published var medicationOrders: [MedicationOrder] = MedicationOrder.generateSampleOrders()

    // MARK: - Billing Records
    @Published var billingRecords: [BillingRecord] = BillingRecord.generateSampleBilling()

    // MARK: - Consent Grants
    @Published var consentGrants: [ConsentGrant] = ConsentGrant.generateSampleConsents()

    // MARK: - Medical Profile
    @Published var medicalProfile: PatientMedicalProfile = PatientMedicalProfile.sampleProfile()

    // MARK: - Computed Properties

    var upcomingAppointments: [HMSAppointment] {
        appointments
            .filter { $0.scheduledDate > Date() && ($0.status == .confirmed || $0.status == .pending) }
            .sorted { $0.scheduledDate < $1.scheduledDate }
    }

    var todayAppointments: [HMSAppointment] {
        appointments.filter { Calendar.current.isDateInToday($0.scheduledDate) }
    }

    var activeReminders: [HMSReminder] {
        reminders.filter { $0.isActive }
    }

    var medicationReminders: [HMSReminder] {
        reminders.filter { $0.type == .medication && $0.isActive }
    }

    var lowStockItems: [InventoryItem] {
        inventory.filter { $0.stockQuantity <= $0.reorderThreshold }
    }

    var activePrescriptions: [HMSPrescription] {
        prescriptions.filter { $0.status == .active }
    }

    var pendingOrders: [MedicationOrder] {
        medicationOrders.filter { $0.orderStatus == .placed || $0.orderStatus == .processing }
    }

    var upcomingLabTests: [HMSLabTest] {
        labTests.filter { $0.status == .booked && $0.scheduledDate > Date() }
            .sorted { $0.scheduledDate < $1.scheduledDate }
    }

    var totalRevenue: Decimal {
        billingRecords.filter { $0.status == .completed }.reduce(0) { $0 + $1.amount }
    }

    var followUpAppointments: [HMSAppointment] {
        appointments.filter { $0.status == .followUpPending }
    }

    // MARK: - Helpers

    func doctor(for id: UUID) -> HMSDoctor? {
        doctors.first { $0.id == id }
    }

    func department(for id: UUID) -> Department? {
        departments.first { $0.id == id }
    }

    func patient(for id: UUID) -> HMSPatient? {
        patients.first { $0.id == id }
    }

    func appointmentsForDoctor(_ doctorId: UUID) -> [HMSAppointment] {
        appointments.filter { $0.doctorId == doctorId }
    }

    func appointmentsForPatient(_ patientId: UUID) -> [HMSAppointment] {
        appointments.filter { $0.patientId == patientId }
    }

    func prescriptionsForDoctor(_ doctorId: UUID) -> [HMSPrescription] {
        prescriptions.filter { $0.doctorId == doctorId }
    }

    func prescriptionsForPatient(_ patientId: UUID) -> [HMSPrescription] {
        prescriptions.filter { $0.patientId == patientId }
    }

    func labTestsForPatient(_ patientId: UUID) -> [HMSLabTest] {
        labTests.filter { $0.patientId == patientId }
    }

    func ordersForPatient(_ patientId: UUID) -> [MedicationOrder] {
        medicationOrders.filter { $0.patientId == patientId }
    }

    func billingForPatient(_ patientId: UUID) -> [BillingRecord] {
        billingRecords.filter { $0.patientId == patientId }
    }

    // MARK: - Medical Profile Helpers

    /// Merge OCR-extracted data into the review queue (not directly into profile)
    func mergeOCRExtraction(_ data: ExtractedMedicalData) {
        for med in data.medications {
            let item = PendingReviewItem(
                id: UUID(), fieldType: .medication,
                extractedValue: med.name,
                extractedDetail: [med.dosage, med.frequency].compactMap { $0 }.joined(separator: " • "),
                confidence: data.confidence,
                documentDate: data.dateOfDocument,
                createdAt: Date()
            )
            medicalProfile.pendingReviewItems.append(item)
        }
        if let dx = data.diagnosis {
            let item = PendingReviewItem(
                id: UUID(), fieldType: .diagnosis,
                extractedValue: dx, extractedDetail: nil,
                confidence: data.confidence,
                documentDate: data.dateOfDocument,
                createdAt: Date()
            )
            medicalProfile.pendingReviewItems.append(item)
        }
        logProfileSource(source: .ocrScan, field: "pendingReviewItems", detail: "Added \(data.medications.count) meds, \(data.diagnosis != nil ? 1 : 0) diagnosis to review queue")
    }

    /// Approve a pending OCR review item and merge into profile
    func approveReviewItem(_ item: PendingReviewItem) {
        medicalProfile.pendingReviewItems.removeAll { $0.id == item.id }
        switch item.fieldType {
        case .medication:
            let med = ProfileMedication(id: UUID(), name: item.extractedValue, rxNormCode: nil, dosageValue: nil, dosageUnit: nil, frequency: item.extractedDetail, route: nil, source: .ocrScan, isActive: true, startDate: Date(), endDate: nil)
            medicalProfile.currentMedications.append(med)
        case .diagnosis:
            let dx = Diagnosis(id: UUID(), name: item.extractedValue, icd10Code: nil, diagnosedDate: Date(), source: .ocrScan, confidence: item.confidence, isCurrent: true)
            medicalProfile.diagnoses.append(dx)
        case .allergy:
            let allergy = Allergy(id: UUID(), name: item.extractedValue, severity: nil, source: .ocrScan, addedAt: Date())
            medicalProfile.allergies.append(allergy)
        case .labValue: break // Linked via lab test IDs
        }
        logProfileSource(source: .ocrScan, field: item.fieldType.rawValue, detail: "Approved: \(item.extractedValue)")
        medicalProfile.lastUpdatedAt = Date()
    }

    /// Reject a pending OCR review item
    func rejectReviewItem(_ item: PendingReviewItem) {
        medicalProfile.pendingReviewItems.removeAll { $0.id == item.id }
        logProfileSource(source: .ocrScan, field: item.fieldType.rawValue, detail: "Rejected: \(item.extractedValue)")
    }

    /// Link a prescription ID and extract its medications
    func linkPrescription(_ id: UUID) {
        guard !medicalProfile.linkedPrescriptionIds.contains(id) else { return }
        medicalProfile.linkedPrescriptionIds.append(id)
        logProfileSource(source: .prescription, field: "linkedPrescriptionIds", detail: "Linked prescription \(id.uuidString.prefix(8))")
        medicalProfile.lastUpdatedAt = Date()
    }

    /// Link a lab test ID
    func linkLabTest(_ id: UUID) {
        guard !medicalProfile.linkedLabTestIds.contains(id) else { return }
        medicalProfile.linkedLabTestIds.append(id)
        logProfileSource(source: .labResult, field: "linkedLabTestIds", detail: "Linked lab test \(id.uuidString.prefix(8))")
        medicalProfile.lastUpdatedAt = Date()
    }

    /// Update vitals from HealthKit snapshot (with range validation)
    func updateVitalsFromHealthKit(_ snapshot: VitalsSnapshot) {
        var validated = snapshot
        if let hr = validated.heartRate, !VitalRanges.validate("heartRate", value: hr) { validated.heartRate = nil }
        if let sys = validated.bpSystolic, !VitalRanges.validate("bpSystolic", value: sys) { validated.bpSystolic = nil }
        if let dia = validated.bpDiastolic, !VitalRanges.validate("bpDiastolic", value: dia) { validated.bpDiastolic = nil }
        if let spo2 = validated.bloodOxygen, !VitalRanges.validate("bloodOxygen", value: spo2) { validated.bloodOxygen = nil }
        if let gl = validated.bloodGlucose, !VitalRanges.validate("bloodGlucose", value: gl) { validated.bloodGlucose = nil }

        medicalProfile.latestVitals = validated
        // Sync weight/height into profile vitals
        if let w = validated.weight { medicalProfile.weightKg = w }
        if let h = validated.height { medicalProfile.heightCm = h }

        logProfileSource(source: .healthkit, field: "latestVitals", detail: "HealthKit refresh")
        medicalProfile.lastUpdatedAt = Date()
    }

    /// Log a profile data source change
    private func logProfileSource(source: ProfileSourceType, field: String, detail: String?) {
        let entry = ProfileDataSource(id: UUID(), source: source, fieldUpdated: field, detail: detail, timestamp: Date())
        medicalProfile.dataSourceLog.append(entry)
    }
}
