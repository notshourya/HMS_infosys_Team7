//
//  VisionService.swift
//  HMS
//
//  Hospital Management System — Vision Framework OCR Service
//
//  On-device OCR processing using Apple Vision framework:
//  - Text recognition from camera / photo images
//  - Confidence scoring per text block
//  - Structured extraction for medical documents
//  - All processing is on-device, in-memory — no cloud API calls
//

import SwiftUI
import Vision
import UIKit
import Combine

// MARK: - OCR Result

struct OCRResult: Identifiable, Sendable {
    let id = UUID()
    let fullText: String
    let blocks: [OCRTextBlock]
    let overallConfidence: Double
    let processedAt: Date

    var isHighConfidence: Bool { overallConfidence >= 0.85 }
    var isMediumConfidence: Bool { overallConfidence >= 0.6 && overallConfidence < 0.85 }
    var isLowConfidence: Bool { overallConfidence < 0.6 }
}

struct OCRTextBlock: Identifiable, Sendable {
    let id = UUID()
    let text: String
    let confidence: Float
    let boundingBox: CGRect  // Normalized 0-1 coordinates

    var isUncertain: Bool { confidence < 0.7 }
}

// MARK: - Structured Medical Data Extraction

struct ExtractedMedicalData: Identifiable, Sendable {
    let id = UUID()
    var diagnosis: String?
    var medications: [ExtractedMedication]
    var labValues: [ExtractedLabValue]
    var doctorName: String?
    var hospitalName: String?
    var dateOfDocument: String?
    var rawText: String
    var confidence: Double

    var isEmpty: Bool {
        diagnosis == nil && medications.isEmpty && labValues.isEmpty && doctorName == nil
    }
}

struct ExtractedMedication: Identifiable, Sendable {
    let id = UUID()
    var name: String
    var dosage: String?
    var frequency: String?
    var duration: String?
    var instructions: String?
    var needsReview: Bool = false
}

struct ExtractedLabValue: Identifiable, Sendable {
    let id = UUID()
    var testName: String
    var value: String
    var unit: String?
    var referenceRange: String?
    var needsReview: Bool = false
}

// MARK: - Vision Service

@MainActor
class VisionService: ObservableObject {

    // MARK: - Published State

    @Published var isProcessing: Bool = false
    @Published var lastResult: OCRResult?
    @Published var lastExtraction: ExtractedMedicalData?
    @Published var error: String?

    // MARK: - OCR Processing

