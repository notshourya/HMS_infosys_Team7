//
//  GeminiExtractionService.swift
//  HMS
//
//  Hospital Management System — Gemini Vision Prescription Extraction
//
//  Sends the prescription image directly to Gemini 2.0 Flash (multimodal).
//  Gemini reads the image visually — no intermediate OCR step — which handles
//  mixed handwriting, Indian prescription formats, and column layouts better
//  than text-only approaches.
//
//  Requires GEMINI_API_KEY in LocalSecrets.xcconfig (Google AI Studio).
//  If absent or the call fails, callers fall back to Vision OCR + rule-based.
//

import Foundation
import UIKit

// MARK: - Output Types

struct AILabTest: Sendable {
    var name: String
    var instructions: String?
}

/// Extracted lab result parameter — values and units only; flags are computed locally.
struct AILabParameter: Sendable {
    var name: String
    var value: String?
    var unit: String?
    var referenceRange: String?
}

/// Richer result returned when extracting from multiple pages — merges parameters
/// and carries any header metadata extracted alongside them.
struct AILabExtractionResult: Sendable {
    var parameters: [AILabParameter]
    var labName: String?
    var labNumber: String?
    var reportedBy: String?
    var verifiedBy: String?
    var pathologist: String?
    var department: String?
}

struct AIExtractedData: Sendable {
    var diagnosis: String?
    var doctorName: String?
    var medications: [ExtractedMedication]
    var labTests: [AILabTest]
}

// MARK: - Service

