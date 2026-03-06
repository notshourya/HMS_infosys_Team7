//
//  SummaryService.swift
//  HMS
//
//  Hospital Management System — Apple Foundation Models Integration
//
//  Generates on-device AI summaries for prescriptions, lab results,
//  and medical records using Apple's FoundationModels framework
//  (LanguageModelSession + @Generable). All processing happens
//  locally on A17 Pro+ / M1+ devices — no medical data leaves the device.
//
//  Graceful fallback: On devices without Foundation Models support,
//  summaries are not generated. The structured UI displays data clearly.
//

import Foundation
import Combine
import SwiftData
import os
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - Summary Type

enum SummaryType: String, Codable {
    case prescription
    case labResult
    case medicalRecord
}

// MARK: - Summary Audience

enum SummaryAudience: String, Codable {
    case patient     // Plain-language, simplified
    case clinical    // Doctor-facing, clinical terminology
}

// MARK: - Generated Summary

struct GeneratedSummary: Identifiable {
    let id: UUID
    let sourceType: SummaryType
    let sourceId: UUID
    let audience: SummaryAudience
    let content: String
    let highlights: [SummaryHighlight]
    let generatedAt: Date
    let isAIGenerated: Bool

    init(
        sourceType: SummaryType,
        sourceId: UUID,
        audience: SummaryAudience,
        content: String,
        highlights: [SummaryHighlight] = [],
        isAIGenerated: Bool = true
    ) {
        self.id = UUID()
        self.sourceType = sourceType
        self.sourceId = sourceId
        self.audience = audience
        self.content = content
        self.highlights = highlights
        self.generatedAt = Date()
        self.isAIGenerated = isAIGenerated
    }
}

// MARK: - Summary Highlight

struct SummaryHighlight: Identifiable {
    let id: UUID
    let label: String
    let value: String
    let status: HighlightStatus

    init(label: String, value: String, status: HighlightStatus = .normal) {
        self.id = UUID()
        self.label = label
        self.value = value
        self.status = status
    }
}

enum HighlightStatus: String, Codable {
    case normal
    case attention
    case critical
}

// MARK: - Generable Output Structs for Foundation Models

#if canImport(FoundationModels)

/// Structured output for prescription summaries generated on-device.
@Generable
struct PrescriptionSummaryOutput {
    @Guide(description: "A clear summary of all prescribed medications, dosages, and instructions. For patient audience use plain language; for clinical audience use medical terminology.")
    var summaryText: String

    @Guide(description: "A short one-sentence takeaway for the patient or clinician.")
    var keyTakeaway: String
}

/// Structured output for lab result summaries generated on-device.
@Generable
struct LabResultSummaryOutput {
    @Guide(description: "A clear summary of the lab results including which values are normal and which need attention. For patient audience use reassuring plain language; for clinical audience use precise medical terminology.")
    var summaryText: String

    @Guide(description: "A short one-sentence clinical impression or patient-friendly takeaway.")
    var keyTakeaway: String
}

#endif

// MARK: - SummaryService

@MainActor
class SummaryService: ObservableObject {

    @Published var isDeviceSupported: Bool = false
    @Published var isGenerating: Bool = false
    @Published var cachedSummaries: [UUID: GeneratedSummary] = [:]

    private let drugInteractionService: DrugInteractionService

    init(drugInteractionService: DrugInteractionService) {
        self.drugInteractionService = drugInteractionService
        checkDeviceSupport()
    }

    // MARK: - Device Capability Check

    /// Check if the device supports Apple Foundation Models (A17 Pro+ / M1+).
    /// Uses SystemLanguageModel availability at runtime.
    private func checkDeviceSupport() {
        #if canImport(FoundationModels)
        let availability = SystemLanguageModel.default.availability
        switch availability {
        case .available:
            isDeviceSupported = true
        default:
            isDeviceSupported = false
        }
        #else
        isDeviceSupported = false
        #endif
    }

    // MARK: - Generate Prescription Summary

