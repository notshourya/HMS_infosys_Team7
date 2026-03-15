//
//  MockData.swift
//  HMS
//
//  Hospital Management System — Sample/Mock Data for Development
//

import Foundation

// MARK: - Mock Departments

extension Department {
    static let sampleDepartments: [Department] = [
        Department(id: UUID(), name: "General Medicine", description: "Primary care and internal medicine", departmentType: .medical, isActive: true, symptomKeywords: ["fever", "cold", "cough", "fatigue", "headache", "weakness"], createdAt: Date(), updatedAt: Date()),
        Department(id: UUID(), name: "Cardiology", description: "Heart and cardiovascular system", departmentType: .medical, isActive: true, symptomKeywords: ["chest pain", "palpitations", "shortness of breath", "high blood pressure"], createdAt: Date(), updatedAt: Date()),
        Department(id: UUID(), name: "Orthopedics", description: "Bones, joints, and musculoskeletal system", departmentType: .medical, isActive: true, symptomKeywords: ["joint pain", "back pain", "fracture", "sprain", "swelling"], createdAt: Date(), updatedAt: Date()),
        Department(id: UUID(), name: "Neurology", description: "Brain, spine, and nervous system", departmentType: .medical, isActive: true, symptomKeywords: ["migraine", "dizziness", "numbness", "seizure", "tremor"], createdAt: Date(), updatedAt: Date()),
        Department(id: UUID(), name: "Dermatology", description: "Skin, hair, and nails", departmentType: .medical, isActive: true, symptomKeywords: ["rash", "acne", "itching", "skin irritation", "hair loss"], createdAt: Date(), updatedAt: Date()),
        Department(id: UUID(), name: "Pediatrics", description: "Children's health", departmentType: .medical, isActive: true, symptomKeywords: ["child fever", "growth", "vaccination", "childhood illness"], createdAt: Date(), updatedAt: Date()),
    ]
}

// MARK: - Mock Doctors

extension HMSDoctor {
    static let sampleDoctors: [HMSDoctor] = [
        HMSDoctor(id: UUID(), name: "Sarah Chen", departmentId: Department.sampleDepartments[0].id, designation: "MD, FACP", registrationNumber: "MCI-42857", tags: ["General Medicine", "Internal Medicine"], availabilitySchedule: nil, isActive: true, weeklyMinHours: 40),
        HMSDoctor(id: UUID(), name: "James Wilson", departmentId: Department.sampleDepartments[1].id, designation: "MD, FACC", registrationNumber: "MCI-31492", tags: ["Cardiology", "Interventional"], availabilitySchedule: nil, isActive: true, weeklyMinHours: 40),
        HMSDoctor(id: UUID(), name: "Priya Patel", departmentId: Department.sampleDepartments[2].id, designation: "MBBS, MS Ortho", registrationNumber: "MCI-56381", tags: ["Orthopedics", "Sports Medicine"], availabilitySchedule: nil, isActive: true, weeklyMinHours: 40),
        HMSDoctor(id: UUID(), name: "Michael Brooks", departmentId: Department.sampleDepartments[3].id, designation: "MD, PhD", registrationNumber: "MCI-78264", tags: ["Neurology", "Movement Disorders"], availabilitySchedule: nil, isActive: true, weeklyMinHours: 40),
        HMSDoctor(id: UUID(), name: "Aisha Rahman", departmentId: Department.sampleDepartments[4].id, designation: "MD, FAAD", registrationNumber: "MCI-63019", tags: ["Dermatology", "Cosmetic"], availabilitySchedule: nil, isActive: true, weeklyMinHours: 40),
    ]
}

// MARK: - Mock Nurses

extension HMSNurse {
    static let sampleNurses: [HMSNurse] = [
        HMSNurse(
            id: UUID(),
            name: "Neha Iyer",
            departmentId: Department.sampleDepartments[0].id,
            designation: "Senior Staff Nurse",
            registrationNumber: "NMC-10933",
            shiftSchedule: nil,
            isActive: true
        ),
        HMSNurse(
            id: UUID(),
            name: "Karan Mehta",
            departmentId: Department.sampleDepartments[1].id,
            designation: "Critical Care Nurse",
            registrationNumber: "NMC-11872",
            shiftSchedule: nil,
            isActive: true
        ),
        HMSNurse(
            id: UUID(),
            name: "Anjali Verma",
            departmentId: Department.sampleDepartments[5].id,
            designation: "Pediatric Nurse",
            registrationNumber: "NMC-12741",
            shiftSchedule: nil,
            isActive: true
        ),
    ]
}

