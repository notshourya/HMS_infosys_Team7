//
//  LocalModels.swift
//  HMS
//
//  Hospital Management System — SwiftData Local-Only Models
//

import Foundation
import SwiftData

// MARK: - Prescription Item (Local Only)

@Model
final class PrescriptionItem {
    var id: UUID
    var prescriptionId: UUID
    var itemType: String
    var medicationName: String?
    var dosage: String?
    var frequency: String?
    var frequencyPerDay: Int?
    var durationDays: Int?
    var totalQuantity: Int?
    var specialInstructions: String?
    var testName: String?
    var createdAt: Date

    init(
        id: UUID = UUID(),
        prescriptionId: UUID,
        itemType: String,
        medicationName: String? = nil,
        dosage: String? = nil,
        frequency: String? = nil,
        frequencyPerDay: Int? = nil,
        durationDays: Int? = nil,
        specialInstructions: String? = nil,
        testName: String? = nil
    ) {
        self.id = id
        self.prescriptionId = prescriptionId
        self.itemType = itemType
        self.medicationName = medicationName
        self.dosage = dosage
        self.frequency = frequency
        self.frequencyPerDay = frequencyPerDay
        self.durationDays = durationDays
        self.totalQuantity = (frequencyPerDay ?? 0) * (durationDays ?? 0)
        self.specialInstructions = specialInstructions
        self.testName = testName
        self.createdAt = Date()
    }
}

// MARK: - Health Data Entry (Local Only)

@Model
final class HealthDataEntry {
    var id: UUID
    var patientId: UUID
    var metricType: String
    var value: Data
    var recordedAt: Date
    var source: String

    init(
        id: UUID = UUID(),
        patientId: UUID,
        metricType: String,
        value: Data,
        recordedAt: Date,
        source: String
    ) {
        self.id = id
        self.patientId = patientId
        self.metricType = metricType
        self.value = value
        self.recordedAt = recordedAt
        self.source = source
    }
}

// MARK: - AI Summary (Local Only)

@Model
final class AISummary {
    var id: UUID
    var sourceType: String
    var sourceId: UUID
    var patientSummary: String?
    var clinicalSummary: String?
    var generatedAt: Date

    init(
        id: UUID = UUID(),
        sourceType: String,
        sourceId: UUID,
        patientSummary: String? = nil,
        clinicalSummary: String? = nil
    ) {
        self.id = id
        self.sourceType = sourceType
        self.sourceId = sourceId
        self.patientSummary = patientSummary
        self.clinicalSummary = clinicalSummary
        self.generatedAt = Date()
    }
}

// MARK: - Symptom Chat History (Local Only)

@Model
final class SymptomChatSession {
    var id: UUID
    var patientId: UUID
    var title: String
    var summary: String
    var suggestedDepartments: String
    var createdAt: Date

    init(
        id: UUID = UUID(),
        patientId: UUID,
        title: String,
        summary: String,
        suggestedDepartments: String = ""
    ) {
        self.id = id
        self.patientId = patientId
        self.title = title
        self.summary = summary
        self.suggestedDepartments = suggestedDepartments
        self.createdAt = Date()
    }
}

// MARK: - Progression Insight (Local Only)

@Model
final class ProgressionInsight {
    var id: UUID
    var patientId: UUID
    var metricType: String
    var trend: String
    var dataPoints: Data
    var computedAt: Date

    init(
        id: UUID = UUID(),
        patientId: UUID,
        metricType: String,
        trend: String,
        dataPoints: Data
    ) {
        self.id = id
        self.patientId = patientId
        self.metricType = metricType
        self.trend = trend
        self.dataPoints = dataPoints
        self.computedAt = Date()
    }
}
