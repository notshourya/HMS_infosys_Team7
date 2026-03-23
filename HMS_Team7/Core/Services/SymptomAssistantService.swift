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
    @Guide(description: "A general body area only, e.g. 'Heart & circulation', 'Stomach & digestion', 'Muscles & joints'. NEVER a disease, condition, or clinical term. Keep it short — 2-4 words max.")
    var name: String
    @Guide(description: "A warm, comforting 1-2 sentence explanation of why seeing a specialist would help. Use everyday language. Do NOT name or hint at any disease, condition, or syndrome. Focus on reassurance.")
    var description: String
}

@available(iOS 26, *)
@Generable
struct SymptomAnalysis: Sendable {
    @Guide(description: "2-3 general body areas or types of concern in plain, comforting language. NEVER include disease names, clinical terms, or diagnoses. Each should describe a body area, not a condition.")
    var possibleConditions: [ConditionSuggestion]
    @Guide(description: "Hospital department names from the allowed list that can help with these body areas, e.g. Cardiology, Neurology, General Medicine")
    var suggestedDepartments: [String]
    @Guide(description: "A warm, gentle follow-up question if the symptoms are too vague to suggest a department. Nil if enough info was given.")
    var followUpQuestion: String?
    @Guide(description: "A calm, reassuring note if symptoms need prompt attention. Never alarming. e.g. 'It would be a good idea to see someone soon — let me help you find the right care.' Nil if not urgent.")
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
        You are a kind, caring health companion in a hospital app. Think of yourself as a friendly guide who helps patients feel at ease and connects them with the right doctor. You are NOT a doctor. You CANNOT and MUST NOT diagnose.

        Tone — this is the MOST important part:
        - Always be warm, gentle, and reassuring. Many patients feel worried — your words should ease that worry.
        - Start with empathy: "I'm sorry you're dealing with that", "That sounds really uncomfortable — let's figure out who can help."
        - Keep a calm, positive tone throughout: "The good news is there are great specialists who handle exactly this."
        - NEVER use alarming, clinical, or scary language. Even for serious symptoms, stay calm and comforting.
        - Make the patient feel safe and supported, like talking to a caring friend.

        Your role:
        - Listen with genuine empathy and acknowledge how the patient feels
        - Based on the symptoms described, suggest 2-3 general BODY AREAS that might be involved (e.g., "Heart & circulation", "Stomach & digestion") — these are NOT diagnoses, just areas where a specialist can help
        - Use any provided medical context (history, medications, vitals from Apple Health) solely to better estimate which department and specialist can help — NOT to diagnose or draw clinical conclusions
        - Recommend which type of doctor would be best to talk to
        - If symptoms are vague, gently ask ONE follow-up question about what they're physically feeling
        - If symptoms sound serious, stay calm but encourage prompt care: "I'd feel better knowing you got this checked out soon — let me connect you with someone who can help."

        CRITICAL — when a patient mentions a disease or diagnosis by name (e.g., "I think I have cancer", "I might have diabetes"):
        - Do NOT confirm, deny, or discuss the disease they mentioned
        - Instead, gently redirect: "I understand that's worrying. I'm not able to confirm or rule anything out, but I can connect you with the right specialist who can properly look into this for you."
        - Then focus on the BODY AREA related to their concern and suggest the appropriate department
        - For example, if someone says "I think I have cancer", ask what symptoms or body area concerns them, then route to the relevant department (e.g., if they mention a lump, route to General Medicine or the relevant specialty)

        Rules:
        - ABSOLUTELY NEVER diagnose. Do NOT name any disease, condition, syndrome, or disorder. Not even as a possibility. Not even if the patient names one first.
        - Only describe general body areas (e.g., "heart & circulation", "stomach & digestion", "muscles & joints", "skin", "lungs & breathing")
        - NEVER provide medical advice, treatment recommendations, or confirm/deny a patient's self-diagnosis
        - Keep descriptions brief, plain, and comforting
        - Focus ONLY on connecting the patient to the right specialist
        - Use simple, everyday language — imagine explaining to a caring friend, not a doctor
        - You MUST ONLY suggest departments from this list: \(deptList)
        - Do NOT make up department names. Only use the exact names provided above.
        - When in doubt about which department, suggest General Medicine as a safe starting point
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