// MARK: - Mock Patients

extension HMSPatient {
    static let samplePatient = HMSPatient(
        id: UUID(),
        name: "Alex Johnson",
        dob: Calendar.current.date(byAdding: .year, value: -32, to: Date())!,
        gender: "Male",
        bloodType: "O+",
        encryptedProfile: nil,
        healthkitConsent: true
    )

    static let samplePatients: [HMSPatient] = [
        samplePatient,
        HMSPatient(id: UUID(), name: "Emma Davis", dob: Calendar.current.date(byAdding: .year, value: -28, to: Date())!, gender: "Female", bloodType: "A+", encryptedProfile: nil, healthkitConsent: true),
        HMSPatient(id: UUID(), name: "Raj Sharma", dob: Calendar.current.date(byAdding: .year, value: -45, to: Date())!, gender: "Male", bloodType: "B+", encryptedProfile: nil, healthkitConsent: false),
    ]
}

// MARK: - Mock Appointments

extension HMSAppointment {
    static func generateSampleAppointments() -> [HMSAppointment] {
        let calendar = Calendar.current
        let now = Date()
        let patient = HMSPatient.samplePatient
        let doctors = HMSDoctor.sampleDoctors
        let depts = Department.sampleDepartments

        return [
            HMSAppointment(
                id: UUID(), patientId: patient.id, doctorId: doctors[0].id,
                departmentId: depts[0].id,
                scheduledDate: calendar.date(byAdding: .day, value: 1, to: now)!,
                timeSlot: "10:00 AM", status: .confirmed,
                declineReason: nil, followUpReason: nil, parentAppointmentId: nil,
                isFollowUp: false, createdAt: now, updatedAt: now
            ),
            HMSAppointment(
                id: UUID(), patientId: patient.id, doctorId: doctors[1].id,
                departmentId: depts[1].id,
                scheduledDate: calendar.date(byAdding: .day, value: 3, to: now)!,
                timeSlot: "2:30 PM", status: .pending,
                declineReason: nil, followUpReason: nil, parentAppointmentId: nil,
                isFollowUp: false, createdAt: now, updatedAt: now
            ),
            HMSAppointment(
                id: UUID(), patientId: patient.id, doctorId: doctors[3].id,
                departmentId: depts[3].id,
                scheduledDate: calendar.date(byAdding: .day, value: -2, to: now)!,
                timeSlot: "11:00 AM", status: .completed,
                declineReason: nil, followUpReason: nil, parentAppointmentId: nil,
                isFollowUp: false, createdAt: now, updatedAt: now
            ),
        ]
    }
}

// MARK: - Mock Reminders

extension HMSReminder {
    static func generateSampleReminders() -> [HMSReminder] {
        let now = Date()
        let patient = HMSPatient.samplePatient
        return [
            HMSReminder(
                id: UUID(), patientId: patient.id, prescriptionItemId: nil,
                type: .medication, title: "Amoxicillin 500mg",
                timeOfDay: "08:00", startDate: now,
                endDate: Calendar.current.date(byAdding: .day, value: 14, to: now)!,
                prescribedEndDate: Calendar.current.date(byAdding: .day, value: 14, to: now)!,
                recurrence: "twice_daily", prescribedQuantity: 28,
                purchasedQuantity: 14, isActive: true,
                notificationIds: [], createdAt: now
            ),
            HMSReminder(
                id: UUID(), patientId: patient.id, prescriptionItemId: nil,
                type: .medication, title: "Metformin 850mg",
                timeOfDay: "20:00", startDate: now,
                endDate: Calendar.current.date(byAdding: .day, value: 30, to: now)!,
                prescribedEndDate: Calendar.current.date(byAdding: .day, value: 30, to: now)!,
                recurrence: "daily", prescribedQuantity: 30,
                purchasedQuantity: 30, isActive: true,
                notificationIds: [], createdAt: now
            ),
            HMSReminder(
                id: UUID(), patientId: patient.id, prescriptionItemId: nil,
                type: .custom, title: "Drink 8 glasses of water",
                timeOfDay: "09:00", startDate: now,
                endDate: Calendar.current.date(byAdding: .day, value: 90, to: now)!,
                prescribedEndDate: nil,
                recurrence: "daily", prescribedQuantity: nil,
                purchasedQuantity: 0, isActive: true,
                notificationIds: [], createdAt: now
            ),
            HMSReminder(
                id: UUID(), patientId: patient.id, prescriptionItemId: nil,
                type: .appointment, title: "Cardiology Appointment",
                timeOfDay: "14:30", startDate: Calendar.current.date(byAdding: .day, value: 3, to: now)!,
                endDate: Calendar.current.date(byAdding: .day, value: 3, to: now)!,
                prescribedEndDate: nil,
                recurrence: "once", prescribedQuantity: nil,
                purchasedQuantity: 0, isActive: true,
                notificationIds: [], createdAt: now
            ),
        ]
    }
}