actor GeminiExtractionService {

    static let shared = GeminiExtractionService()
    private init() {}

    // Persisted across sessions — avoids ListModels round-trip on every launch
    private static let modelCacheKey = "gemini.resolved_model"
    private var resolvedModel: String? = UserDefaults.standard.string(forKey: modelCacheKey)

    // MARK: - Main extraction call

    /// Sends the prescription image directly to the best available Gemini Flash
    /// model (auto-discovered). Throws `GeminiError.notConfigured` when the API
    /// key is absent.
    func extract(from image: UIImage) async throws -> AIExtractedData {
        let apiKey = SupabaseConfig.geminiApiKey
        print("[Gemini] API key present: \(!apiKey.isEmpty), length: \(apiKey.count)")
        guard !apiKey.isEmpty else {
            print("[Gemini] Not configured — key is empty")
            throw GeminiError.notConfigured
        }

        // Resolve the model once; reuse on subsequent calls
        let model = try await resolveModel(apiKey: apiKey)
        print("[Gemini] Using model: \(model)")

        guard let imageData = compressedJPEG(image),
              !imageData.isEmpty else { throw GeminiError.imageConversionFailed }

        let base64Image = imageData.base64EncodedString()

        let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent?key=\(apiKey)")!

        let body: [String: Any] = [
            "contents": [
                [
                    "parts": [
                        [
                            "inline_data": [
                                "mime_type": "image/jpeg",
                                "data": base64Image
                            ]
                        ],
                        [
                            "text": extractionPrompt
                        ]
                    ]
                ]
            ],
            "generationConfig": [
                "responseMimeType": "application/json",
                "responseSchema": responseSchema,
                "temperature": 0.1
            ]
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.timeoutInterval = 30

        // Use a fresh ephemeral session to avoid stale HTTP/2 connection reuse (-1005 / EMSGSIZE)
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200 else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            if let body = String(data: data, encoding: .utf8) {
                print("[Gemini] HTTP \(code): \(body.prefix(300))")
            }
            // 404 = model deprecated/unavailable — clear cache so next call re-discovers
            if code == 404 { clearModelCache() }
            throw GeminiError.apiError(statusCode: code)
        }

        return try parseResponse(data)
    }

    // MARK: - Model discovery

    /// Queries the ListModels endpoint and returns the best available flash model
    /// that supports generateContent. Result is cached so only one discovery call
    /// is made per app session.
    private func resolveModel(apiKey: String) async throws -> String {
        if let cached = resolvedModel { return cached }

        // Preference order — newest first
        let preferred = [
            "gemini-3.0-flash", "gemini-2.5-flash", "gemini-2.0-flash-exp",
            "gemini-2.0-flash-lite", "gemini-1.5-flash-8b"
        ]

        let listURL = URL(string: "https://generativelanguage.googleapis.com/v1beta/models?key=\(apiKey)")!
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        guard let (data, _) = try? await session.data(from: listURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = json["models"] as? [[String: Any]] else {
            // Can't list models — fall back to a known good default
            resolvedModel = "gemini-2.0-flash-lite"
            return resolvedModel!
        }

        // Collect model short names that support generateContent
        let available: Set<String> = Set(models.compactMap { m -> String? in
            guard let name = m["name"] as? String else { return nil }
            let methods = m["supportedGenerationMethods"] as? [String] ?? []
            guard methods.contains("generateContent") else { return nil }
            // name is "models/gemini-x.y-flash-..." → extract the short ID
            return name.hasPrefix("models/") ? String(name.dropFirst(7)) : name
        })

        print("[Gemini] Available flash models: \(available.filter { $0.contains("flash") }.sorted())")

        let picked = preferred.first { available.contains($0) }
            ?? available.filter { $0.contains("flash") }.sorted().last
            ?? "gemini-2.0-flash-lite"

        resolvedModel = picked
        UserDefaults.standard.set(picked, forKey: Self.modelCacheKey)
        return picked
    }

    /// Clears the cached model — called automatically on 404 so the next extract()
    /// triggers fresh discovery instead of retrying a stale model name.
    func clearModelCache() {
        resolvedModel = nil
        UserDefaults.standard.removeObject(forKey: Self.modelCacheKey)
    }

    // MARK: - Image compression

    /// Resize to max 1536px and encode as JPEG — good quality for text OCR
    /// while keeping the payload under Gemini's inline limit.
    private func compressedJPEG(_ image: UIImage) -> Data? {
        // 768px is plenty for text recognition — keeps payload ~40-80KB in base64
        let maxDimension: CGFloat = 768
        let size = image.size
        let scale = min(maxDimension / size.width, maxDimension / size.height, 1.0)
        let targetSize = CGSize(width: size.width * scale, height: size.height * scale)

        let renderer = UIGraphicsImageRenderer(size: targetSize)
        let resized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        return resized.jpegData(compressionQuality: 0.75)
    }

    // MARK: - Prompt

    private var extractionPrompt: String {
        """
        You are an expert medical prescription parser specialising in Indian prescriptions.
        The image may be a scanned document, a photo, or hand-drawn/written content (PencilKit).

        TASK: Extract every medication and lab test from this prescription and fill ALL fields.

        ── FREQUENCY — use EXACTLY these labels ──────────────────────────────────────
        OD / once daily / 1-0-0          → "Once daily"
        BD / BID / twice daily / 1-0-1   → "Morning · Night"
        TDS / TID / thrice daily / 1-1-1 → "Morning · Afternoon · Night"
        QID / four times / 1-1-1-1       → "4 times daily"
        0-0-1 only at night               → "Night"
        1-0-0 only morning                → "Morning"
        HS / bedtime                      → "At bedtime"
        SOS / PRN / as needed             → "As needed"
        OW / once weekly                  → "Once weekly"
        Every N hours                     → "Every Nh"

        ── INFERENCE RULES (apply when field is not explicitly written) ──────────────
        • If dosage is missing but the drug name implies a standard dose (e.g. "Tab. Crocin",
          "Tab. Augmentin 625", "Pantoprazole 40mg"), infer the standard adult dose.
        • If frequency is missing, infer from drug class (e.g. PPIs → "Once daily",
          antibiotics → "Morning · Night" or "Morning · Afternoon · Night").
        • If duration is missing, infer a reasonable course (e.g. antibiotics → "5 days",
          vitamins → "30 days", chronic drugs → "Ongoing").
        • Always prefer explicitly written values; inference is only for null fields.
        • Mark inferred fields by appending " *" to the value (e.g. "500mg *", "Once daily *").

        ── OTHER RULES ───────────────────────────────────────────────────────────────
        • Include drug form prefix if written: "Tab.", "Cap.", "Inj.", "Syp.", "Oint."
        • Dosage: strength only — "500mg", "10mg", "5ml", "1 tablet"
        • Duration: plain English — "5 days", "2 weeks", "1 month", "Ongoing"
        • Instructions: meal timing — "After meals", "Before meals", "Empty stomach",
          "With water", "At bedtime"
        • lab_tests: ONLY diagnostic tests ordered — CBC, LFT, RFT, HbA1c, blood sugar,
          urine R/M, X-ray, ECG, USG, etc. NOT general advice like "rest" or "diet".
        • diagnosis: look for "Dx:", "Diagnosis:", "C/O:", "Impression:", "Assessment:"
        • If a field truly cannot be determined even by inference, set it to null.
        """
    }

    // MARK: - Response schema (structured JSON output)

    private var responseSchema: [String: Any] {
        [
            "type": "object",
            "properties": [
                "diagnosis": ["type": "string"],
                "doctor_name": ["type": "string"],
                "medications": [
                    "type": "array",
                    "items": [
                        "type": "object",
                        "properties": [
                            "name":         ["type": "string"],
                            "dosage":       ["type": "string"],
                            "frequency":    ["type": "string"],
                            "duration":     ["type": "string"],
                            "instructions": ["type": "string"]
                        ],
                        "required": ["name"]
                    ]
                ],
                "lab_tests": [
                    "type": "array",
                    "items": [
                        "type": "object",
                        "properties": [
                            "name":         ["type": "string"],
                            "instructions": ["type": "string"]
                        ],
                        "required": ["name"]
                    ]
                ]
            ]
        ]
    }

    // MARK: - Response parsing

    private func parseResponse(_ data: Data) throws -> AIExtractedData {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let first = candidates.first,
              let content = first["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]],
              let text = parts.first?["text"] as? String else {
            throw GeminiError.parseError
        }

        guard let jsonData = text.data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            print("[Gemini] Could not parse inner JSON:\n\(text.prefix(300))")
            throw GeminiError.parseError
        }

        return buildExtractedData(from: parsed)
    }

    private func buildExtractedData(from json: [String: Any]) -> AIExtractedData {
        func str(_ key: String) -> String? {
            (json[key] as? String).flatMap { $0.isEmpty ? nil : $0 }
        }

        var medications: [ExtractedMedication] = []
        if let arr = json["medications"] as? [[String: Any]] {
            medications = arr.compactMap { med in
                guard let name = med["name"] as? String, !name.isEmpty else { return nil }
                func s(_ k: String) -> String? { (med[k] as? String).flatMap { $0.isEmpty ? nil : $0 } }
                return ExtractedMedication(
                    name: name,
                    dosage: s("dosage"),
                    frequency: s("frequency"),
                    duration: s("duration"),
                    instructions: s("instructions")
                )
            }
        }

        var labTests: [AILabTest] = []
        if let arr = json["lab_tests"] as? [[String: Any]] {
            labTests = arr.compactMap { test in
                guard let name = test["name"] as? String, !name.isEmpty else { return nil }
                return AILabTest(
                    name: name,
                    instructions: (test["instructions"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                )
            }
        }

        return AIExtractedData(
            diagnosis: str("diagnosis"),
            doctorName: str("doctor_name"),
            medications: medications,
            labTests: labTests
        )
    }

    // MARK: - Lab result extraction

    /// Extracts numeric values, units, and reference ranges from a scanned lab report image.
    /// Flags are NOT set by Gemini — callers apply deterministic local flagging after this call.
    func extractLabResults(from image: UIImage, expectedParams: [String]) async throws -> [AILabParameter] {
        let apiKey = SupabaseConfig.geminiApiKey
        guard !apiKey.isEmpty else { throw GeminiError.notConfigured }

        let model = try await resolveModel(apiKey: apiKey)

        guard let imageData = compressedJPEG(image), !imageData.isEmpty else {
            throw GeminiError.imageConversionFailed
        }

        let paramList = expectedParams.isEmpty ? "any lab parameters visible" : expectedParams.joined(separator: ", ")

        let prompt = """
        You are a medical lab report reader. Extract ONLY the measured values from this lab report image.
        Expected parameters: \(paramList)

        RULES:
        • Extract every visible numeric result — match to expected params where possible, add unmatched ones too.
        • value: the measured number only (e.g. "13.5", "142", "0.8") — no units, no flags.
        • unit: the unit string exactly as printed (e.g. "g/dL", "mmol/L", "%", "×10³/µL").
        • reference_range: the printed reference range exactly (e.g. "13.0–17.0", "70–100 mg/dL").
        • If a field is not visible or not applicable, set it to null.
        • Do NOT infer or guess values — only report what is printed.
        • Do NOT include flags, interpretations, or clinical notes.
        """

        let labSchema: [String: Any] = [
            "type": "object",
            "properties": [
                "parameters": [
                    "type": "array",
                    "items": [
                        "type": "object",
                        "properties": [
                            "name":            ["type": "string"],
                            "value":           ["type": "string"],
                            "unit":            ["type": "string"],
                            "reference_range": ["type": "string"]
                        ],
                        "required": ["name"]
                    ]
                ]
            ]
        ]

        let body: [String: Any] = [
            "contents": [[
                "parts": [
                    ["inline_data": ["mime_type": "image/jpeg", "data": imageData.base64EncodedString()]],
                    ["text": prompt]
                ]
            ]],
            "generationConfig": [
                "responseMimeType": "application/json",
                "responseSchema": labSchema,
                "temperature": 0.05
            ]
        ]

        var request = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent?key=\(apiKey)")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.timeoutInterval = 30

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            if code == 404 { clearModelCache() }
            throw GeminiError.apiError(statusCode: code)
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let text = candidates.first?["content"] as? [String: Any],
              let parts = text["parts"] as? [[String: Any]],
              let innerText = parts.first?["text"] as? String,
              let innerData = innerText.data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: innerData) as? [String: Any],
              let params = parsed["parameters"] as? [[String: Any]]
        else { throw GeminiError.parseError }

        return params.compactMap { p -> AILabParameter? in
            guard let name = p["name"] as? String, !name.isEmpty else { return nil }
            func s(_ k: String) -> String? { (p[k] as? String).flatMap { $0.isEmpty ? nil : $0 } }
            return AILabParameter(name: name, value: s("value"), unit: s("unit"), referenceRange: s("reference_range"))
        }
    }

    /// Multi-page overload: processes each image, merges extracted parameters.
    func extractLabResults(from images: [UIImage], expectedParams: [String]) async throws -> AILabExtractionResult {
        var allParams: [AILabParameter] = []
        for image in images {
            let params = try await extractLabResults(from: image, expectedParams: expectedParams)
            allParams.append(contentsOf: params)
        }
        return AILabExtractionResult(parameters: allParams)
    }


    /// For any medication where dosage/frequency/duration is nil, makes a fast
    /// text-only Gemini call to infer the missing fields. Called in the background
    /// after the form is already visible — updates are applied quietly via the
    /// returned array. Caller is responsible for updating UI state.
    func inferMissingFields(for medications: [ExtractedMedication]) async -> [ExtractedMedication] {
        let apiKey = SupabaseConfig.geminiApiKey
        guard !apiKey.isEmpty,
              let model = try? await resolveModel(apiKey: apiKey) else { return medications }

        var result = medications
        await withTaskGroup(of: (Int, ExtractedMedication?).self) { group in
            for (idx, med) in medications.enumerated() {
                guard med.dosage == nil || med.frequency == nil || med.duration == nil else { continue }
                group.addTask {
                    let filled = await self.textInferFields(for: med.name, model: model, apiKey: apiKey)
                    return (idx, filled)
                }
            }
            for await (idx, filled) in group {
                guard let f = filled else { continue }
                if result[idx].dosage    == nil { result[idx].dosage    = f.dosage }
                if result[idx].frequency == nil { result[idx].frequency = f.frequency }
                if result[idx].duration  == nil { result[idx].duration  = f.duration }
                if result[idx].instructions == nil { result[idx].instructions = f.instructions }
            }
        }
        return result
    }

    /// Single-medication text-only call — no image required.
    private func textInferFields(for medicationName: String, model: String, apiKey: String) async -> ExtractedMedication? {
        let prompt = """
        For the drug "\(medicationName)", return ONLY a JSON object with:
        - dosage: standard adult oral dose (e.g. "500mg", "10mg", "1 tablet")
        - frequency: EXACTLY one of: "Once daily", "Morning · Night", "Morning · Afternoon · Night", "4 times daily", "As needed", "At bedtime"
        - duration: typical course (e.g. "5 days", "7 days", "30 days", "Ongoing")
        - instructions: meal timing if applicable (e.g. "After meals", "Before meals", "Empty stomach") — omit if not relevant
        Respond with valid JSON only, no explanation.
        """

        let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent?key=\(apiKey)")!
        let body: [String: Any] = [
            "contents": [["parts": [["text": prompt]]]],
            "generationConfig": ["responseMimeType": "application/json", "temperature": 0.1]
        ]
        guard let httpBody = try? JSONSerialization.data(withJSONObject: body) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = httpBody
        request.timeoutInterval = 12

        guard let (data, resp) = try? await URLSession.shared.data(for: request),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let outer = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = outer["candidates"] as? [[String: Any]],
              let content  = candidates.first?["content"] as? [String: Any],
              let parts    = content["parts"] as? [[String: Any]],
              let text     = parts.first?["text"] as? String,
              let jsonData = text.data(using: .utf8),
              let parsed   = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any]
        else { return nil }

        func s(_ k: String) -> String? { (parsed[k] as? String).flatMap { $0.isEmpty ? nil : $0 } }
        return ExtractedMedication(
            name: medicationName,
            dosage: s("dosage"),
            frequency: s("frequency"),
            duration: s("duration"),
            instructions: s("instructions")
        )
    }

    // MARK: - Errors

    enum GeminiError: Error, LocalizedError {
        case notConfigured
        case imageConversionFailed
        case apiError(statusCode: Int)
        case parseError

        var errorDescription: String? {
            switch self {
            case .notConfigured:            "Gemini API key not configured"
            case .imageConversionFailed:    "Could not prepare image for upload"
            case .apiError(let code):       "Gemini API error (HTTP \(code))"
            case .parseError:               "Could not parse Gemini response"
            }
        }
    }
}
