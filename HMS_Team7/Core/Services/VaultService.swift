//
//  VaultService.swift
//  HMS
//
//  Hospital Management System — SwiftData Encrypted Local Vault
//
//  Manages the on-device encrypted cache of decrypted medical data.
//  Uses NSFileProtectionCompleteUntilFirstUserAuthentication for at-rest encryption.
//  All medical data decrypted from Supabase is stored here for offline access.
//  Purged on logout or consent revocation.
//

import Foundation
import SwiftData
import Combine

// MARK: - Vault Errors

enum VaultError: Error, LocalizedError {
    case containerNotAvailable
    case saveFailed(String)
    case fetchFailed(String)
    case deleteFailed(String)
    case purgeFailed

    var errorDescription: String? {
        switch self {
        case .containerNotAvailable: "Local vault is not available."
        case .saveFailed(let detail): "Failed to save to vault: \(detail)"
        case .fetchFailed(let detail): "Failed to fetch from vault: \(detail)"
        case .deleteFailed(let detail): "Failed to delete from vault: \(detail)"
        case .purgeFailed: "Failed to purge vault data."
        }
    }
}

// MARK: - VaultService

@MainActor
class VaultService: ObservableObject {

    private var modelContainer: ModelContainer?
    private var modelContext: ModelContext?

    @Published private(set) var isVaultReady: Bool = false

    // MARK: - Initialization

    /// Configure the vault with a ModelContainer (called from app entry point)
    func configure(with container: ModelContainer) {
        self.modelContainer = container
        self.modelContext = ModelContext(container)
        self.modelContext?.autosaveEnabled = true
        self.isVaultReady = true
    }

    // MARK: - Prescription Items

    func savePrescriptionItems(_ items: [PrescriptionItem]) throws {
        guard let context = modelContext else { throw VaultError.containerNotAvailable }

        for item in items {
            context.insert(item)
        }

        try saveContext()
    }

    func fetchPrescriptionItems(for prescriptionId: UUID) throws -> [PrescriptionItem] {
        guard let context = modelContext else { throw VaultError.containerNotAvailable }

        let predicate = #Predicate<PrescriptionItem> { item in
            item.prescriptionId == prescriptionId
        }
        let descriptor = FetchDescriptor<PrescriptionItem>(predicate: predicate)