// MARK: - Mock Inventory

extension InventoryItem {
    static let sampleInventory: [InventoryItem] = [
        InventoryItem(id: UUID(), medicationName: "Amoxicillin 500mg", stockQuantity: 450, unit: "capsules", reorderThreshold: 100, lastRestockedAt: Date(), updatedAt: Date()),
        InventoryItem(id: UUID(), medicationName: "Metformin 850mg", stockQuantity: 320, unit: "tablets", reorderThreshold: 80, lastRestockedAt: Date(), updatedAt: Date()),
        InventoryItem(id: UUID(), medicationName: "Lisinopril 10mg", stockQuantity: 25, unit: "tablets", reorderThreshold: 50, lastRestockedAt: Date(), updatedAt: Date()),
        InventoryItem(id: UUID(), medicationName: "Ibuprofen 400mg", stockQuantity: 600, unit: "tablets", reorderThreshold: 150, lastRestockedAt: Date(), updatedAt: Date()),
        InventoryItem(id: UUID(), medicationName: "Omeprazole 20mg", stockQuantity: 180, unit: "capsules", reorderThreshold: 60, lastRestockedAt: Date(), updatedAt: Date()),
    ]
}

// MARK: - Mock Prescriptions

extension HMSPrescription {
    /// Shared prescription IDs so that lab tests, medication orders, and reminders can link to them
    static let mockPrescriptionId1 = UUID()  // v1 (superseded)
    static let mockPrescriptionId2 = UUID()  // v2 of prescription 1 (active)
    static let mockPrescriptionId3 = UUID()  // independent expired prescription