    /// Perform OCR on a UIImage. Returns recognized text with confidence scores.
    /// All processing is on-device via Apple Vision — no data leaves the device.
    func performOCR(on image: UIImage) async -> OCRResult? {
        guard let cgImage = image.cgImage else {
            error = "Failed to process image."
            return nil
        }

        isProcessing = true
        error = nil

        defer { isProcessing = false }

        return await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { [weak self] request, requestError in
                if let requestError {
                    Task { @MainActor in
                        self?.error = requestError.localizedDescription
                    }
                    continuation.resume(returning: nil)
                    return
                }

                guard let observations = request.results as? [VNRecognizedTextObservation] else {
                    continuation.resume(returning: nil)
                    return
                }

                var blocks: [OCRTextBlock] = []
                var fullTextParts: [String] = []
                var totalConfidence: Float = 0

                for observation in observations {
                    if let topCandidate = observation.topCandidates(1).first {
                        let block = OCRTextBlock(
                            text: topCandidate.string,
                            confidence: topCandidate.confidence,
                            boundingBox: observation.boundingBox
                        )
                        blocks.append(block)
                        fullTextParts.append(topCandidate.string)
                        totalConfidence += topCandidate.confidence
                    }
                }

                let avgConfidence = blocks.isEmpty ? 0 : Double(totalConfidence) / Double(blocks.count)

                let result = OCRResult(
                    fullText: fullTextParts.joined(separator: "\n"),
                    blocks: blocks,
                    overallConfidence: avgConfidence,
                    processedAt: Date()
                )

                continuation.resume(returning: result)
            }

            // Configure for medical document recognition
            request.recognitionLevel = .accurate  // Use accurate mode for medical docs
            request.recognitionLanguages = ["en-US"]
            request.usesLanguageCorrection = true

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                Task { @MainActor [weak self] in
                    self?.error = error.localizedDescription
                }
                continuation.resume(returning: nil)
            }
        }
    }

    // MARK: - Structured Medical Extraction

    /// Parse OCR text into structured medical data.
    /// Uses rule-based extraction — no external AI.
    func extractMedicalData(from ocrResult: OCRResult) -> ExtractedMedicalData {
        let text = ocrResult.fullText
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }

        var diagnosis: String?
        var medications: [ExtractedMedication] = []
        var labValues: [ExtractedLabValue] = []
        var doctorName: String?
        var hospitalName: String?
        var dateOfDocument: String?

        for (index, line) in lines.enumerated() {
            let lower = line.lowercased()

            // Extract diagnosis
            if lower.contains("diagnosis") || lower.contains("dx:") || lower.contains("impression:") {
                let value = extractValueAfterKeyword(line, keywords: ["diagnosis:", "dx:", "impression:", "diagnosis"])
                if !value.isEmpty { diagnosis = value }
            }

            // Extract doctor name
            if lower.contains("dr.") || lower.contains("dr ") || lower.contains("doctor") {
                let drPattern = try? NSRegularExpression(pattern: "(?:Dr\\.?|Doctor)\\s+([A-Za-z\\s]+)", options: .caseInsensitive)
                if let match = drPattern?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) {
                    if let range = Range(match.range(at: 1), in: line) {
                        doctorName = String(line[range]).trimmingCharacters(in: .whitespaces)
                    }
                }
            }

            // Extract hospital name
            if lower.contains("hospital") || lower.contains("clinic") || lower.contains("medical center") || lower.contains("healthcare") {
                hospitalName = line
            }

            // Extract dates
            if dateOfDocument == nil {
                let datePattern = try? NSRegularExpression(pattern: "\\d{1,2}[/-]\\d{1,2}[/-]\\d{2,4}", options: [])
                if let match = datePattern?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) {
                    if let range = Range(match.range, in: line) {
                        dateOfDocument = String(line[range])
                    }
                }
            }

            // Extract medications (heuristic: lines with dosage patterns)
            if containsMedicationPattern(lower) {
                if let med = parseMedicationLine(line) { medications.append(med) }
            }

            // Extract lab values (heuristic: lines with numeric values + units)
            if containsLabValuePattern(lower) && index > 0 {
                if let lab = parseLabValueLine(line) { labValues.append(lab) }
            }
        }

        // Mark low confidence fields for review
        let uncertainBlocks = ocrResult.blocks.filter { $0.isUncertain }
        for block in uncertainBlocks {
            // Mark any extracted medication or lab value that came from uncertain OCR
            for i in medications.indices {
                if block.text.lowercased().contains(medications[i].name.lowercased()) {
                    medications[i].needsReview = true
                }
            }
            for i in labValues.indices {
                if block.text.lowercased().contains(labValues[i].testName.lowercased()) {
                    labValues[i].needsReview = true
                }
            }
        }

        let extraction = ExtractedMedicalData(
            diagnosis: diagnosis,
            medications: medications,
            labValues: labValues,
            doctorName: doctorName,
            hospitalName: hospitalName,
            dateOfDocument: dateOfDocument,
            rawText: text,
            confidence: ocrResult.overallConfidence
        )

        self.lastResult = ocrResult
        self.lastExtraction = extraction

        return extraction
    }

    // MARK: - Private Parsing Helpers

    private func extractValueAfterKeyword(_ line: String, keywords: [String]) -> String {
        for keyword in keywords {
            if let range = line.range(of: keyword, options: .caseInsensitive) {
                return String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            }
        }
        return ""
    }

    private func containsMedicationPattern(_ line: String) -> Bool {
        let medicationKeywords = ["mg", "ml", "tablet", "capsule", "daily", "twice", "thrice", "bid", "tid", "qid", "prn",
                                   "once daily", "before meals", "after meals", "with food", "at bedtime",
                                   "tab", "cap", "syrup", "injection", "drops"]
        return medicationKeywords.contains { line.contains($0) }
    }

    private func containsLabValuePattern(_ line: String) -> Bool {
        let labPatterns = ["mg/dl", "mmol/l", "g/dl", "u/l", "iu/l", "mm/hr", "cells/mcl",
                           "mcg/dl", "ng/ml", "pg/ml", "miu/ml", "meq/l", "mmhg",
                           "hemoglobin", "hba1c", "glucose", "cholesterol", "creatinine",
                           "triglyceride", "platelet", "wbc", "rbc", "esr"]
        return labPatterns.contains { line.contains($0) }
    }

    private func parseMedicationLine(_ line: String) -> ExtractedMedication? {
        // Try to extract: "Medication Name Dosage Frequency Duration"
        // e.g., "Amoxicillin 500mg twice daily for 14 days"

        // Extract dosage (e.g., "500mg", "10ml")
        let dosagePattern = try? NSRegularExpression(pattern: "(\\d+\\.?\\d*)\\s*(mg|ml|mcg|g|iu)", options: .caseInsensitive)
        var dosage: String?
        if let match = dosagePattern?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) {
            if let range = Range(match.range, in: line) {
                dosage = String(line[range])
            }
        }

        // Extract frequency
        let frequencyPatterns = ["once daily", "twice daily", "thrice daily", "three times daily",
                                  "four times daily", "bid", "tid", "qid", "prn", "at bedtime",
                                  "every \\d+ hours", "once a day", "twice a day"]
        var frequency: String?
        for pattern in frequencyPatterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
               let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
               let range = Range(match.range, in: line) {
                frequency = String(line[range])
                break
            }
        }

        // Extract duration (e.g., "for 14 days", "7 days")
        var duration: String?
        let durationPattern = try? NSRegularExpression(pattern: "(?:for\\s+)?(\\d+)\\s*(days?|weeks?|months?)", options: .caseInsensitive)
        if let match = durationPattern?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
           let range = Range(match.range, in: line) {
            duration = String(line[range])
        }

        // Extract instructions
        let instructionPatterns = ["before meals", "after meals", "with food", "on empty stomach",
                                    "at bedtime", "with water", "as needed"]
        var instructions: String?
        for pattern in instructionPatterns {
            if line.lowercased().contains(pattern) {
                instructions = pattern.capitalized
                break
            }
        }

        // Medication name: text before the first dosage/number
        var name = line
        if let dosageRange = dosage.flatMap({ line.range(of: $0, options: .caseInsensitive) }) {
            name = String(line[..<dosageRange.lowerBound]).trimmingCharacters(in: .whitespaces)
        }

        // Clean up common prefixes
        let prefixes = ["tab", "cap", "inj", "syp"]
        for prefix in prefixes {
            if name.lowercased().hasPrefix(prefix + " ") || name.lowercased().hasPrefix(prefix + ". ") {
                name = String(name.dropFirst(prefix.count + 1)).trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
            }
        }

        guard !name.isEmpty else { return nil }

        return ExtractedMedication(
            name: name,
            dosage: dosage,
            frequency: frequency,
            duration: duration,
            instructions: instructions
        )
    }

    private func parseLabValueLine(_ line: String) -> ExtractedLabValue? {
        // Try to extract: "Test Name: Value Unit (Reference Range)"
        // e.g., "Hemoglobin: 13.5 g/dL (12.0 - 16.0)"

        // Extract numeric value with unit
        let valuePattern = try? NSRegularExpression(pattern: "(\\d+\\.?\\d*)\\s*(mg/dL|mmol/L|g/dL|U/L|IU/L|mm/hr|cells/mcL|mcg/dL|ng/mL|pg/mL|mIU/mL|mEq/L|mmHg|%)", options: .caseInsensitive)

        guard let match = valuePattern?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) else {
            return nil
        }

        var value = ""
        var unit = ""
        if let valueRange = Range(match.range(at: 1), in: line) {
            value = String(line[valueRange])
        }
        if let unitRange = Range(match.range(at: 2), in: line) {
            unit = String(line[unitRange])
        }

        // Extract reference range
        var referenceRange: String?
        let refPattern = try? NSRegularExpression(pattern: "\\(([^)]+)\\)", options: [])
        if let refMatch = refPattern?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
           let range = Range(refMatch.range(at: 1), in: line) {
            referenceRange = String(line[range])
        }

        // Test name: text before the value
        guard let fullMatchRange = Range(match.range, in: line) else { return nil }
        var testName = String(line[..<fullMatchRange.lowerBound])
            .trimmingCharacters(in: .whitespaces)
            .trimmingCharacters(in: CharacterSet(charactersIn: ":,-"))
            .trimmingCharacters(in: .whitespaces)

        guard !testName.isEmpty else { return nil }

        // Capitalize test name
        testName = testName.prefix(1).uppercased() + testName.dropFirst()

        return ExtractedLabValue(
            testName: testName,
            value: value,
            unit: unit,
            referenceRange: referenceRange
        )
    }

    // MARK: - Reset

    func reset() {
        lastResult = nil
        lastExtraction = nil
        error = nil
        isProcessing = false
    }
}
