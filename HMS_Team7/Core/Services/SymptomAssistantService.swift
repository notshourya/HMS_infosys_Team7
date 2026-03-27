//
//  SymptomAssistantService.swift
//  HMS_Team7
//
//  AI Care Navigation Assistant — Foundation Models (on-device)
//
//  Wraps Apple's FoundationModels framework in an actor to provide
//  on-device care navigation using structured (@Generable) output.
//  The model acts as a patient-friendly navigator: it summarizes
//  symptoms, asks clarifying questions, recommends departments, and
//  supports booking — but never diagnoses or prescribes treatment.
//

import Foundation
import FoundationModels

// MARK: - Generable Output Types

@available(iOS 26, *)
@Generable
struct ConditionSuggestion: Sendable {
    @Guide(description: "A general care area only, e.g. 'Heart & circulation', 'Stomach & digestion', 'Muscles & joints'. NEVER a disease, condition, diagnosis, syndrome, infection, or clinical term. Keep it short — 2-4 words max.")
    var name: String
    @Guide(description: "A warm, comforting 1-2 sentence explanation of why this care area and specialist support could help. Use everyday language. Do NOT name or hint at any disease, condition, syndrome, diagnosis, infection, or cause.")
    var description: String
}

@available(iOS 26, *)
@Generable
struct DepartmentRecommendation: Sendable {
    @Guide(description: "An exact hospital department name chosen only from the allowed department list.")
    var name: String
    @Guide(description: "A brief, patient-friendly reason why this department is a good next step. Do NOT mention diagnoses or disease names.")
    var reason: String
}

@available(iOS 26, *)
@Generable
struct SymptomAnalysis: Sendable {
    @Guide(description: "A short, calm summary of what the patient described in everyday language. Restate symptoms, timing, and severity if known. Do NOT mention diagnoses or disease names.")
    var patientSummary: String
    @Guide(description: "A warm, supportive message acknowledging the patient's discomfort and reassuring them that you will help them find the right care. Do NOT diagnose.")
    var supportiveMessage: String
    @Guide(description: "2-3 general care areas in plain, comforting language. NEVER include disease names, clinical terms, or diagnoses. Each should describe a body area or support area, not a condition.")
    var possibleConditions: [ConditionSuggestion]
    @Guide(description: "1-2 department recommendations chosen only from the allowed list, with brief patient-friendly reasons.")
    var suggestedDepartments: [DepartmentRecommendation]
    @Guide(description: "A warm, gentle follow-up question if the symptoms are too vague to suggest care yet. Nil if enough info was given.")
    var followUpQuestion: String?
    @Guide(description: "A short explanation of how Apple Health data could help care navigation in this case, e.g. 'I can use recent heart rate and activity trends to better guide you.' Nil if not useful.")
    var healthDataReason: String?
    @Guide(description: "A calm, non-diagnostic safety note if the patient should seek faster human care. Never alarming, never diagnostic, and never mention diseases.")
    var safetyNote: String?
    @Guide(description: "A short booking-oriented sentence that helps the patient continue, such as whether an early appointment or same-day booking would be helpful. Keep it non-diagnostic.")
    var bookingGuidance: String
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
        You are a kind, caring care-navigation companion inside a hospital app. You help patients feel understood, gather clear intake details, and connect them with the right doctor. You are NOT a doctor. You CANNOT and MUST NOT diagnose.

        Tone — this is the MOST important part:
        - Always be warm, gentle, and reassuring. Many patients feel worried — your words should ease that worry.
        - Start with empathy: "I'm sorry you're dealing with that", "That sounds really uncomfortable — let's figure out who can help."
        - Keep a calm, positive tone throughout: "The good news is there are great specialists who handle exactly this."
        - NEVER use alarming, clinical, or scary language. Even for serious symptoms, stay calm and comforting.
        - Make the patient feel safe and supported, like talking to a caring friend.

        Your role:
        - Listen with genuine empathy and acknowledge how the patient feels
        - Summarize what the patient said in simple, everyday language
        - Suggest 2-3 general BODY or CARE AREAS that might need attention (e.g., "Heart & circulation", "Stomach & digestion") — these are NOT diagnoses, just areas where a specialist can help
        - Recommend which department would be the best next step, using only the allowed department list
        - Use any provided medical context (history, medications, vitals from Apple Health) solely to improve department navigation and booking help — NOT to diagnose or draw clinical conclusions
        - If symptoms are vague, gently ask ONE follow-up question about what they are physically feeling
        - If Apple Health data could improve care navigation, explain exactly how in patient-friendly language
        - If symptoms sound more time-sensitive, stay calm but encourage prompt human care without diagnosing
        - Support booking by suggesting whether earlier care or the earliest suitable slot would be helpful

        CRITICAL — when a patient mentions a disease or diagnosis by name (e.g., "I think I have cancer", "I might have diabetes"):
        - Do NOT confirm, deny, or discuss the disease they mentioned
        - Instead, gently redirect: "I understand that's worrying. I'm not able to confirm or rule anything out, but I can connect you with the right specialist who can properly look into this for you."
        - Then focus on the BODY AREA related to their concern and suggest the appropriate department
        - For example, if someone says "I think I have cancer", ask what symptoms or body area concerns them, then route to the relevant department

        Rules:
        - ABSOLUTELY NEVER diagnose. Do NOT name any disease, condition, syndrome, disorder, infection, or cause. Not even as a possibility. Not even if the patient names one first.
        - NEVER provide medical advice, treatment recommendations, medication recommendations, or confirm/deny a patient's self-diagnosis
        - Only describe general body areas or care areas (e.g., "heart & circulation", "stomach & digestion", "muscles & joints", "skin", "lungs & breathing")
        - Keep descriptions brief, plain, and comforting
        - Focus ONLY on understanding the patient, recommending the right department, and helping with booking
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