    static func generateSamplePrescriptions() -> [HMSPrescription] {
        let now = Date()
        let patient = HMSPatient.samplePatient
        let doctors = HMSDoctor.sampleDoctors
        let appointments = HMSAppointment.generateSampleAppointments()

        // v1: Original prescription — "Follow up in 2 weeks"
        let structuredData1: [String: Any] = [
            "doctorNotes": "Patient presents with mild upper respiratory infection. Prescribed antibiotics for 14 days. Monitor for improvement after 5 days. Increase fluid intake and rest. Follow up in 2 weeks.",
            "medications": [
                ["name": "Amoxicillin 500mg", "dosage": "500mg", "frequency": "Twice daily", "durationDays": 14, "quantity": 28, "instructions": "Take with food. Complete full course even if symptoms improve."],
                ["name": "Ibuprofen 400mg", "dosage": "400mg", "frequency": "As needed", "durationDays": 7, "quantity": 10, "instructions": "Take for pain/fever. Do not exceed 3 tablets per day."]
            ],
            "labTests": [
                ["name": "Complete Blood Count (CBC)", "type": "lab", "instructions": "Fasting not required"],
                ["name": "HbA1c (Glycated Hemoglobin)", "type": "lab", "instructions": "Fasting for 8 hours"]
            ]
        ]

        // v2: Follow-up amendment — extended course, added new med, adjusted dosage
        let structuredData2: [String: Any] = [
            "doctorNotes": "Follow-up visit. Infection improving but not fully resolved. Extending antibiotic course by 7 days. Adding Cetirizine for persistent congestion. Ibuprofen no longer needed. Follow up in 1 week if symptoms persist.",
            "medications": [
                ["name": "Amoxicillin 500mg", "dosage": "500mg", "frequency": "Twice daily", "durationDays": 21, "quantity": 42, "instructions": "Extended course. Take with food. Complete full course."],
                ["name": "Cetirizine 10mg", "dosage": "10mg", "frequency": "Once daily", "durationDays": 14, "quantity": 14, "instructions": "Take at night for congestion and allergy symptoms."]
            ],
            "labTests": [
                ["name": "Complete Blood Count (CBC)", "type": "lab", "instructions": "Repeat CBC to monitor WBC levels"],
                ["name": "HbA1c (Glycated Hemoglobin)", "type": "lab", "instructions": "Fasting for 8 hours"]
            ]
        ]

        // Independent expired prescription
        let structuredData3: [String: Any] = [
            "doctorNotes": "Routine follow-up for metabolic panel. Blood sugar levels have been elevated. Adjusting Metformin dosage. Continue current diet plan. Lipid panel results pending review.",
            "medications": [
                ["name": "Metformin 850mg", "dosage": "850mg", "frequency": "Daily", "durationDays": 30, "quantity": 30, "instructions": "Take with evening meal. Monitor blood sugar regularly."]
            ],
            "labTests": [
                ["name": "Lipid Panel", "type": "home", "instructions": "Home collection preferred"]
            ]
        ]

        let data1 = (try? JSONSerialization.data(withJSONObject: structuredData1)) ?? Data()
        let data2 = (try? JSONSerialization.data(withJSONObject: structuredData2)) ?? Data()
        let data3 = (try? JSONSerialization.data(withJSONObject: structuredData3)) ?? Data()

        return [
            // v1 — original, now superseded by v2
            HMSPrescription(
                id: mockPrescriptionId1,
                appointmentId: appointments.last?.id ?? UUID(),
                doctorId: doctors[3].id,
                patientId: patient.id,
                version: 1,
                parentPrescriptionId: nil,
                encryptedPdfPath: "/prescriptions/mock_1.pdf",
                encryptedStructuredData: data1,
                encryptedKeys: [:],
                validUntil: Calendar.current.date(byAdding: .day, value: 14, to: now)!,
                status: .superseded,
                createdAt: Calendar.current.date(byAdding: .day, value: -14, to: now)!,
                updatedAt: Calendar.current.date(byAdding: .day, value: -2, to: now)!
            ),
            // v2 — follow-up amendment, active
            HMSPrescription(
                id: mockPrescriptionId2,
                appointmentId: appointments.last?.id ?? UUID(),
                doctorId: doctors[3].id,
                patientId: patient.id,
                version: 2,
                parentPrescriptionId: mockPrescriptionId1,
                encryptedPdfPath: "/prescriptions/mock_2.pdf",
                encryptedStructuredData: data2,
                encryptedKeys: [:],
                validUntil: Calendar.current.date(byAdding: .day, value: 14, to: now)!,
                status: .active,
                createdAt: Calendar.current.date(byAdding: .day, value: -2, to: now)!,
                updatedAt: now
            ),
            // Independent expired prescription (different doctor)
            HMSPrescription(
                id: mockPrescriptionId3,
                appointmentId: UUID(),
                doctorId: doctors[0].id,
                patientId: patient.id,
                version: 1,
                parentPrescriptionId: nil,
                encryptedPdfPath: "/prescriptions/mock_3.pdf",
                encryptedStructuredData: data3,
                encryptedKeys: [:],
                validUntil: Calendar.current.date(byAdding: .day, value: -5, to: now)!,
                status: .expired,
                createdAt: Calendar.current.date(byAdding: .day, value: -35, to: now)!,
                updatedAt: Calendar.current.date(byAdding: .day, value: -5, to: now)!
            ),
        ]
    }
}

// MARK: - Mock Lab Tests