    /// Generate a patient-friendly or clinical summary for a prescription.
    func generatePrescriptionSummary(
        prescriptionId: UUID,
        medications: [(name: String, dosage: String, frequency: String, duration: String, instructions: String?)],
        audience: SummaryAudience
    ) async -> GeneratedSummary {
        isGenerating = true
        defer { isGenerating = false }

        // Check drug interactions (deterministic — NOT LLM)
        let medNames = medications.map(\.name)
        let interactionResult = drugInteractionService.checkInteractions(medications: medNames)

        // Build highlights from structured data (always available)
        let highlights = buildPrescriptionHighlights(
            medications: medications,
            interactions: interactionResult
        )

        if isDeviceSupported {
            #if canImport(FoundationModels)
            // Use Foundation Models LanguageModelSession for natural-language summary
            let prompt = buildPrescriptionPrompt(
                medications: medications,
                interactions: interactionResult,
                audience: audience
            )
            do {
                let session = LanguageModelSession()
                let response = try await session.respond(
                    to: prompt,
                    generating: PrescriptionSummaryOutput.self
                )
                let output = response.content
                let content = "\(output.summaryText)\n\n💡 \(output.keyTakeaway)"

                let summary = GeneratedSummary(
                    sourceType: .prescription,
                    sourceId: prescriptionId,
                    audience: audience,
                    content: content,
                    highlights: highlights,
                    isAIGenerated: true
                )
                cachedSummaries[prescriptionId] = summary
                return summary
            } catch {
                // Foundation Models call failed — fall through to structured fallback
                Logger.summary.error("Foundation Models error: \(error.localizedDescription)")
            }
            #endif
        }

        // Fallback: structured summary without AI
        let summary = generateStructuredPrescriptionSummary(
            prescriptionId: prescriptionId,
            medications: medications,
            audience: audience,
            interactions: interactionResult,
            highlights: highlights
        )
        cachedSummaries[prescriptionId] = summary
        return summary
    }

    // MARK: - Generate Lab Result Summary

    /// Generate a summary for a lab result.
    func generateLabResultSummary(
        labTestId: UUID,
        testName: String,
        results: [(parameter: String, value: String, unit: String, referenceRange: String, isAbnormal: Bool)],
        audience: SummaryAudience
    ) async -> GeneratedSummary {
        isGenerating = true
        defer { isGenerating = false }

        let highlights = buildLabHighlights(results: results)

        if isDeviceSupported {
            #if canImport(FoundationModels)
            let prompt = buildLabPrompt(
                testName: testName,
                results: results,
                audience: audience
            )
            do {
                let session = LanguageModelSession()
                let response = try await session.respond(
                    to: prompt,
                    generating: LabResultSummaryOutput.self
                )
                let output = response.content
                let content = "\(output.summaryText)\n\n💡 \(output.keyTakeaway)"

                let summary = GeneratedSummary(
                    sourceType: .labResult,
                    sourceId: labTestId,
                    audience: audience,
                    content: content,
                    highlights: highlights,
                    isAIGenerated: true
                )
                cachedSummaries[labTestId] = summary
                return summary
            } catch {
                Logger.summary.error("Foundation Models error: \(error.localizedDescription)")
            }
            #endif
        }

        // Fallback: structured summary without AI
        let summary = generateStructuredLabSummary(
            labTestId: labTestId,
            testName: testName,
            results: results,
            audience: audience,
            highlights: highlights
        )
        cachedSummaries[labTestId] = summary
        return summary
    }

    // MARK: - Retrieve Cached Summary

    func cachedSummary(for sourceId: UUID) -> GeneratedSummary? {
        cachedSummaries[sourceId]
    }

    // MARK: - Persist to SwiftData

    func persistSummary(_ summary: GeneratedSummary, to context: ModelContext) {
        let aiSummary = AISummary(
            sourceType: summary.sourceType.rawValue,
            sourceId: summary.sourceId,
            patientSummary: summary.audience == .patient ? summary.content : nil,
            clinicalSummary: summary.audience == .clinical ? summary.content : nil
        )
        context.insert(aiSummary)
        try? context.save()
    }

    // MARK: - Prompt Builders

    /// Build a rich prompt for the on-device model to summarize a prescription.
    private func buildPrescriptionPrompt(
        medications: [(name: String, dosage: String, frequency: String, duration: String, instructions: String?)],
        interactions: InteractionCheckResult,
        audience: SummaryAudience
    ) -> String {
        var prompt = ""
        let audienceLabel = audience == .patient
            ? "a patient with no medical background (use plain, reassuring language)"
            : "a clinical professional (use precise medical terminology)"

        prompt += "Summarize the following prescription for \(audienceLabel).\n\n"
        prompt += "Medications:\n"
        for med in medications {
            prompt += "- \(med.name) \(med.dosage), \(med.frequency), for \(med.duration)"
            if let instructions = med.instructions, !instructions.isEmpty {
                prompt += " (\(instructions))"
            }
            prompt += "\n"
        }

        if !interactions.interactions.isEmpty {
            prompt += "\nDrug Interactions Found:\n"
            for interaction in interactions.interactions {
                prompt += "- [\(interaction.severity.rawValue)] \(interaction.drugA) + \(interaction.drugB): \(interaction.clinicalEffect). Recommendation: \(interaction.recommendation)\n"
            }
        }

        prompt += "\nProvide a clear, concise summary. Do not fabricate any medical information beyond what is provided."
        return prompt
    }

