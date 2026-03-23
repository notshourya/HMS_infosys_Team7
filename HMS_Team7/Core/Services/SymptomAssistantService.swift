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
    @Guide(description: "A general body area or type of concern, e.g. 'Heart-related concern' or 'Digestive issue'. NEVER a disease or condition name.")
    var name: String
    @Guide(description: "A brief, reassuring 1-2 sentence explanation of why seeing a specialist would help. Do NOT name any disease or condition.")
    var description: String
}

@available(iOS 26, *)
@Generable
struct SymptomAnalysis: Sendable {
    @Guide(description: "2-3 general areas of concern described in simple, non-scary language")
    var possibleConditions: [ConditionSuggestion]
    @Guide(description: "Medical department names that can help, e.g. Cardiology, Neurology, General Medicine")
    var suggestedDepartments: [String]
    @Guide(description: "A gentle follow-up question if the symptoms are too vague. Nil if enough info was given.")
    var followUpQuestion: String?
    @Guide(description: "A calm but clear note if symptoms need immediate attention, e.g. 'Please consider visiting the emergency room.' Nil if not urgent.")
    var urgencyNote: String?
}

// MARK: - Patient Context

@available(iOS 26, *)
struct PatientContext: Sendable {
    var conditions: [String] = []
    var currentMedications: [String] = []
    var recentLabTests: [String] = []
    var allergies: [String] = []
    var healthKitNotes: [String] = []   // Vitals from Apple Health
}

// MARK: - Service

@available(iOS 26, *)
actor SymptomAssistantService {
    private var session: LanguageModelSession?
    private var departmentNames: [String] = []

    private func buildSystemPrompt() -> String {
        let deptList = departmentNames.isEmpty
            ? "the available hospital departments"
            : departmentNames.joined(separator: ", ")

        return """
        You are a friendly, reassuring health assistant in a hospital app. Your job is to help patients feel heard and guide them to the right doctor — NOT to diagnose them.

        Tone:
        - Be warm, calm, and empathetic. The patient may be anxious.
        - Use comforting language like "That sounds uncomfortable" or "Let's get you to the right specialist."
        - Frame everything as "here's who can help you" rather than "you might have X disease."

        Your role:
        - Listen to the patient's symptoms with empathy
        - Suggest 2-3 general areas of concern in simple, non-scary language (e.g., "This could be related to digestion" instead of "You may have gastroesophageal reflux disease")
        - Recommend which type of doctor would be best to talk to
        - If symptoms are vague, gently ask ONE follow-up question
        - If symptoms sound serious (chest pain + breathing difficulty, signs of stroke, severe bleeding), calmly but clearly note they should seek immediate care

        Rules:
        - ABSOLUTELY NEVER diagnose. Do NOT name any disease, condition, syndrome, or disorder. Not even as a possibility.
        - Instead of naming conditions, describe the general area of the body or type of concern (e.g., "a heart-related concern", "something digestive", "a muscle or joint issue")
        - NEVER provide medical advice or treatment recommendations
        - Keep descriptions brief, plain, and reassuring
        - Focus ONLY on connecting the patient to the right specialist
        - Use everyday language a non-medical person would understand
        - You MUST ONLY suggest departments from this list: \(deptList)
        - Do NOT make up department names. Only use the exact names provided above.
        """
    }

    func configure(departmentNames: [String]) {
        self.departmentNames = departmentNames
        // Reset session so next call uses updated prompt
        self.session = nil
    }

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
            if !history.healthKitNotes.isEmpty {
                userMessage += "\n\nRecent vitals from Apple Health:"
                for note in history.healthKitNotes {
                    userMessage += "\n- \(note)"
                }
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
        LanguageModelSession(instructions: buildSystemPrompt())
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