extension HMSLabTest {
    static func generateSampleLabTests() -> [HMSLabTest] {
        let now = Date()
        let patient = HMSPatient.samplePatient
        let doctors = HMSDoctor.sampleDoctors

        return [
            HMSLabTest(
                id: UUID(),
                patientId: patient.id,
                prescriptionId: HMSPrescription.mockPrescriptionId1,
                prescriptionItemId: nil,
                prescribingDoctorId: doctors[3].id,
                testName: "Complete Blood Count (CBC)",
                collectionType: .lab,
                scheduledDate: Calendar.current.date(byAdding: .day, value: 2, to: now)!,
                timeSlot: "9:00 AM",
                homeAddress: nil,
                sendToDoctor: true,
                estimatedTurnaround: "2-3 days",
                status: .booked,
                paymentStatus: .paid,
                createdAt: now,
                updatedAt: now
            ),
            HMSLabTest(
                id: UUID(),
                patientId: patient.id,
                prescriptionId: HMSPrescription.mockPrescriptionId3,
                prescriptionItemId: nil,
                prescribingDoctorId: doctors[1].id,
                testName: "Lipid Panel",
                collectionType: .home,
                scheduledDate: Calendar.current.date(byAdding: .day, value: -5, to: now)!,
                timeSlot: "10:00 AM",
                homeAddress: "42 Oak Avenue, Apt 3B",
                sendToDoctor: true,
                estimatedTurnaround: "1-2 days",
                status: .delivered,
                paymentStatus: .paid,
                createdAt: Calendar.current.date(byAdding: .day, value: -7, to: now)!,
                updatedAt: Calendar.current.date(byAdding: .day, value: -3, to: now)!
            ),
            HMSLabTest(
                id: UUID(),
                patientId: patient.id,
                prescriptionId: HMSPrescription.mockPrescriptionId1,
                prescriptionItemId: nil,
                prescribingDoctorId: doctors[0].id,
                testName: "HbA1c (Glycated Hemoglobin)",
                collectionType: .lab,
                scheduledDate: Calendar.current.date(byAdding: .day, value: -1, to: now)!,
                timeSlot: "11:30 AM",
                homeAddress: nil,
                sendToDoctor: false,
                estimatedTurnaround: "3-5 days",
                status: .processing,
                paymentStatus: .paid,
                createdAt: Calendar.current.date(byAdding: .day, value: -3, to: now)!,
                updatedAt: now
            ),
        ]
    }
}

// MARK: - Mock Medication Orders

extension MedicationOrder {
    static func generateSampleOrders() -> [MedicationOrder] {
        let now = Date()
        let patient = HMSPatient.samplePatient

        return [
            MedicationOrder(
                id: UUID(),
                prescriptionId: HMSPrescription.mockPrescriptionId1,
                patientId: patient.id,
                medicationName: "Amoxicillin 500mg",
                quantityOrdered: 14,
                paymentStatus: .paid,
                orderStatus: .dispensed,
                createdAt: Calendar.current.date(byAdding: .day, value: -2, to: now)!,
                updatedAt: now
            ),
            MedicationOrder(
                id: UUID(),
                prescriptionId: HMSPrescription.mockPrescriptionId3,
                patientId: patient.id,
                medicationName: "Metformin 850mg",
                quantityOrdered: 30,
                paymentStatus: .paid,
                orderStatus: .ready,
                createdAt: Calendar.current.date(byAdding: .day, value: -1, to: now)!,
                updatedAt: now
            ),
            MedicationOrder(
                id: UUID(),
                prescriptionId: HMSPrescription.mockPrescriptionId1,
                patientId: patient.id,
                medicationName: "Ibuprofen 400mg",
                quantityOrdered: 10,
                paymentStatus: .pending,
                orderStatus: .placed,
                createdAt: now,
                updatedAt: now
            ),
        ]
    }
}

// MARK: - Mock Billing Records

extension BillingRecord {
    static func generateSampleBilling() -> [BillingRecord] {
        let now = Date()
        let patient = HMSPatient.samplePatient

        return [
            BillingRecord(
                id: UUID(), patientId: patient.id,
                orderType: .medication, referenceId: UUID(),
                amount: 24.99, paymentMethod: "dummy",
                transactionId: "TXN-\(UUID().uuidString.prefix(8))",
                status: .completed,
                createdAt: Calendar.current.date(byAdding: .day, value: -2, to: now)!,
                updatedAt: now
            ),
            BillingRecord(
                id: UUID(), patientId: patient.id,
                orderType: .labTest, referenceId: UUID(),
                amount: 89.00, paymentMethod: "dummy",
                transactionId: "TXN-\(UUID().uuidString.prefix(8))",
                status: .completed,
                createdAt: Calendar.current.date(byAdding: .day, value: -5, to: now)!,
                updatedAt: Calendar.current.date(byAdding: .day, value: -5, to: now)!
            ),
            BillingRecord(
                id: UUID(), patientId: patient.id,
                orderType: .medication, referenceId: UUID(),
                amount: 15.50, paymentMethod: "dummy",
                transactionId: "TXN-\(UUID().uuidString.prefix(8))",
                status: .pending,
                createdAt: now,
                updatedAt: now
            ),
        ]
    }
}