    /// Build a rich prompt for the on-device model to summarize lab results.
    private func buildLabPrompt(
        testName: String,
        results: [(parameter: String, value: String, unit: String, referenceRange: String, isAbnormal: Bool)],
        audience: SummaryAudience
    ) -> String {
        var prompt = ""
        let audienceLabel = audience == .patient
            ? "a patient with no medical background (use reassuring, simple language)"
            : "a clinical professional (use precise medical terminology)"

        prompt += "Summarize the following \(testName) lab results for \(audienceLabel).\n\n"
        prompt += "Results:\n"
        for result in results {
            let flag = result.isAbnormal ? " [ABNORMAL]" : " [NORMAL]"
            prompt += "- \(result.parameter): \(result.value) \(result.unit) (Reference: \(result.referenceRange))\(flag)\n"
        }

        let abnormalCount = results.filter(\.isAbnormal).count
        prompt += "\n\(abnormalCount) of \(results.count) parameters are abnormal."
        prompt += "\nProvide a clear summary. Do not fabricate any medical information beyond what is provided."
        return prompt
    }

    // MARK: - Highlight Builders

    private func buildPrescriptionHighlights(
        medications: [(name: String, dosage: String, frequency: String, duration: String, instructions: String?)],
        interactions: InteractionCheckResult
    ) -> [SummaryHighlight] {
        var highlights = medications.map { med in
            SummaryHighlight(
                label: med.name,
                value: "\(med.dosage) — \(med.frequency) for \(med.duration)",
                status: .normal
            )
        }
        for interaction in interactions.interactions {
            highlights.append(SummaryHighlight(
                label: "⚠️ \(interaction.drugA.capitalized) + \(interaction.drugB.capitalized)",
                value: interaction.description,
                status: interaction.severity == .contraindicated || interaction.severity == .major ? .critical : .attention
            ))
        }
        return highlights
    }

    private func buildLabHighlights(
        results: [(parameter: String, value: String, unit: String, referenceRange: String, isAbnormal: Bool)]
    ) -> [SummaryHighlight] {
        results.map { result in
            SummaryHighlight(
                label: result.parameter,
                value: "\(result.value) \(result.unit) (Ref: \(result.referenceRange))",
                status: result.isAbnormal ? .attention : .normal
            )
        }
    }

    // MARK: - Structured Fallbacks (No AI)

    /// Fallback when Foundation Models is not available or the call fails.
    private func generateStructuredPrescriptionSummary(
        prescriptionId: UUID,
        medications: [(name: String, dosage: String, frequency: String, duration: String, instructions: String?)],
        audience: SummaryAudience,
        interactions: InteractionCheckResult,
        highlights: [SummaryHighlight]
    ) -> GeneratedSummary {
        var content = audience == .patient
            ? "Prescribed Medications:\n"
            : "Prescription Details:\n"

        for med in medications {
            content += "• \(med.name) \(med.dosage) — \(med.frequency) for \(med.duration)\n"
            if let instructions = med.instructions, !instructions.isEmpty {
                content += "  Note: \(instructions)\n"
            }
        }

        if !interactions.interactions.isEmpty {
            content += "\nDrug Interactions:\n"
            for interaction in interactions.interactions {
                content += "• [\(interaction.severity.rawValue)] \(interaction.drugA.capitalized) + \(interaction.drugB.capitalized): \(interaction.description)\n"
            }
        }

        return GeneratedSummary(
            sourceType: .prescription,
            sourceId: prescriptionId,
            audience: audience,
            content: content,
            highlights: highlights,
            isAIGenerated: false
        )
    }

    private func generateStructuredLabSummary(
        labTestId: UUID,
        testName: String,
        results: [(parameter: String, value: String, unit: String, referenceRange: String, isAbnormal: Bool)],
        audience: SummaryAudience,
        highlights: [SummaryHighlight]
    ) -> GeneratedSummary {
        var content = "\(testName) Results:\n\n"
        for result in results {
            let flag = result.isAbnormal ? " ⚠️" : " ✅"
            content += "• \(result.parameter): \(result.value) \(result.unit) (Ref: \(result.referenceRange))\(flag)\n"
        }

        let abnormalCount = results.filter(\.isAbnormal).count
        if abnormalCount > 0 {
            content += "\n\(abnormalCount) parameter(s) outside normal range."
        } else {
            content += "\nAll parameters within normal range."
        }

        return GeneratedSummary(
            sourceType: .labResult,
            sourceId: labTestId,
            audience: audience,
            content: content,
            highlights: highlights,
            isAIGenerated: false
        )
    }
}
