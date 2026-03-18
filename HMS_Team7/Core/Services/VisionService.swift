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
import CoreImage
import CoreImage.CIFilterBuiltins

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
        // C: Preprocess image before Vision sees it — boosts accuracy on dark/angled photos
        let processed = preprocessForOCR(image)
        guard let cgImage = processed.cgImage else {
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

                // D: For uncertain blocks use top-3 candidates; pick the one matching
                //    a known medical pattern (dosage unit, dose schedule, drug form)
                let medHints = ["mg", "ml", "mcg", "tab", "cap", "inj", "syp",
                                "-0-", "-1-", "-2-", "bd", "od", "tds", "sos", "prn"]

                for observation in observations {
                    let candidates = observation.topCandidates(3)
                    guard let best: VNRecognizedText = {
                        let first = candidates.first
                        // Only try alternatives for low-confidence blocks
                        if (first?.confidence ?? 1) >= 0.75 || candidates.count == 1 {
                            return first
                        }
                        let lower1 = first?.string.lowercased() ?? ""
                        // If top candidate already matches a medical hint, keep it
                        if medHints.contains(where: { lower1.contains($0) }) { return first }
                        // Otherwise prefer any candidate that matches a hint
                        return candidates.first(where: { c in
                            let l = c.string.lowercased()
                            return medHints.contains(where: { l.contains($0) })
                        }) ?? first
                    }() else { continue }

                    let block = OCRTextBlock(
                        text: best.string,
                        confidence: best.confidence,
                        boundingBox: observation.boundingBox
                    )
                    blocks.append(block)
                    fullTextParts.append(best.string)
                    totalConfidence += best.confidence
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

            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["en-US", "en-GB"]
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
    /// Uses spatial bounding-box grouping to handle table-format prescriptions
    /// (medicine name column / dosage column / duration column) regardless of language.
    func extractMedicalData(from ocrResult: OCRResult) -> ExtractedMedicalData {
        let text = ocrResult.fullText
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        var diagnosis: String?
        var medications: [ExtractedMedication] = []
        var labValues: [ExtractedLabValue] = []
        var doctorName: String?
        var hospitalName: String?
        var dateOfDocument: String?

        // ── Pass 1: metadata from full-text lines ─────────────────────────────

        for line in lines {
            let lower = line.lowercased()

            // Diagnosis — Indian prescriptions use many label styles
            if lower.contains("diagnosis") || lower.contains("dx") || lower.contains("impression")
                || lower.contains("c/o") || lower.contains("complaint") || lower.contains("assessment")
                || lower.contains("provisional") || lower.contains("working dx") {
                let value = extractValueAfterKeyword(line, keywords: [
                    "provisional diagnosis:", "working diagnosis:", "final diagnosis:",
                    "diagnosis:", "dx:", "impression:", "assessment:",
                    "chief complaint:", "complaints:", "c/o:", "c/o",
                    "diagnosis", "dx"
                ])
                if !value.isEmpty && value.count < 150 { diagnosis = value }
            }

            if lower.contains("dr.") || lower.contains("dr ") {
                let drPattern = try? NSRegularExpression(pattern: "(?:Dr\\.?)\\s+([A-Za-z\\s\\.]+)", options: .caseInsensitive)
                if let match = drPattern?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                   let range = Range(match.range(at: 1), in: line) {
                    doctorName = String(line[range]).trimmingCharacters(in: .whitespaces)
                }
            }

            if lower.contains("hospital") || lower.contains("clinic") || lower.contains("medical center") {
                hospitalName = line
            }

            if dateOfDocument == nil {
                let datePattern = try? NSRegularExpression(pattern: "\\d{1,2}[/-]\\d{1,2}[/-]\\d{2,4}", options: [])
                if let match = datePattern?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                   let range = Range(match.range, in: line) {
                    dateOfDocument = String(line[range])
                }
            }

            // Lab values (key: value unit pattern)
            if containsLabValuePattern(lower) {
                if let lab = parseLabValueLine(line) { labValues.append(lab) }
            }
        }

        // ── Pass 2: spatial table extraction using bounding boxes ─────────────
        // Vision returns blocks with Y-coordinates in bottom-up normalized space.
        // Group blocks that share the same horizontal band into "rows", then
        // treat columns left-to-right as: name | dosage/frequency | duration.

        let spatialMeds = extractMedicationsFromTable(blocks: ocrResult.blocks)
        if !spatialMeds.isEmpty {
            medications = spatialMeds
        } else {
            // Fallback: line-by-line parsing for non-table prescriptions
            for line in lines {
                let lower = line.lowercased()
                if containsMedicationPattern(lower) {
                    if let med = parseMedicationLine(line) { medications.append(med) }
                }
            }
        }

        // ── Mark uncertain blocks for review ──────────────────────────────────
        let uncertainBlocks = ocrResult.blocks.filter { $0.isUncertain }
        for block in uncertainBlocks {
            for i in medications.indices {
                if block.text.lowercased().contains(medications[i].name.lowercased().prefix(8)) {
                    medications[i].needsReview = true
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

    // MARK: - Spatial Table Extraction

    /// Groups OCR blocks by Y-band and extracts table rows where the first column
    /// looks like a medicine name. Uses Rx-anchor detection (B) and handles
    /// 3, 4, and 5-column prescription formats (E).
    private func extractMedicationsFromTable(blocks: [OCRTextBlock]) -> [ExtractedMedication] {
        guard blocks.count >= 2 else { return [] }

        // B: Find the "Rx" / "R/" anchor — everything below it is the medication list
        let rxAnchorY = findRxAnchorY(blocks: blocks)
        let inRxSection = rxAnchorY != nil

        // Filter blocks to only those in the medication zone (below Rx in Vision coords = lower Y)
        let candidateBlocks: [OCRTextBlock]
        if let anchorY = rxAnchorY {
            // Vision Y increases upward; "below" the Rx line = midY < anchorY
            // Also skip blocks that are clearly footer (very bottom of page, Y < 0.08)
            candidateBlocks = blocks.filter { $0.boundingBox.midY < anchorY && $0.boundingBox.midY > 0.06 }
        } else {
            candidateBlocks = blocks
        }

        // Sort top-to-bottom (descending Y in Vision's bottom-up space)
        let sorted = candidateBlocks.sorted { $0.boundingBox.midY > $1.boundingBox.midY }

        // Group into rows: blocks whose midY is within tolerance of each other
        let tolerance: CGFloat = 0.030
        var rows: [[OCRTextBlock]] = []

        for block in sorted {
            let mid = block.boundingBox.midY
            if let idx = rows.indices.first(where: {
                let rowMid = rows[$0].map(\.boundingBox.midY).reduce(0, +) / CGFloat(rows[$0].count)
                return abs(rowMid - mid) < tolerance
            }) {
                rows[idx].append(block)
            } else {
                rows.append([block])
            }
        }

        rows = rows.map { $0.sorted { $0.boundingBox.minX < $1.boundingBox.minX } }

        // E: Detect column layout — look at the max block count across rows
        let maxCols = rows.map(\.count).max() ?? 1
        let isFourPlusCol = maxCols >= 4

        var medications: [ExtractedMedication] = []

        for row in rows {
            guard let firstBlock = row.first else { continue }
            let nameRaw = firstBlock.text.trimmingCharacters(in: .whitespaces)

            // B: Use permissive matching inside Rx section to catch brand names
            let isCandidate = inRxSection
                ? looksLikeMedicineNameInRxSection(nameRaw)
                : looksLikeMedicineName(nameRaw)
            guard isCandidate else { continue }

            let name = cleanMedicineName(nameRaw)
            guard !name.isEmpty else { continue }

            var dosage: String?
            var frequency: String?
            var duration: String?
            var instructions: String?

            if isFourPlusCol && row.count >= 4 {
                // E: 4+ column layout: Name | Dosage | Frequency | Duration [| Instructions]
                let c1 = clean(row[1].text)
                let c2 = clean(row[2].text)
                let c3 = clean(row[3].text)
                let c4 = row.count > 4 ? clean(row[4].text) : nil

                dosage      = validCol(c1)
                frequency   = validCol(c2).flatMap { resolveFrequency($0) } ?? resolveFrequency(c2 ?? "")
                duration    = validCol(c3).flatMap { normalizeDuration($0) }
                instructions = c4.flatMap { validCol($0) }
            } else if row.count >= 3 {
                // 3-column: Name | Col2 | Col3
                // Col2 could be dosage OR frequency depending on the prescription format
                let c1 = clean(row[1].text)
                let c2 = clean(row[2].text)

                if let v1 = validCol(c1) {
                    // If c1 matches a dose-schedule / frequency pattern → it IS the frequency
                    if let freq = resolveFrequency(v1), parseDoseSchedule(v1) != nil {
                        frequency = freq
                        // c2 might then be duration
                        if let v2 = validCol(c2) { duration = normalizeDuration(v2) }
                    } else {
                        dosage = v1
                        // c2: check if frequency or duration
                        if let v2 = validCol(c2) {
                            if let freq = resolveFrequency(v2) {
                                frequency = freq
                            } else {
                                duration = normalizeDuration(v2)
                            }
                        }
                        // Also try frequency from within dosage text
                        if frequency == nil { frequency = resolveFrequency(v1) }
                    }
                }
            } else if row.count == 2 {
                let c1 = clean(row[1].text)
                if let v1 = validCol(c1) {
                    dosage    = v1
                    frequency = resolveFrequency(v1)
                }
            }

            // Inline supplements from name column
            if dosage    == nil { dosage    = extractInlineDosage(from: nameRaw) }
            if frequency == nil { frequency = resolveFrequency(nameRaw) }
            if duration  == nil { duration  = extractInlineDuration(from: nameRaw) }
            if instructions == nil { instructions = extractInlineInstructions(from: nameRaw) }

            medications.append(ExtractedMedication(
                name: name,
                dosage: dosage,
                frequency: frequency,
                duration: duration,
                instructions: instructions
            ))
        }

        return medications
    }

    // MARK: - Column helpers

    private func clean(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? nil : t
    }

    private func validCol(_ s: String?) -> String? {
        guard let s, !s.isEmpty, !isGarbageText(s) else { return nil }
        return s
    }

    /// Tries dose-schedule ("1-0-1") first, then standard frequency abbreviations.
    private func resolveFrequency(_ text: String) -> String? {
        parseDoseSchedule(text) ?? extractInlineFrequency(from: text)
    }

    // MARK: - Rx Anchor Detection (B)

    /// Finds the Y-coordinate of the "Rx" line in Vision's bottom-up coordinate space.
    /// All blocks below this Y (lower Y value) belong to the medication list.
    private func findRxAnchorY(blocks: [OCRTextBlock]) -> CGFloat? {
        let rxMarkers = ["rx", "r/", "℞", "medicines prescribed", "prescribed medicine",
                         "drug prescribed", "medication prescribed"]
        for block in blocks.sorted(by: { $0.boundingBox.midY > $1.boundingBox.midY }) {
            let lower = block.text.lowercased().trimmingCharacters(in: .whitespaces)
            if rxMarkers.contains(where: { lower.hasPrefix($0) || lower == $0 }) {
                return block.boundingBox.midY
            }
        }
        return nil
    }

    /// Permissive name check for lines inside the Rx section. Accepts brand names
    /// (e.g. "Crocin", "Augmentin") that don't carry a form prefix or dosage unit.
    private func looksLikeMedicineNameInRxSection(_ text: String) -> Bool {
        guard text.count >= 3, !isGarbageText(text) else { return false }
        let lower = text.lowercased()

        // Skip known footer / header lines
        let skipPrefixes = ["date", "time", "sign", "stamp", "seal", "reg.", "dr.",
                            "m.b", "m.d", "next", "thank", "consult", "patient name",
                            "patient:", "age:", "address", "phone", "tel:", "fee",
                            "total", "rx", "r/", "℞"]
        if skipPrefixes.contains(where: { lower.hasPrefix($0) }) { return false }

        // Skip lines that are clearly labels (end with colon)
        if text.hasSuffix(":") { return false }

        // Skip pure-number / date patterns
        if text.range(of: #"^[\d/\-\.\s:]+$"#, options: .regularExpression) != nil { return false }

        // Accept: starts uppercase (brand name), or passes the strict check
        if text.first?.isUppercase == true { return true }
        return looksLikeMedicineName(text)
    }

    /// True if the text looks like a prescription medicine entry.
    private func looksLikeMedicineName(_ text: String) -> Bool {
        let lower = text.lowercased()
        // Numbered prefix: "1)", "1.", "1 "
        if text.range(of: "^\\d+[.)\\s]", options: .regularExpression) != nil { return true }
        // Form prefix
        let formPrefixes = ["tab", "cap", "inj", "syp", "syrup", "oint", "drop", "gel",
                            "tab.", "cap.", "inj.", "syp.", "tablet", "capsule"]
        if formPrefixes.contains(where: { lower.hasPrefix($0) }) { return true }
        // Contains dosage unit inline
        if lower.range(of: "\\d+\\s*mg|\\d+\\s*ml|\\d+\\s*mcg", options: .regularExpression) != nil { return true }
        return false
    }

    /// Strips numbered list prefix and normalises form abbreviations, keeps the rest.
    private func cleanMedicineName(_ raw: String) -> String {
        var name = raw
        // Strip leading "1) ", "1. ", "1 " etc.
        if let range = name.range(of: "^\\d+[.)\\s]\\s*", options: .regularExpression) {
            name = String(name[range.upperBound...])
        }
        return name.trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Garbage Text Detection

    /// Returns true if the string is likely garbled OCR output — e.g. Vision
    /// attempting to read Bengali/Hindi/other scripts as Latin produces Cyrillic
    /// look-alikes (я, ё, Ю) or random digit clusters with no real meaning.
    private func isGarbageText(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        // High ratio of non-ASCII characters → garbled script
        let nonAscii = text.unicodeScalars.filter { $0.value > 127 }.count
        let ratio = Double(nonAscii) / Double(max(1, text.unicodeScalars.count))
        if ratio > 0.15 { return true }
        // All digits + punctuation with no recognizable unit → garbled numbers
        // e.g. "1501, 1799. 1 36. 19108"
        let stripped = text.filter { !$0.isWhitespace && !$0.isPunctuation }
        let digitCount = stripped.filter { $0.isNumber }.count
        let letterCount = stripped.filter { $0.isLetter }.count
        if digitCount >= 4 && letterCount == 0 { return true }
        return false
    }

    // MARK: - Inline Pattern Helpers (for single-line prescriptions)

    private func extractInlineDosage(from line: String) -> String? {
        let pattern = try? NSRegularExpression(pattern: "(\\d+\\.?\\d*)\\s*(mg|ml|mcg|g|iu)\\b", options: .caseInsensitive)
        guard let match = pattern?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let range = Range(match.range, in: line) else { return nil }
        return String(line[range])
    }

    // A: Parse Indian dose-schedule notation — "1-0-1" / "1.0.1" / "1·0·1"
    //    Digits represent morning-afternoon-night tablet counts.
    //    Returns a human-readable string like "Morning · Night".
    func parseDoseSchedule(_ text: String) -> String? {
        // Match M[sep]A[sep]N where sep is -, ., or ·  and digits can be 0-9
        let pattern = try? NSRegularExpression(
            pattern: #"\b([0-9]+)[\-\.·]([0-9]+)[\-\.·]([0-9]+)\b"#,
            options: []
        )
        guard let match = pattern?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let r1 = Range(match.range(at: 1), in: text),
              let r2 = Range(match.range(at: 2), in: text),
              let r3 = Range(match.range(at: 3), in: text) else { return nil }

        let m = Int(text[r1]) ?? 0
        let a = Int(text[r2]) ?? 0
        let n = Int(text[r3]) ?? 0
        guard m + a + n > 0 else { return nil }

        var parts: [String] = []
        if m > 0 { parts.append(m > 1 ? "Morning ×\(m)" : "Morning") }
        if a > 0 { parts.append(a > 1 ? "Afternoon ×\(a)" : "Afternoon") }
        if n > 0 { parts.append(n > 1 ? "Night ×\(n)" : "Night") }
        return parts.joined(separator: " · ")
    }

    private func extractInlineFrequency(from line: String) -> String? {
        // A: Check dose-schedule pattern first ("1-0-1", "1-1-1", etc.)
        if let schedule = parseDoseSchedule(line) { return schedule }

        // Standard English + Indian abbreviations
        let mappings: [(pattern: String, label: String)] = [
            (#"\bonce\s+daily\b|\b1x\s*daily\b|\bod\b"#,                            "Once daily"),
            (#"\btwice\s+daily\b|\bbid\b|\bbd\b|\b2x\s*daily\b"#,                  "Morning · Night"),
            (#"\bthrice\s+daily\b|\bthree\s+times\s+daily\b|\btid\b|\btds\b"#,     "Morning · Afternoon · Night"),
            (#"\bfour\s+times\s+daily\b|\bqid\b|\bqds\b"#,                         "Morning · Afternoon · Evening · Night"),
            (#"\bat\s+bedtime\b|\bhs\b|\bbedtime\b|\bnight\s+only\b"#,             "At bedtime"),
            (#"\bsos\b|\bprn\b|\bas\s+needed\b"#,                                  "As needed"),
            (#"\bonce\s+a\s+week\b|\bweekly\b"#,                                   "Once weekly"),
        ]

        for mapping in mappings {
            if let regex = try? NSRegularExpression(pattern: mapping.pattern, options: .caseInsensitive),
               regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil {
                return mapping.label
            }
        }

        // "every N hours" → dynamic label
        if let regex = try? NSRegularExpression(pattern: #"\bevery\s+(\d+)\s+hours?\b"#, options: .caseInsensitive),
           let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
           let r = Range(match.range(at: 1), in: line) {
            return "Every \(line[r])h"
        }

        return nil
    }

    private func extractInlineDuration(from line: String) -> String? {
        let pattern = try? NSRegularExpression(pattern: "(?:for\\s+)?(\\d+)\\s*(days?|weeks?|months?)", options: .caseInsensitive)
        guard let match = pattern?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let range = Range(match.range, in: line) else { return nil }
        return String(line[range])
    }

    private func extractInlineInstructions(from line: String) -> String? {
        let patterns = ["before meals", "after meals", "with food", "on empty stomach",
                        "at bedtime", "with water", "as needed", "sos"]
        return patterns.first { line.lowercased().contains($0) }?.capitalized
    }

    /// Normalise a raw duration string that might be in a foreign language.
    /// Tries to extract the number and map the unit word to English.
    private func normalizeDuration(_ raw: String) -> String {
        // Extract leading number
        guard let numMatch = raw.range(of: "\\d+", options: .regularExpression) else { return raw }
        let num = String(raw[numMatch])
        let rest = raw[numMatch.upperBound...].trimmingCharacters(in: .whitespaces)
        // English unit passthrough
        if rest.lowercased().hasPrefix("day") { return "\(num) days" }
        if rest.lowercased().hasPrefix("week") { return "\(num) weeks" }
        if rest.lowercased().hasPrefix("month") { return "\(num) months" }
        // Return raw if unit is foreign (doctor can read it)
        return raw
    }

    // MARK: - Fallback Line-by-Line Helpers

    private func extractValueAfterKeyword(_ line: String, keywords: [String]) -> String {
        for keyword in keywords {
            if let range = line.range(of: keyword, options: .caseInsensitive) {
                return String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            }
        }
        return ""
    }

    private func containsMedicationPattern(_ line: String) -> Bool {
        let keywords = ["mg", "ml", "tablet", "capsule", "daily", "twice", "thrice",
                        "bid", "tid", "qid", "prn", "tab", "cap", "syrup", "injection",
                        "drops", " od", " bd", " tds", " sos"]
        return keywords.contains { line.contains($0) }
    }

    private func containsLabValuePattern(_ line: String) -> Bool {
        let labPatterns = ["mg/dl", "mmol/l", "g/dl", "u/l", "iu/l", "mm/hr", "cells/mcl",
                           "mcg/dl", "ng/ml", "pg/ml", "miu/ml", "meq/l", "mmhg",
                           "hemoglobin", "hba1c", "glucose", "cholesterol", "creatinine",
                           "triglyceride", "platelet", "wbc", "rbc", "esr"]
        return labPatterns.contains { line.contains($0) }
    }

    private func parseMedicationLine(_ line: String) -> ExtractedMedication? {
        var name = line
        let dosage = extractInlineDosage(from: line)
        if let d = dosage, let r = line.range(of: d, options: .caseInsensitive) {
            name = String(line[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
        }
        name = cleanMedicineName(name)
        guard !name.isEmpty else { return nil }
        return ExtractedMedication(
            name: name,
            dosage: dosage,
            frequency: extractInlineFrequency(from: line),
            duration: extractInlineDuration(from: line),
            instructions: extractInlineInstructions(from: line)
        )
    }

    private func parseLabValueLine(_ line: String) -> ExtractedLabValue? {
        let valuePattern = try? NSRegularExpression(
            pattern: "(\\d+\\.?\\d*)\\s*(mg/dL|mmol/L|g/dL|U/L|IU/L|mm/hr|cells/mcL|mcg/dL|ng/mL|pg/mL|mIU/mL|mEq/L|mmHg|%)",
            options: .caseInsensitive)
        guard let match = valuePattern?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) else { return nil }
        var value = ""; var unit = ""
        if let r = Range(match.range(at: 1), in: line) { value = String(line[r]) }
        if let r = Range(match.range(at: 2), in: line) { unit = String(line[r]) }
        guard let fullRange = Range(match.range, in: line) else { return nil }
        var testName = String(line[..<fullRange.lowerBound])
            .trimmingCharacters(in: .whitespaces)
            .trimmingCharacters(in: CharacterSet(charactersIn: ":,-"))
            .trimmingCharacters(in: .whitespaces)
        guard !testName.isEmpty else { return nil }
        testName = testName.prefix(1).uppercased() + testName.dropFirst()
        var referenceRange: String?
        let refPattern = try? NSRegularExpression(pattern: "\\(([^)]+)\\)", options: [])
        if let m = refPattern?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
           let r = Range(m.range(at: 1), in: line) { referenceRange = String(line[r]) }
        return ExtractedLabValue(testName: testName, value: value, unit: unit, referenceRange: referenceRange)
    }

    // MARK: - Image Preprocessing (C)

    /// Converts image to grayscale, boosts contrast, and sharpens edges before Vision
    /// processes it. Makes a significant difference for photocopied pads, yellow-lit
    /// photos, and dark or washed-out prescriptions.
    private func preprocessForOCR(_ image: UIImage) -> UIImage {
        guard let ciImage = CIImage(image: image) else { return image }
        let context = CIContext(options: [.useSoftwareRenderer: false])

        // 1. Grayscale + contrast boost + slight brightness lift
        let enhanced = ciImage.applyingFilter("CIColorControls", parameters: [
            kCIInputSaturationKey:  0.0,   // grayscale
            kCIInputContrastKey:    1.18,  // punch up dark ink on white pad
            kCIInputBrightnessKey:  0.04,  // lift shadows slightly
        ])

        // 2. Unsharp mask — sharpens printed characters without amplifying noise
        // CIUnsharpMask only accepts inputRadius and inputIntensity (no inputThreshold)
        let sharpened = enhanced.applyingFilter("CIUnsharpMask", parameters: [
            "inputRadius":    2.2,
            "inputIntensity": 0.55,
        ])

        guard let cgOutput = context.createCGImage(sharpened, from: sharpened.extent) else {
            return image
        }
        return UIImage(cgImage: cgOutput, scale: image.scale, orientation: image.imageOrientation)
    }

    // MARK: - Reset

    func reset() {
        lastResult = nil
        lastExtraction = nil
        error = nil
        isProcessing = false
    }
}