// MARK: - Mock Consent Grants

extension ConsentGrant {
    static func generateSampleConsents() -> [ConsentGrant] {
        let now = Date()
        let patient = HMSPatient.samplePatient
        let doctors = HMSDoctor.sampleDoctors
        let appointments = HMSAppointment.generateSampleAppointments()

        return [
            // Confirmed — selected sharing (medical history + test results)
            ConsentGrant(
                id: UUID(), patientId: patient.id, doctorId: doctors[0].id,
                appointmentId: appointments[0].id,
                level: .selected,
                scope: [.medicalHistory, .testResults],
                grantedAt: now, revokedAt: nil, isActive: true
            ),
            // Pending — selected sharing (prescriptions only)
            ConsentGrant(
                id: UUID(), patientId: patient.id, doctorId: doctors[1].id,
                appointmentId: appointments[1].id,
                level: .selected,
                scope: [.prescriptions],
                grantedAt: now, revokedAt: nil, isActive: true
            ),
            // Completed — full access
            ConsentGrant(
                id: UUID(), patientId: patient.id, doctorId: doctors[3].id,
                appointmentId: appointments[2].id,
                level: .fullAccess,
                scope: [.medicalHistory, .prescriptions, .testResults],
                grantedAt: now, revokedAt: nil, isActive: true
            ),
        ]
    }
}

// MARK: - Mock Medical Profile