        do {
            return try context.fetch(descriptor)
        } catch {
            throw VaultError.fetchFailed(error.localizedDescription)
        }
    }

    func fetchAllPrescriptionItems() throws -> [PrescriptionItem] {
        guard let context = modelContext else { throw VaultError.containerNotAvailable }

        let descriptor = FetchDescriptor<PrescriptionItem>(
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )

        do {
            return try context.fetch(descriptor)
        } catch {
            throw VaultError.fetchFailed(error.localizedDescription)
        }
    }

    // MARK: - Health Data

    func saveHealthDataEntry(_ entry: HealthDataEntry) throws {
        guard let context = modelContext else { throw VaultError.containerNotAvailable }
        context.insert(entry)
        try saveContext()
    }

    func fetchHealthData(for patientId: UUID, metricType: String? = nil) throws -> [HealthDataEntry] {
        guard let context = modelContext else { throw VaultError.containerNotAvailable }

        let descriptor: FetchDescriptor<HealthDataEntry>

        if let metric = metricType {
            let predicate = #Predicate<HealthDataEntry> { entry in
                entry.patientId == patientId && entry.metricType == metric
            }
            descriptor = FetchDescriptor<HealthDataEntry>(
                predicate: predicate,
                sortBy: [SortDescriptor(\.recordedAt, order: .reverse)]
            )
        } else {
            let predicate = #Predicate<HealthDataEntry> { entry in
                entry.patientId == patientId
            }
            descriptor = FetchDescriptor<HealthDataEntry>(
                predicate: predicate,
                sortBy: [SortDescriptor(\.recordedAt, order: .reverse)]
            )
        }

        do {
            return try context.fetch(descriptor)
        } catch {
            throw VaultError.fetchFailed(error.localizedDescription)
        }
    }

    func fetchLatestHealthData(for patientId: UUID, metricType: String) throws -> HealthDataEntry? {
        let entries = try fetchHealthData(for: patientId, metricType: metricType)
        return entries.first
    }

    // MARK: - AI Summaries

    func saveSummary(_ summary: AISummary) throws {
        guard let context = modelContext else { throw VaultError.containerNotAvailable }
        context.insert(summary)
        try saveContext()
    }

    func fetchSummary(sourceType: String, sourceId: UUID) throws -> AISummary? {
        guard let context = modelContext else { throw VaultError.containerNotAvailable }

        let predicate = #Predicate<AISummary> { summary in
            summary.sourceType == sourceType && summary.sourceId == sourceId
        }
        let descriptor = FetchDescriptor<AISummary>(predicate: predicate)

        do {
            return try context.fetch(descriptor).first
        } catch {
            throw VaultError.fetchFailed(error.localizedDescription)
        }
    }

    func fetchAllSummaries(for sourceType: String) throws -> [AISummary] {
        guard let context = modelContext else { throw VaultError.containerNotAvailable }

        let predicate = #Predicate<AISummary> { summary in
            summary.sourceType == sourceType
        }
        let descriptor = FetchDescriptor<AISummary>(
            predicate: predicate,
            sortBy: [SortDescriptor(\.generatedAt, order: .reverse)]
        )

        do {
            return try context.fetch(descriptor)
        } catch {
            throw VaultError.fetchFailed(error.localizedDescription)
        }
    }

    // MARK: - Progression Insights

    func saveInsight(_ insight: ProgressionInsight) throws {
        guard let context = modelContext else { throw VaultError.containerNotAvailable }
        context.insert(insight)
        try saveContext()
    }

    func fetchInsights(for patientId: UUID, metricType: String? = nil) throws -> [ProgressionInsight] {
        guard let context = modelContext else { throw VaultError.containerNotAvailable }

        let descriptor: FetchDescriptor<ProgressionInsight>

        if let metric = metricType {
            let predicate = #Predicate<ProgressionInsight> { insight in
                insight.patientId == patientId && insight.metricType == metric
            }
            descriptor = FetchDescriptor<ProgressionInsight>(
                predicate: predicate,
                sortBy: [SortDescriptor(\.computedAt, order: .reverse)]
            )
        } else {
            let predicate = #Predicate<ProgressionInsight> { insight in
                insight.patientId == patientId
            }
            descriptor = FetchDescriptor<ProgressionInsight>(
                predicate: predicate,
                sortBy: [SortDescriptor(\.computedAt, order: .reverse)]
            )
        }

        do {
            return try context.fetch(descriptor)
        } catch {
            throw VaultError.fetchFailed(error.localizedDescription)
        }
    }

    func fetchLatestInsight(for patientId: UUID, metricType: String) throws -> ProgressionInsight? {
        let insights = try fetchInsights(for: patientId, metricType: metricType)
        return insights.first
    }

    // MARK: - Purge (Logout / Consent Revocation)

    /// Delete ALL local vault data — called on sign out
    func purgeAll() throws {
        guard let context = modelContext else { throw VaultError.containerNotAvailable }

        do {
            try context.delete(model: PrescriptionItem.self)
            try context.delete(model: HealthDataEntry.self)
            try context.delete(model: AISummary.self)
            try context.delete(model: ProgressionInsight.self)
            try saveContext()
        } catch {
            throw VaultError.purgeFailed
        }
    }

    /// Delete vault data for a specific patient (consent revocation)
    func purgePatientData(patientId: UUID) throws {
        guard let context = modelContext else { throw VaultError.containerNotAvailable }

        // Delete health data
        let healthPredicate = #Predicate<HealthDataEntry> { entry in
            entry.patientId == patientId
        }
        let healthEntries = try context.fetch(FetchDescriptor(predicate: healthPredicate))
        for entry in healthEntries {
            context.delete(entry)
        }

        // Delete progression insights
        let insightPredicate = #Predicate<ProgressionInsight> { insight in
            insight.patientId == patientId
        }
        let insights = try context.fetch(FetchDescriptor(predicate: insightPredicate))
        for insight in insights {
            context.delete(insight)
        }

        try saveContext()
    }

    // MARK: - Private

    private func saveContext() throws {
        guard let context = modelContext else { throw VaultError.containerNotAvailable }

        do {
            try context.save()
        } catch {
            throw VaultError.saveFailed(error.localizedDescription)
        }
    }
}
