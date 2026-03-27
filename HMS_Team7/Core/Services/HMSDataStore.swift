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
    private let supabaseAppointments = SupabaseAppointmentService.shared

    // MARK: - Patient Data
    @Published var currentPatient: HMSPatient = HMSDataStore.emptyPatient()
    @Published var patients: [HMSPatient] = []

    // MARK: - Appointments
    @Published var appointments: [HMSAppointment] = []
    @Published var isSyncingAppointments: Bool = false

    // MARK: - Reminders
    @Published var reminders: [HMSReminder] = []

    // MARK: - Doctors, Nurses & Departments
    @Published var doctors: [HMSDoctor] = []
    @Published var nurses: [HMSNurse] = []
    @Published var departments: [Department] = []

    // MARK: - Inventory
    @Published var inventory: [InventoryItem] = []

    // MARK: - Prescriptions
    @Published var prescriptions: [HMSPrescription] = []

    // MARK: - Lab Tests
    @Published var labTests: [HMSLabTest] = []
    @Published var labResults: [HMSLabResult] = []
    @Published var labResultAccessRequests: [LabResultAccessRequest] = []
    @Published var medicalHistory: [MedicalHistoryEntry] = []

    // MARK: - Medication Orders
    @Published var medicationOrders: [MedicationOrder] = []

    // MARK: - Billing Records
    @Published var billingRecords: [BillingRecord] = []

    // MARK: - Consent Grants
    @Published var consentGrants: [ConsentGrant] = []

    // MARK: - Medical History Access Requests
    @Published var medicalHistoryAccessRequests: [MedicalHistoryAccessRequest] = []

    // MARK: - Admin Instructions
    @Published var adminInstructions: [AdminInstruction] = []

    // MARK: - Scheduling & Slots
    @Published var myTemplates: [DoctorWeeklyTemplate] = []      // doctor's own templates
    @Published var pendingTemplates: [DoctorWeeklyTemplate] = [] // admin: awaiting review
    @Published var doctorSlots: [DoctorSlot] = []                // doctor's own or patient-visible slots
    @Published var notifications: [InAppNotification] = []       // in-app notifications for current user

    // MARK: - Medical Profile
    @Published var medicalProfile: PatientMedicalProfile = HMSDataStore.emptyMedicalProfile()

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
        labTests.filter { $0.status == .pending && $0.scheduledDate > Date() }
            .sorted { $0.scheduledDate < $1.scheduledDate }
    }
    
    var pendingLabTests: [HMSLabTest] {
        labTests.filter { $0.status == .pending }
            .sorted { (lhs, rhs) in
                if lhs.urgency.weight != rhs.urgency.weight {
                    return lhs.urgency.weight > rhs.urgency.weight
                }
                return lhs.scheduledDate < rhs.scheduledDate
            }
    }

    @Published var totalRevenue: Decimal = 0
    @Published var medicationRevenue: Decimal = 0
    @Published var labRevenue: Decimal = 0
    @Published var consultationRevenue: Decimal = 0

    var followUpAppointments: [HMSAppointment] {
        appointments.filter { $0.status == .followUpPending }
    }

    // MARK: - Helpers

    func doctor(for id: UUID) -> HMSDoctor? {
        doctors.first { $0.id == id }
    }

    func nurse(for id: UUID) -> HMSNurse? {
        nurses.first { $0.id == id }
    }

    func department(for id: UUID) -> Department? {
        departments.first { $0.id == id }
    }

    func patient(for id: UUID) -> HMSPatient? {
        patients.first { $0.id == id }
    }

    func dutyNurse(for departmentId: UUID) -> HMSNurse? {
        nurses.first { $0.departmentId == departmentId && $0.isActive }
    }
    
    func acceptLabTest(id: UUID) {
        if let idx = labTests.firstIndex(where: { $0.id == id }) {
            labTests[idx].status = .processing
            labTests[idx].acceptedAt = Date()
            labTests[idx].updatedAt = Date()
        }
    }
    
    func startProcessingLabTest(id: UUID) {
        if let idx = labTests.firstIndex(where: { $0.id == id }) {
            labTests[idx].status = .processing
            labTests[idx].updatedAt = Date()
        }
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

    // MARK: - Admin Instruction Helpers

    func instructions(for role: UserRole, userId: UUID?) -> [AdminInstruction] {
        adminInstructions
            .filter { instruction in
                instruction.targetRole == role &&
                (instruction.targetUserId == nil || instruction.targetUserId == userId)
            }
            .sorted { lhs, rhs in
                if lhs.priority.rank != rhs.priority.rank {
                    return lhs.priority.rank > rhs.priority.rank
                }
                switch (lhs.dueAt, rhs.dueAt) {
                case let (l?, r?):
                    return l < r
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                case (nil, nil):
                    return lhs.createdAt > rhs.createdAt
                }
            }
    }

    func acknowledgeInstruction(_ instructionId: UUID, by userId: UUID?) {
        guard let userId,
              let idx = adminInstructions.firstIndex(where: { $0.id == instructionId }) else { return }
        if !adminInstructions[idx].acknowledgedBy.contains(userId) {
            adminInstructions[idx].acknowledgedBy.append(userId)
        }
    }

    // MARK: - Consent & Medical History Request Helpers

    func activeConsent(patientId: UUID, doctorId: UUID, appointmentId: UUID? = nil) -> ConsentGrant? {
        let active = consentGrants.filter {
            $0.patientId == patientId &&
            $0.doctorId == doctorId &&
            $0.isActive
        }

        if let appointmentId,
           let appointmentGrant = active.first(where: { $0.appointmentId == appointmentId }) {
            return appointmentGrant
        }

        return active.first(where: { $0.appointmentId == nil }) ?? active.first
    }

    func hasMedicalHistoryAccess(patientId: UUID, doctorId: UUID) -> Bool {
        guard let grant = activeConsent(patientId: patientId, doctorId: doctorId) else { return false }
        return grant.level == .fullAccess || grant.scope.contains(.medicalHistory)
    }

    func hasTestResultsAccess(patientId: UUID, doctorId: UUID) -> Bool {
        guard let grant = activeConsent(patientId: patientId, doctorId: doctorId) else { return false }
        return grant.level == .fullAccess || grant.scope.contains(.testResults)
    }

    func hasScopeAccess(patientId: UUID, doctorId: UUID, scope: ConsentScope) -> Bool {
        guard let grant = activeConsent(patientId: patientId, doctorId: doctorId) else { return false }
        return grant.level == .fullAccess || grant.scope.contains(scope)
    }

    func latestAccessRequest(patientId: UUID, doctorId: UUID, scope: ConsentScope) -> MedicalHistoryAccessRequest? {
        medicalHistoryAccessRequests
            .filter { $0.patientId == patientId && $0.doctorId == doctorId && $0.scopes.contains(scope) }
            .sorted { $0.requestedAt > $1.requestedAt }
            .first
    }

    func pendingAccessRequests(for patientId: UUID, scope: ConsentScope? = nil) -> [MedicalHistoryAccessRequest] {
        medicalHistoryAccessRequests
            .filter { request in
                guard request.patientId == patientId, request.status == .pending else { return false }
                if let scope {
                    return request.scopes.contains(scope)
                }
                return true
            }
            .sorted { $0.requestedAt > $1.requestedAt }
    }

    func latestMedicalHistoryRequest(patientId: UUID, doctorId: UUID) -> MedicalHistoryAccessRequest? {
        latestAccessRequest(patientId: patientId, doctorId: doctorId, scope: .medicalHistory)
    }

    func latestTestResultsRequest(patientId: UUID, doctorId: UUID) -> MedicalHistoryAccessRequest? {
        latestAccessRequest(patientId: patientId, doctorId: doctorId, scope: .testResults)
    }

    func pendingMedicalHistoryRequests(for patientId: UUID) -> [MedicalHistoryAccessRequest] {
        pendingAccessRequests(for: patientId, scope: .medicalHistory)
    }

    @discardableResult
    func requestAccess(
        patientId: UUID,
        doctorId: UUID,
        scopes: [ConsentScope],
        reason: String? = nil,
        appointmentId: UUID? = nil
    ) -> MedicalHistoryAccessRequest? {
        let uniqueScopes = Set(scopes)
        guard !uniqueScopes.isEmpty else { return nil }
        guard uniqueScopes.contains(where: { !hasScopeAccess(patientId: patientId, doctorId: doctorId, scope: $0) }) else {
            return nil
        }

        if let existingPending = medicalHistoryAccessRequests
            .filter({ $0.patientId == patientId && $0.doctorId == doctorId && $0.status == .pending })
            .sorted(by: { $0.requestedAt > $1.requestedAt })
            .first,
           Set(existingPending.scopes) == uniqueScopes {
            return existingPending
        }

        let orderedScopes = orderedScopes(uniqueScopes)
        let request = MedicalHistoryAccessRequest(
            id: UUID(),
            patientId: patientId,
            doctorId: doctorId,
            appointmentId: appointmentId,
            scopes: orderedScopes,
            reason: reason,
            status: .pending,
            requestedAt: Date(),
            respondedAt: nil,
            responseNote: nil
        )
        medicalHistoryAccessRequests.append(request)
        return request
    }

    @discardableResult
    func requestMedicalHistoryAccess(
        patientId: UUID,
        doctorId: UUID,
        reason: String? = nil,
        appointmentId: UUID? = nil
    ) -> MedicalHistoryAccessRequest? {
        requestAccess(
            patientId: patientId,
            doctorId: doctorId,
            scopes: [.medicalHistory],
            reason: reason,
            appointmentId: appointmentId
        )
    }

    @discardableResult
    func requestTestResultsAccess(patientId: UUID, doctorId: UUID, reason: String? = nil) -> MedicalHistoryAccessRequest? {
        requestAccess(
            patientId: patientId,
            doctorId: doctorId,
            scopes: [.testResults],
            reason: reason
        )
    }

    func resolveAccessRequest(_ requestId: UUID, approved: Bool, responseNote: String? = nil) {
        guard let idx = medicalHistoryAccessRequests.firstIndex(where: { $0.id == requestId }) else { return }
        var request = medicalHistoryAccessRequests[idx]
        request.status = approved ? .approved : .rejected
        request.respondedAt = Date()
        request.responseNote = responseNote
        medicalHistoryAccessRequests[idx] = request

        if approved {
            upsertLocalConsentGrant(
                patientId: request.patientId,
                doctorId: request.doctorId,
                scopes: request.scopes,
                level: .selected,
                appointmentId: request.appointmentId
            )
        }
    }

    func resolveMedicalHistoryRequest(_ requestId: UUID, approved: Bool, responseNote: String? = nil) {
        resolveAccessRequest(requestId, approved: approved, responseNote: responseNote)
    }

    func upsertAccessRequest(_ request: MedicalHistoryAccessRequest) {
        if let idx = medicalHistoryAccessRequests.firstIndex(where: { $0.id == request.id }) {
            medicalHistoryAccessRequests[idx] = request
        } else {
            medicalHistoryAccessRequests.append(request)
        }
    }

    func upsertLocalConsentGrant(
        patientId: UUID,
        doctorId: UUID,
        scopes: [ConsentScope],
        level: ConsentLevel = .selected,
        appointmentId: UUID? = nil
    ) {
        let now = Date()
        let incomingScopes = Set(scopes)

        if let idx = consentGrants.firstIndex(where: {
            $0.patientId == patientId &&
            $0.doctorId == doctorId &&
            $0.isActive
        }) {
            if consentGrants[idx].level == .fullAccess || level == .fullAccess {
                consentGrants[idx].level = .fullAccess
                consentGrants[idx].scope = ConsentScope.allCases
            } else {
                let merged = Set(consentGrants[idx].scope).union(incomingScopes)
                consentGrants[idx].level = .selected
                consentGrants[idx].scope = orderedScopes(merged)
            }
            consentGrants[idx].isActive = true
            consentGrants[idx].revokedAt = nil
            consentGrants[idx].grantedAt = now
            if consentGrants[idx].appointmentId == nil {
                consentGrants[idx].appointmentId = appointmentId
            }
            return
        }

        let resolvedLevel: ConsentLevel = level == .fullAccess ? .fullAccess : .selected
        let resolvedScopes: [ConsentScope] = resolvedLevel == .fullAccess
            ? ConsentScope.allCases
            : orderedScopes(incomingScopes)

        consentGrants.append(
            ConsentGrant(
                id: UUID(),
                patientId: patientId,
                doctorId: doctorId,
                appointmentId: appointmentId,
                level: resolvedLevel,
                scope: resolvedScopes,
                grantedAt: now,
                revokedAt: nil,
                isActive: true
            )
        )
    }

    func revokeLocalConsent(_ consentId: UUID) {
        guard let idx = consentGrants.firstIndex(where: { $0.id == consentId }) else { return }
        consentGrants[idx].isActive = false
        consentGrants[idx].revokedAt = Date()
    }

    private func orderedScopes(_ scopes: Set<ConsentScope>) -> [ConsentScope] {
        ConsentScope.allCases.filter { scopes.contains($0) }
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

    private func profileSource(for entry: MedicalHistoryEntry) -> ProfileSourceType {
        if entry.isUploadedDocument { return .ocrScan }
        if entry.prescriptionId != nil { return .prescription }
        if entry.labResultId != nil { return .labResult }
        return .manual
    }

    // MARK: - Prescription & Lab Sync

    func refreshPatientPrescriptionsAndLabData(accessToken: String, patientId: UUID) async throws {
        async let rxFetch          = PrescriptionService.shared.fetchPrescriptions(patientId: patientId, accessToken: accessToken)
        async let labTestFetch     = LabResultService.shared.fetchLabTests(patientId: patientId, accessToken: accessToken)
        async let labResultFetch   = LabResultService.shared.fetchLabResultSummaries(patientId: patientId, accessToken: accessToken)
        async let accessReqFetch   = LabResultService.shared.fetchAccessRequests(patientId: patientId, accessToken: accessToken)
        async let historyFetch     = LabResultService.shared.fetchMedicalHistory(patientId: patientId, accessToken: accessToken)

        let (rxList, labTestList, labResultList, accessReqList, historyList) = try await (
            rxFetch, labTestFetch, labResultFetch, accessReqFetch, historyFetch
        )

        Task { await PrescriptionService.shared.expireIfNeeded(rxList, accessToken: accessToken) }
        self.prescriptions            = rxList
        self.labTests                 = labTestList
        self.labResults               = labResultList
        self.labResultAccessRequests  = accessReqList
        self.medicalHistory           = historyList
        syncMedicalProfileFromClinicalData()
    }

    func refreshDoctorPrescriptionsData(accessToken: String, doctorId: UUID) async throws {
        let rxList = try await PrescriptionService.shared.fetchPrescriptions(doctorId: doctorId, accessToken: accessToken)
        self.prescriptions = rxList
    }

    func syncMedicalProfileFromClinicalData() {
        let historyIDs = Set(medicalProfile.linkedMedicalRecordIds)

        for entry in medicalHistory {
            guard entry.isUploadedDocument || entry.prescriptionId != nil || entry.labResultId != nil else { continue }
            if !historyIDs.contains(entry.id) && !medicalProfile.linkedMedicalRecordIds.contains(entry.id) {
                medicalProfile.linkedMedicalRecordIds.append(entry.id)
                logProfileSource(source: profileSource(for: entry), field: "linkedMedicalRecordIds", detail: "Linked history entry \(entry.title)")
            }
        }

        let activePrescriptions = prescriptions.filter { $0.status == .active }

        for prescription in activePrescriptions {
            if !medicalProfile.linkedPrescriptionIds.contains(prescription.id) {
                medicalProfile.linkedPrescriptionIds.append(prescription.id)
            }

            if let diagnosis = prescription.diagnosis?.trimmingCharacters(in: .whitespacesAndNewlines),
               !diagnosis.isEmpty,
               !medicalProfile.diagnoses.contains(where: { $0.name.caseInsensitiveCompare(diagnosis) == .orderedSame }) {
                medicalProfile.diagnoses.append(
                    Diagnosis(
                        id: UUID(),
                        name: diagnosis,
                        icd10Code: nil,
                        diagnosedDate: prescription.createdAt,
                        source: .prescription,
                        confidence: nil,
                        isCurrent: true
                    )
                )
                logProfileSource(source: .prescription, field: "diagnoses", detail: "Added \(diagnosis)")
            }

            for medication in prescription.medications {
                if medicalProfile.currentMedications.contains(where: {
                    $0.name.caseInsensitiveCompare(medication.medicationName) == .orderedSame &&
                    ($0.frequency ?? "").caseInsensitiveCompare(medication.frequency) == .orderedSame
                }) {
                    continue
                }

                medicalProfile.currentMedications.append(
                    ProfileMedication(
                        id: UUID(),
                        name: medication.medicationName,
                        rxNormCode: nil,
                        dosageValue: nil,
                        dosageUnit: medication.dosage,
                        frequency: medication.frequency,
                        route: medication.instructions,
                        source: .prescription,
                        isActive: true,
                        startDate: prescription.createdAt,
                        endDate: nil
                    )
                )
                logProfileSource(source: .prescription, field: "currentMedications", detail: "Added \(medication.medicationName)")
            }
        }

        for labTest in labTests {
            if !medicalProfile.linkedLabTestIds.contains(labTest.id) {
                medicalProfile.linkedLabTestIds.append(labTest.id)
                logProfileSource(source: .labResult, field: "linkedLabTestIds", detail: "Linked lab test \(labTest.testName)")
            }
        }

        for result in labResults {
            if !medicalProfile.linkedLabTestIds.contains(result.labTestId) {
                medicalProfile.linkedLabTestIds.append(result.labTestId)
            }

            for parameter in (result.resultSummary ?? []) where parameter.flag == .high || parameter.flag == .low || parameter.flag == .critical {
                let detail = [parameter.value, parameter.unit, parameter.referenceRange]
                    .compactMap { $0 }
                    .joined(separator: " ")
                if medicalProfile.pendingReviewItems.contains(where: {
                    $0.fieldType == .labValue &&
                    $0.extractedValue.caseInsensitiveCompare(parameter.testParameter) == .orderedSame &&
                    $0.extractedDetail == detail
                }) {
                    continue
                }

                medicalProfile.pendingReviewItems.append(
                    PendingReviewItem(
                        id: UUID(),
                        fieldType: .labValue,
                        extractedValue: parameter.testParameter,
                        extractedDetail: detail.isEmpty ? nil : detail,
                        confidence: 0.95,
                        documentDate: nil,
                        createdAt: Date()
                    )
                )
            }
        }

        medicalProfile.lastUpdatedAt = Date()
    }

    func refreshLabStaffData(accessToken: String, includeHistory: Bool = false) async throws {
        async let labTestFetch  = includeHistory
            ? LabResultService.shared.fetchAllLabTests(accessToken: accessToken)
            : LabResultService.shared.fetchActiveLabTests(accessToken: accessToken)
        async let deptFetch     = supabaseAppointments.fetchDepartments(accessToken: accessToken)
        async let docFetch      = supabaseAppointments.fetchDoctors(accessToken: accessToken)

        let (labTestList, depts, docs) = try await (labTestFetch, deptFetch, docFetch)

        if includeHistory {
            self.labTests = labTestList
        } else {
            let cachedHistory = self.labTests.filter { $0.status == .completed || $0.status == .cancelled }
            self.labTests = mergeLabTests(active: labTestList, cachedHistory: cachedHistory)
        }
        self.departments = mergeDepartmentKeywords(existing: self.departments, incoming: depts)
        self.doctors     = docs

        let patientIds = Array(Set(labTestList.map(\.patientId)))
        if !patientIds.isEmpty {
            do {
                let pts = try await supabaseAppointments.fetchPatients(accessToken: accessToken, patientIds: patientIds)
                self.patients = mergePatients(existing: self.patients, incoming: pts)
            } catch {
                // patient_accounts RLS may block lab staff — fall back to profiles-only fetch
                let pts = (try? await supabaseAppointments.fetchPatientProfiles(accessToken: accessToken, patientIds: patientIds)) ?? []
                if !pts.isEmpty {
                    self.patients = mergePatients(existing: self.patients, incoming: pts)
                }
            }
        }
    }

    @MainActor
    func refreshAdminAnalyticsData(accessToken: String) async {
        guard !accessToken.isEmpty else { return }
        do {
            let svc = try SupabaseBillingService(accessTokenProvider: { accessToken })
            let invoices = try await svc.fetchAdminInvoices()

            var medTotal: Decimal = 0
            var labTotal: Decimal = 0
            var consTotal: Decimal = 0
            var total: Decimal = 0

            for invoice in invoices {
                total += invoice.finalAmount
                
                // Try to parse the items array snapshot
                for itemAny in invoice.itemsSnapshotJSON {
                    guard let dict = itemAny.value as? [String: Any] else { continue }
                    
                    let typeRaw = ((dict["item_type"] as? String) ?? (dict["itemType"] as? String) ?? "").lowercased()
                    let descRaw = ((dict["description"] as? String) ?? "").lowercased()
                    let type = typeRaw.isEmpty ? descRaw : typeRaw
                    
                    // Robust numeric parsing: could be Int, Double, or String
                    func extractDecimal(keys: [String]) -> Decimal? {
                        for key in keys {
                            if let v = dict[key] as? Double { return Decimal(v) }
                            if let v = dict[key] as? Int { return Decimal(v) }
                            if let v = dict[key] as? String, let d = Decimal(string: v) { return d }
                        }
                        return nil
                    }
                    
                    var lineTotal: Decimal = 0
                    if let t = extractDecimal(keys: ["total_price", "totalPrice"]) {
                        lineTotal = t
                    } else {
                        let q = (dict["quantity"] as? Int) ?? (dict["quantity"] as? Double).map(Int.init) ?? 1
                        if let u = extractDecimal(keys: ["unit_price", "unitPrice"]) {
                            lineTotal = Decimal(q) * u
                        }
                    }

                    if type.contains("medic") || type.contains("pharmacy") || descRaw.contains("medic") || descRaw.contains("pill") {
                        medTotal += lineTotal
                    } else if type.contains("lab") || descRaw.contains("test") || descRaw.contains("blood") || type.contains("scan") {
                        labTotal += lineTotal
                    } else if type.contains("consult") || type.contains("appoint") || descRaw.contains("consult") {
                        consTotal += lineTotal
                    } else {
                        // Default fallback
                        consTotal += lineTotal
                    }
                }
            }

            self.totalRevenue = total
            self.medicationRevenue = medTotal
            self.labRevenue = labTotal
            self.consultationRevenue = consTotal
            
            // 2. Fetch Patients & Doctors for stats
            if let base = SupabaseConfig.url {
                struct MinimalProfile: Decodable { let id: UUID; let full_name: String? }
                
                var comps = URLComponents(url: base.appendingPathComponent("rest/v1/profiles"), resolvingAgainstBaseURL: false)
                comps?.queryItems = [
                    URLQueryItem(name: "select", value: "id,full_name"),
                    URLQueryItem(name: "role", value: "eq.patient")
                ]
                
                if let url = comps?.url {
                    var req = URLRequest(url: url)
                    req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
                    req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
                    req.setValue("application/json", forHTTPHeaderField: "Accept")
                    
                    if let (data, _) = try? await URLSession.shared.data(for: req),
                       let profiles = try? JSONDecoder().decode([MinimalProfile].self, from: data) {
                        self.patients = profiles.map {
                            HMSPatient(id: $0.id, name: $0.full_name ?? "Patient", dob: Date(), gender: "", bloodType: nil, encryptedProfile: nil, healthkitConsent: false)
                        }
                    }
                }
                
                // Fetch Doctors
                var docComps = URLComponents(url: base.appendingPathComponent("rest/v1/profiles"), resolvingAgainstBaseURL: false)
                docComps?.queryItems = [
                    URLQueryItem(name: "select", value: "id,full_name"),
                    URLQueryItem(name: "role", value: "eq.doctor")
                ]
                
                if let docUrl = docComps?.url {
                    var req = URLRequest(url: docUrl)
                    req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
                    req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
                    req.setValue("application/json", forHTTPHeaderField: "Accept")
                    
                    if let (data, _) = try? await URLSession.shared.data(for: req),
                       let profiles = try? JSONDecoder().decode([MinimalProfile].self, from: data) {
                        self.doctors = profiles.map {
                            HMSDoctor(id: $0.id, name: $0.full_name ?? "Doctor", departmentId: UUID(), designation: "Doctor", registrationNumber: nil, tags: [], availabilitySchedule: nil, isActive: true, weeklyMinHours: 40)
                        }
                    }
                }
                
                // 3. Fetch Appointments for stats
                struct MinimalAppt: Decodable { let id: UUID; let status: String; let starts_at: String }
                
                var apptComps = URLComponents(url: base.appendingPathComponent("rest/v1/appointments"), resolvingAgainstBaseURL: false)
                apptComps?.queryItems = [
                    URLQueryItem(name: "select", value: "id,status,starts_at")
                ]
                
                if let apptUrl = apptComps?.url {
                    var req = URLRequest(url: apptUrl)
                    req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
                    req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
                    req.setValue("application/json", forHTTPHeaderField: "Accept")
                    
                    if let (data, _) = try? await URLSession.shared.data(for: req),
                       let appts = try? JSONDecoder().decode([MinimalAppt].self, from: data) {
                        
                        let formatter = ISO8601DateFormatter()
                        formatter.formatOptions = [.withInternetDateTime]
                        
                        self.appointments = appts.map {
                            HMSAppointment(
                                id: $0.id,
                                patientId: UUID(), doctorId: UUID(), departmentId: UUID(),
                                scheduledDate: formatter.date(from: $0.starts_at) ?? Date(),
                                timeSlot: "",
                                status: mapAppointmentStatus(from: $0.status),
                                declineReason: nil, followUpReason: nil, parentAppointmentId: nil, isFollowUp: false,
                                createdAt: Date(), updatedAt: Date()
                            )
                        }
                    }
                }
            }

        } catch {
            print("[HMSDataStore] Failed to fetch admin analytics data: \(error)")
        }
    }

    @MainActor
    func refreshInventoryData(accessToken: String) async {
        guard !accessToken.isEmpty, let base = SupabaseConfig.url else { return }
        
        var comps = URLComponents(url: base.appendingPathComponent("rest/v1/medications_catalog"), resolvingAgainstBaseURL: false)
        comps?.queryItems = [
            URLQueryItem(name: "select", value: "id,name,generic_name,created_at,price"),
            URLQueryItem(name: "order", value: "name.asc")
        ]
        
        guard let url = comps?.url else { return }
        
        var req = URLRequest(url: url)
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        
        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            
            struct MedicationCatalogRecord: Decodable {
                let id: UUID
                let name: String
                let generic_name: String?
                let created_at: String?
                let price: Int?
            }
            
            let fetched = try JSONDecoder().decode([MedicationCatalogRecord].self, from: data)
            
            self.inventory = fetched.map { rec in
                // Generate a pseudo-random but stable stock quantity based on the UUID so it doesn't jump around on refresh
                let hash = abs(rec.id.uuidString.hashValue)
                let stock = (hash % 450) + 10 // 10 to 460
                let threshold = 50
                
                return InventoryItem(
                    id: rec.id,
                    medicationName: rec.name,
                    stockQuantity: stock,
                    unit: "Tablets",
                    reorderThreshold: threshold,
                    lastRestockedAt: ISO8601DateFormatter().date(from: rec.created_at ?? ""),
                    updatedAt: Date()
                )
            }
            
        } catch {
            print("[HMSDataStore] Failed to fetch medications_catalog data: \(error)")
        }
    }

    func updateLabTestStatusRemote(accessToken: String, labTestId: UUID, status: LabTestStatus) async {
        try? await LabResultService.shared.updateLabTestStatus(
            labTestId: labTestId,
            status: status,
            accessToken: accessToken
        )
    }

    func refreshMedicalHistory(accessToken: String, patientId: UUID) async throws {
        let history = try await LabResultService.shared.fetchMedicalHistory(
            patientId: patientId,
            accessToken: accessToken
        )
        medicalHistory = history
        medicalProfile.linkedMedicalRecordIds = history
            .filter(\.isUploadedDocument)
            .map(\.id)
    }

    // MARK: - Supabase Appointment Sync

    func refreshPatientBookingData(accessToken: String, patientId: UUID) async throws {
        isSyncingAppointments = true
        defer { isSyncingAppointments = false }

        async let fetchedDepartments = supabaseAppointments.fetchDepartments(accessToken: accessToken)
        async let fetchedDoctors = supabaseAppointments.fetchDoctors(accessToken: accessToken)

        let (departments, doctors) = try await (fetchedDepartments, fetchedDoctors)
        self.departments = mergeDepartmentKeywords(existing: self.departments, incoming: departments)
        self.doctors = doctors

        if let fetchedPatient = try await supabaseAppointments.fetchPatients(
            accessToken: accessToken,
            patientIds: [patientId]
        ).first {
            self.currentPatient = fetchedPatient
            self.patients = mergePatients(existing: self.patients, incoming: [fetchedPatient])
        }

        let appointmentRows = try await supabaseAppointments.fetchPatientAppointments(
            accessToken: accessToken,
            patientId: patientId
        )
        let doctorDeptById = Dictionary(uniqueKeysWithValues: doctors.map { ($0.id, $0.departmentId) })

        self.appointments = appointmentRows.map { row in
            HMSAppointment(
                id: row.id,
                patientId: row.patientId,
                doctorId: row.doctorId,
                departmentId: doctorDeptById[row.doctorId] ?? UUID(),
                scheduledDate: row.startsAt,
                timeSlot: slotLabel(from: row.startsAt),
                status: mapAppointmentStatus(from: row.status),
                declineReason: nil,
                followUpReason: row.reason,
                parentAppointmentId: nil,
                isFollowUp: false,
                createdAt: row.createdAt,
                updatedAt: row.updatedAt
            )
        }
    }

    func refreshDoctorAppointmentsData(accessToken: String, doctorId: UUID) async throws {
        isSyncingAppointments = true
        defer { isSyncingAppointments = false }

        async let fetchedDepartments = supabaseAppointments.fetchDepartments(accessToken: accessToken)
        async let fetchedDoctors = supabaseAppointments.fetchDoctors(accessToken: accessToken)
        async let fetchedAppointmentRows = supabaseAppointments.fetchDoctorAppointments(
            accessToken: accessToken,
            doctorId: doctorId
        )

        let (departments, doctors, appointmentRows) = try await (
            fetchedDepartments,
            fetchedDoctors,
            fetchedAppointmentRows
        )

        self.departments = mergeDepartmentKeywords(existing: self.departments, incoming: departments)
        self.doctors = doctors

        let fetchedPatients = try await supabaseAppointments.fetchPatients(
            accessToken: accessToken,
            patientIds: appointmentRows.map(\.patientId)
        )
        self.patients = mergePatients(existing: self.patients, incoming: fetchedPatients)

        let doctorDeptById = Dictionary(uniqueKeysWithValues: doctors.map { ($0.id, $0.departmentId) })
        self.appointments = appointmentRows.map { row in
            HMSAppointment(
                id: row.id,
                patientId: row.patientId,
                doctorId: row.doctorId,
                departmentId: doctorDeptById[row.doctorId] ?? UUID(),
                scheduledDate: row.startsAt,
                timeSlot: slotLabel(from: row.startsAt),
                status: mapAppointmentStatus(from: row.status),
                declineReason: row.status.lowercased() == "declined" ? row.notes : nil,
                followUpReason: row.reason,
                parentAppointmentId: nil,
                isFollowUp: false,
                createdAt: row.createdAt,
                updatedAt: row.updatedAt
            )
        }
    }

    func updateDoctorAppointmentStatus(
        accessToken: String,
        appointmentId: UUID,
        status: AppointmentStatus,
        reason: String? = nil
    ) async throws {
        if status == .cancelled {
            try await supabaseAppointments.cancelAppointment(
                accessToken: accessToken,
                appointmentId: appointmentId,
                reason: reason
            )
            return
        }

        try await supabaseAppointments.updateAppointmentStatus(
            accessToken: accessToken,
            appointmentId: appointmentId,
            status: mapDatabaseStatus(from: status),
            reason: reason
        )
    }

    func requestDoctorAppointmentReschedule(
        accessToken: String,
        appointmentId: UUID,
        doctorName: String,
        reason: String? = nil
    ) async throws {
        try await supabaseAppointments.requestAppointmentReschedule(
            accessToken: accessToken,
            appointmentId: appointmentId,
            doctorName: doctorName,
            reason: reason
        )
    }

    func fetchAvailableSlots(accessToken: String, doctorId: UUID, date: Date) async throws -> [String] {
        try await supabaseAppointments.fetchAvailableTimeSlots(
            accessToken: accessToken,
            doctorId: doctorId,
            on: date
        )
    }

    func bookAppointment(
        accessToken: String,
        patientId: UUID,
        doctorId: UUID,
        departmentId: UUID,
        date: Date,
        timeSlot: String,
        reason: String?,
        notes: String?,
        rescheduleOriginalAppointmentId: UUID?
    ) async throws -> HMSAppointment {
        guard let startsAt = combineDate(date, with: timeSlot) else {
            throw SupabaseAppointmentClientError.invalidResponse
        }
        guard let endsAt = Calendar.current.date(byAdding: .minute, value: 30, to: startsAt) else {
            throw SupabaseAppointmentClientError.invalidResponse
        }

        let inserted = try await supabaseAppointments.bookAppointment(
            accessToken: accessToken,
            doctorId: doctorId,
            startsAt: startsAt,
            endsAt: endsAt,
            reason: reason,
            notes: notes
        )

        if let originalId = rescheduleOriginalAppointmentId {
            try? await supabaseAppointments.updateAppointmentStatus(
                accessToken: accessToken,
                appointmentId: originalId,
                status: "rescheduled",
                reason: "Rescheduled by patient"
            )
        }

        let appointment = HMSAppointment(
            id: inserted.id,
            patientId: inserted.patientId,
            doctorId: inserted.doctorId,
            departmentId: departmentId,
            scheduledDate: inserted.startsAt,
            timeSlot: slotLabel(from: inserted.startsAt),
            status: mapAppointmentStatus(from: inserted.status),
            declineReason: nil,
            followUpReason: inserted.reason,
            parentAppointmentId: rescheduleOriginalAppointmentId,
            isFollowUp: false,
            createdAt: inserted.createdAt,
            updatedAt: inserted.updatedAt
        )

        if let index = appointments.firstIndex(where: { $0.id == appointment.id }) {
            appointments[index] = appointment
        } else {
            appointments.append(appointment)
        }
        appointments.sort { $0.scheduledDate < $1.scheduledDate }
        return appointment
    }

    private func mapAppointmentStatus(from dbStatus: String) -> AppointmentStatus {
        switch dbStatus.lowercased() {
        case "pending": return .confirmed
        case "booked": return .confirmed
        case "completed": return .completed
        case "cancelled": return .cancelled
        case "declined": return .declined
        case "in_progress": return .inProgress
        case "follow_up_pending": return .followUpPending
        case "rescheduled": return .rescheduled
        default: return .confirmed
        }
    }

    private func mapDatabaseStatus(from status: AppointmentStatus) -> String {
        switch status {
        case .pending: return "pending"
        case .confirmed: return "booked"
        case .inProgress: return "in_progress"
        case .completed: return "completed"
        case .declined: return "declined"
        case .cancelled: return "cancelled"
        case .followUpPending: return "follow_up_pending"
        case .rescheduled: return "rescheduled"
        }
    }

    private func slotLabel(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "h:mm a"
        formatter.timeZone = TimeZone(secondsFromGMT: 0) // Slots stored as nominal UTC
        return formatter.string(from: date)
    }

    private func combineDate(_ date: Date, with slot: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "h:mm a"
        formatter.timeZone = TimeZone(secondsFromGMT: 0) // Nominal UTC storage
        guard let slotDate = formatter.date(from: slot) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let dateComponents = calendar.dateComponents([.year, .month, .day], from: date)
        let timeComponents = calendar.dateComponents([.hour, .minute], from: slotDate)
        return calendar.date(from: DateComponents(
            timeZone: TimeZone(secondsFromGMT: 0),
            year: dateComponents.year,
            month: dateComponents.month,
            day: dateComponents.day,
            hour: timeComponents.hour,
            minute: timeComponents.minute
        ))
    }

    private func mergeDepartmentKeywords(existing: [Department], incoming: [Department]) -> [Department] {
        let keywordsByName = Dictionary(uniqueKeysWithValues: existing.map { ($0.name.lowercased(), $0.symptomKeywords) })
        return incoming.map { dept in
            let existingKeywords = keywordsByName[dept.name.lowercased()] ?? dept.symptomKeywords
            return Department(
                id: dept.id,
                name: dept.name,
                description: dept.description,
                departmentType: dept.departmentType,
                isActive: dept.isActive,
                symptomKeywords: existingKeywords,
                createdAt: dept.createdAt,
                updatedAt: dept.updatedAt
            )
        }
    }

    private func mergePatients(existing: [HMSPatient], incoming: [HMSPatient]) -> [HMSPatient] {
        var merged = Dictionary(uniqueKeysWithValues: existing.map { ($0.id, $0) })
        for patient in incoming {
            merged[patient.id] = patient
        }
        return merged.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func mergeLabTests(active: [HMSLabTest], cachedHistory: [HMSLabTest]) -> [HMSLabTest] {
        var merged = Dictionary(uniqueKeysWithValues: cachedHistory.map { ($0.id, $0) })
        for test in active {
            merged[test.id] = test
        }
        return merged.values.sorted { lhs, rhs in
            if lhs.updatedAt != rhs.updatedAt {
                return lhs.updatedAt > rhs.updatedAt
            }
            return lhs.createdAt > rhs.createdAt
        }
    }

    private static func emptyPatient() -> HMSPatient {
        HMSPatient(
            id: UUID(),
            name: "",
            dob: Date.distantPast,
            gender: "",
            bloodType: nil,
            encryptedProfile: nil,
            healthkitConsent: false
        )
    }

    private static func emptyMedicalProfile() -> PatientMedicalProfile {
        let now = Date()
        return PatientMedicalProfile(
            id: UUID(),
            patientId: UUID(),
            bloodType: nil,
            heightCm: nil,
            weightKg: nil,
            allergies: [],
            existingConditions: [],
            diagnoses: [],
            surgicalHistory: [],
            familyHistory: [],
            currentMedications: [],
            immunizations: [],
            latestVitals: nil,
            linkedPrescriptionIds: [],
            linkedLabTestIds: [],
            linkedMedicalRecordIds: [],
            emergencyContactName: nil,
            emergencyContactPhone: nil,
            pendingReviewItems: [],
            dataSourceLog: [],
            versionHistory: [],
            lastUpdatedAt: now,
            createdAt: now
        )
    }

    func resetRuntimeData() {
        currentPatient = Self.emptyPatient()
        patients = []
        appointments = []
        reminders = []
        doctors = []
        nurses = []
        departments = []
        inventory = []
        prescriptions = []
        labTests = []
        labResults = []
        labResultAccessRequests = []
        medicalHistory = []
        medicationOrders = []
        billingRecords = []
        consentGrants = []
        medicalHistoryAccessRequests = []
        adminInstructions = []
        medicalProfile = Self.emptyMedicalProfile()
        isSyncingAppointments = false
    }
}