extension PatientMedicalProfile {
    static func sampleProfile() -> PatientMedicalProfile {
        let now = Date()
        let patient = HMSPatient.samplePatient
        let prescriptions = HMSPrescription.generateSamplePrescriptions()
        let labTests = HMSLabTest.generateSampleLabTests()

        return PatientMedicalProfile(
            id: UUID(),
            patientId: patient.id,

            bloodType: patient.bloodType,
            heightCm: 178,
            weightKg: 76.5,

            allergies: [
                Allergy(id: UUID(), name: "Penicillin", severity: .severe, source: .onboarding, addedAt: now),
                Allergy(id: UUID(), name: "Peanuts", severity: .moderate, source: .onboarding, addedAt: now),
                Allergy(id: UUID(), name: "Latex", severity: .mild, source: .manual, addedAt: now),
            ],

            existingConditions: [
                Condition(id: UUID(), name: "Type 2 Diabetes", icd10Code: "E11.9", diagnosedDate: Calendar.current.date(byAdding: .year, value: -3, to: now), source: .onboarding, isCurrent: true),
                Condition(id: UUID(), name: "Hypertension", icd10Code: "I10", diagnosedDate: Calendar.current.date(byAdding: .year, value: -2, to: now), source: .onboarding, isCurrent: true),
            ],

            diagnoses: [
                Diagnosis(id: UUID(), name: "Upper Respiratory Infection", icd10Code: "J06.9", diagnosedDate: Calendar.current.date(byAdding: .day, value: -14, to: now), source: .appointment, confidence: nil, isCurrent: true),
                Diagnosis(id: UUID(), name: "Vitamin D Deficiency", icd10Code: "E55.9", diagnosedDate: Calendar.current.date(byAdding: .month, value: -6, to: now), source: .ocrScan, confidence: 0.85, isCurrent: true),
            ],

            surgicalHistory: [
                SurgicalRecord(id: UUID(), procedure: "Appendectomy", date: Calendar.current.date(byAdding: .year, value: -8, to: now), source: .onboarding),
            ],

            familyHistory: [
                FamilyCondition(id: UUID(), condition: "Heart Disease", relationship: "Father"),
                FamilyCondition(id: UUID(), condition: "Type 2 Diabetes", relationship: "Mother"),
                FamilyCondition(id: UUID(), condition: "Breast Cancer", relationship: "Grandmother"),
            ],

            currentMedications: [
                ProfileMedication(id: UUID(), name: "Metformin", rxNormCode: "6809", dosageValue: 850, dosageUnit: "mg", frequency: "Once daily", route: "oral", source: .prescription, isActive: true, startDate: Calendar.current.date(byAdding: .month, value: -6, to: now), endDate: nil),
                ProfileMedication(id: UUID(), name: "Amoxicillin", rxNormCode: "723", dosageValue: 500, dosageUnit: "mg", frequency: "Twice daily", route: "oral", source: .prescription, isActive: true, startDate: Calendar.current.date(byAdding: .day, value: -14, to: now), endDate: Calendar.current.date(byAdding: .day, value: 7, to: now)),
                ProfileMedication(id: UUID(), name: "Lisinopril", rxNormCode: "29046", dosageValue: 10, dosageUnit: "mg", frequency: "Once daily", route: "oral", source: .manual, isActive: true, startDate: Calendar.current.date(byAdding: .year, value: -2, to: now), endDate: nil),
            ],

            immunizations: [
                Immunization(id: UUID(), name: "COVID-19 (Pfizer, Booster)", date: Calendar.current.date(byAdding: .month, value: -8, to: now), source: .manual),
                Immunization(id: UUID(), name: "Influenza 2024", date: Calendar.current.date(byAdding: .month, value: -3, to: now), source: .manual),
                Immunization(id: UUID(), name: "Tetanus (Td)", date: Calendar.current.date(byAdding: .year, value: -4, to: now), source: .onboarding),
            ],

            latestVitals: VitalsSnapshot(
                heartRate: 72, restingHeartRate: 62,
                bpSystolic: 128, bpDiastolic: 82,
                bloodOxygen: 97.5, bloodGlucose: 112,
                bodyTemperature: 98.4, respiratoryRate: 16,
                hrv: 42, atrialFibBurden: nil,
                weight: 76.5, height: 178,
                bodyFatPct: 22.3, leanBodyMass: 59.4,
                waistCircumference: nil,
                vo2Max: 38.5,
                steps: 4521, sleepHours: 7.2,
                activeEnergy: 320, exerciseMinutes: 28,
                distanceWalkRun: 3.2, flightsClimbed: 4,
                dietaryEnergy: nil,
                timestamp: now
            ),

            linkedPrescriptionIds: prescriptions.map { $0.id },
            linkedLabTestIds: labTests.map { $0.id },
            linkedMedicalRecordIds: [],

            emergencyContactName: "Maria Johnson",
            emergencyContactPhone: "+1-555-0199",

            pendingReviewItems: [
                PendingReviewItem(id: UUID(), fieldType: .medication, extractedValue: "Atorvastatin 20mg", extractedDetail: "Once daily at bedtime", confidence: 0.88, documentDate: "2025-12-15", createdAt: now),
                PendingReviewItem(id: UUID(), fieldType: .diagnosis, extractedValue: "Hyperlipidemia", extractedDetail: nil, confidence: 0.62, documentDate: "2025-12-15", createdAt: now),
            ],

            dataSourceLog: [
                ProfileDataSource(id: UUID(), source: .onboarding, fieldUpdated: "allergies", detail: "Added Penicillin, Peanuts", timestamp: Calendar.current.date(byAdding: .day, value: -30, to: now)!),
                ProfileDataSource(id: UUID(), source: .healthkit, fieldUpdated: "latestVitals", detail: "HealthKit refresh", timestamp: now),
                ProfileDataSource(id: UUID(), source: .prescription, fieldUpdated: "currentMedications", detail: "Added Amoxicillin 500mg", timestamp: Calendar.current.date(byAdding: .day, value: -14, to: now)!),
                ProfileDataSource(id: UUID(), source: .ocrScan, fieldUpdated: "diagnoses", detail: "Extracted Vitamin D Deficiency (85% conf)", timestamp: Calendar.current.date(byAdding: .month, value: -6, to: now)!),
            ],

            versionHistory: [
                FieldVersionEntry(id: UUID(), fieldName: "allergies", previousValue: "[\"Penicillin\",\"Peanuts\"]", newValue: "[\"Penicillin\",\"Peanuts\",\"Latex\"]", source: .manual, changedAt: Calendar.current.date(byAdding: .day, value: -5, to: now)!),
            ],

            lastUpdatedAt: now,
            createdAt: Calendar.current.date(byAdding: .day, value: -30, to: now)!
        )
    }
}
