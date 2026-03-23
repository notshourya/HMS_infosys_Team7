//
//  SymptomAssistantService.swift
//  HMS_Team7
//
//  AI Symptom Triage Assistant — Foundation Models (on-device)
//
//  Wraps Apple's FoundationModels framework in an actor to provide
//  on-device symptom analysis using structured (@Generable) output.
//  The model acts as a medical triage assistant: it suggests possible
//  conditions, recommends departments, and flags emergencies — but
//  never diagnoses or prescribes treatment.
//

import Foundation
import FoundationModels

// MARK: - Generable Output Types

@available(iOS 26, *)
@Generable
struct ConditionSuggestion: Sendable {
    @Guide(description: "Name of the possible condition")
    var name: String
    @Guide(description: "Brief, non-diagnostic description of the condition in 1-2 sentences")
    var description: String
}

@available(iOS 26, *)
@Generable
struct SymptomAnalysis: Sendable {
    @Guide(description: "2-3 possible conditions that match the described symptoms")
    var possibleConditions: [ConditionSuggestion]
    @Guide(description: "Medical department names that handle these conditions, e.g. Cardiology, Neurology")
    var suggestedDepartments: [String]
    @Guide(description: "A follow-up question to ask if the symptoms are too vague to analyze. Nil if analysis is sufficient.")
    var followUpQuestion: String?
    @Guide(description: "Urgency note if symptoms suggest emergency, e.g. 'Consider visiting ER immediately'. Nil if routine.")
    var urgencyNote: String?
}

// MARK: - Patient Context

@available(iOS 26, *)
struct PatientContext: Sendable {
    var conditions: [String]          // e.g. ["Diabetes Type 2", "Hypertension"]
    var currentMedications: [String]
    var recentLabTests: [String]
    var allergies: [String]
}

// MARK: - Service

@available(iOS 26, *)
actor SymptomAssistantService {
    private var session: LanguageModelSession?

    private let systemPrompt = """
    You are a medical triage assistant in a hospital app. You are NOT a doctor.

    Your role:
    - Analyze the patient's described symptoms
    - Suggest 2-3 possible conditions that could explain the symptoms
    - Recommend relevant medical departments for consultation
    - If symptoms are vague, ask ONE follow-up question to clarify
    - If symptoms suggest an emergency (chest pain + shortness of breath, signs of stroke, severe bleeding, etc.), include an urgency note

    Rules:
    - NEVER provide medical advice or treatment recommendations
    - NEVER diagnose — only suggest possibilities
    - Keep descriptions brief and in plain language
    - Department names should match standard hospital departments (e.g., "Cardiology", "Neurology", "Orthopedics", "General Medicine", "Dermatology", "Gastroenterology", "Pulmonology", "ENT", "Ophthalmology", "Psychiatry")
    """

    func analyzeSymptoms(_ description: String, medicalHistory: PatientContext?) async throws -> SymptomAnalysis {
        let session = self.session ?? createSession()
        self.session = session

        var userMessage = "Patient describes: \(description)"
        if let history = medicalHistory {
            userMessage += "\n\nMedical context:"
            if !history.conditions.isEmpty {
                userMessage += "\n- Known conditions: \(history.conditions.joined(separator: ", "))"
            }
            if !history.currentMedications.isEmpty {
                userMessage += "\n- Current medications: \(history.currentMedications.joined(separator: ", "))"
            }
            if !history.recentLabTests.isEmpty {
                userMessage += "\n- Recent lab tests: \(history.recentLabTests.joined(separator: ", "))"
            }
            if !history.allergies.isEmpty {
                userMessage += "\n- Allergies: \(history.allergies.joined(separator: ", "))"
            }
        }

        let response = try await session.respond(to: userMessage, generating: SymptomAnalysis.self)
        return response.content
    }

    func refineWithFollowUp(_ userReply: String) async throws -> SymptomAnalysis {
        guard let session = self.session else {
            throw SymptomAssistantError.noActiveSession
        }
        let response = try await session.respond(to: userReply, generating: SymptomAnalysis.self)
        return response.content
    }

    func resetSession() {
        session = nil
    }

    private func createSession() -> LanguageModelSession {
        LanguageModelSession(instructions: systemPrompt)
    }
}

// MARK: - Errors

@available(iOS 26, *)
enum SymptomAssistantError: LocalizedError {
    case noActiveSession
    case modelUnavailable

    var errorDescription: String? {
        switch self {
        case .noActiveSession: "No active conversation session. Please start a new conversation."
        case .modelUnavailable: "AI assistant is not available on this device."
        }
    }
}
