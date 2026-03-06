//
//  DrugInteractionService.swift
//  HMS
//
//  Hospital Management System — Deterministic Drug Interaction Lookup
//
//  Structured lookup table bundled with the app. NO LLM involvement —
//  Foundation Models only handle natural-language rewording; all
//  clinical reasoning uses this deterministic database.
//

import Foundation
import Combine

// MARK: - Interaction Severity

enum InteractionSeverity: String, Codable, CaseIterable {
    case contraindicated = "Contraindicated"
    case major = "Major"
    case moderate = "Moderate"
    case minor = "Minor"

    var icon: String {
        switch self {
        case .contraindicated: "xmark.octagon.fill"
        case .major: "exclamationmark.triangle.fill"
        case .moderate: "exclamationmark.circle.fill"
        case .minor: "info.circle.fill"
        }
    }

    var colorName: String {
        switch self {
        case .contraindicated: "red"
        case .major: "orange"
        case .moderate: "yellow"
        case .minor: "blue"
        }
    }
}

// MARK: - Drug Interaction Record

struct DrugInteraction: Identifiable {
    let id: UUID
    let drugA: String
    let drugB: String
    let severity: InteractionSeverity
    let description: String
    let clinicalEffect: String
    let recommendation: String

    init(
        drugA: String,
        drugB: String,
        severity: InteractionSeverity,
        description: String,
        clinicalEffect: String,
        recommendation: String
    ) {
        self.id = UUID()
        self.drugA = drugA.lowercased()
        self.drugB = drugB.lowercased()
        self.severity = severity
        self.description = description
        self.clinicalEffect = clinicalEffect
        self.recommendation = recommendation
    }
}

// MARK: - Drug Info

struct DrugInfo: Identifiable {
    let id: UUID
    let genericName: String
    let brandNames: [String]
    let drugClass: String
    let commonDosages: [String]
    let sideEffects: [String]
    let contraindications: [String]
    let foodInteractions: [String]

    init(
        genericName: String,
        brandNames: [String] = [],
        drugClass: String,
        commonDosages: [String] = [],
        sideEffects: [String] = [],
        contraindications: [String] = [],
        foodInteractions: [String] = []
    ) {
        self.id = UUID()
        self.genericName = genericName
        self.brandNames = brandNames
        self.drugClass = drugClass
        self.commonDosages = commonDosages
        self.sideEffects = sideEffects
        self.contraindications = contraindications
        self.foodInteractions = foodInteractions
    }
}

// MARK: - Interaction Check Result

struct InteractionCheckResult: Identifiable {
    let id: UUID
    let medications: [String]
    let interactions: [DrugInteraction]
    let hasCritical: Bool
    let checkedAt: Date

    init(medications: [String], interactions: [DrugInteraction]) {
        self.id = UUID()
        self.medications = medications
        self.interactions = interactions
        self.hasCritical = interactions.contains { $0.severity == .contraindicated || $0.severity == .major }
        self.checkedAt = Date()
    }
}

// MARK: - DrugInteractionService

@MainActor
class DrugInteractionService: ObservableObject {

    @Published var lastCheckResult: InteractionCheckResult?
    @Published var isChecking: Bool = false

    /// Bundled drug interaction database
    private let interactions: [DrugInteraction]
    /// Drug info lookup
    private let drugDatabase: [String: DrugInfo]

    init() {
        self.interactions = Self.buildInteractionDatabase()
        self.drugDatabase = Self.buildDrugDatabase()
    }

    // MARK: - Public API

    /// Check all pairwise interactions between a list of medications.
    /// Returns interactions found (empty if none).
    func checkInteractions(medications: [String]) -> InteractionCheckResult {
        isChecking = true
        var found: [DrugInteraction] = []

        let normalized = medications.map { normalizeDrugName($0) }

        for i in 0..<normalized.count {
            for j in (i + 1)..<normalized.count {
                let matches = interactions.filter { interaction in
                    (interaction.drugA == normalized[i] && interaction.drugB == normalized[j]) ||
                    (interaction.drugA == normalized[j] && interaction.drugB == normalized[i])
                }
                found.append(contentsOf: matches)
            }
        }

        let result = InteractionCheckResult(medications: medications, interactions: found)
        lastCheckResult = result
        isChecking = false
        return result
    }

    /// Look up drug info by name
    func drugInfo(for name: String) -> DrugInfo? {
        let normalized = normalizeDrugName(name)
        if let info = drugDatabase[normalized] { return info }
        // Try brand name lookup
        return drugDatabase.values.first { info in
            info.brandNames.contains { $0.lowercased() == normalized }
        }
    }

    /// Check if a single drug has any known interactions with an existing medication list
    func checkNewDrug(_ newDrug: String, against existingMedications: [String]) -> [DrugInteraction] {
        let normalized = normalizeDrugName(newDrug)
        let existingNormalized = existingMedications.map { normalizeDrugName($0) }

        return interactions.filter { interaction in
            existingNormalized.contains { existing in
                (interaction.drugA == normalized && interaction.drugB == existing) ||
                (interaction.drugA == existing && interaction.drugB == normalized)
            }
        }
    }

    /// Get food interactions for a medication
    func foodInteractions(for medication: String) -> [String] {
        drugInfo(for: medication)?.foodInteractions ?? []
    }

    // MARK: - Helpers

    /// Normalize drug name: lowercase, strip dosage info
    private func normalizeDrugName(_ name: String) -> String {
        let lower = name.lowercased()
        // Strip common dosage patterns like "500mg", "10 mg", etc.
        let pattern = #"\s*\d+\s*(mg|mcg|ml|g|iu|units?)\b"#
        let stripped = lower.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        return stripped.trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Bundled Database

    /// Deterministic drug interaction lookup table.
    /// In production, this would be loaded from a bundled JSON/SQLite file.
    private static func buildInteractionDatabase() -> [DrugInteraction] {
        [
            // Warfarin interactions
            DrugInteraction(
                drugA: "warfarin", drugB: "aspirin",
                severity: .major,
                description: "Increased risk of bleeding",
                clinicalEffect: "Both drugs inhibit clotting via different mechanisms. Combined use significantly increases bleeding risk.",
                recommendation: "Avoid combination unless specifically directed by physician. Monitor INR closely if co-administered."
            ),
            DrugInteraction(
                drugA: "warfarin", drugB: "ibuprofen",
                severity: .major,
                description: "Increased risk of GI bleeding",
                clinicalEffect: "NSAIDs increase bleeding risk and may displace warfarin from protein binding sites.",
                recommendation: "Use acetaminophen instead of NSAIDs when possible. If NSAID required, use lowest dose for shortest duration."
            ),
            DrugInteraction(
                drugA: "warfarin", drugB: "amoxicillin",
                severity: .moderate,
                description: "May increase anticoagulant effect",
                clinicalEffect: "Antibiotics can alter gut flora, reducing vitamin K production and enhancing warfarin effect.",
                recommendation: "Monitor INR more frequently during antibiotic course. Adjust warfarin dose if needed."
            ),

            // Metformin interactions
            DrugInteraction(
                drugA: "metformin", drugB: "alcohol",
                severity: .major,
                description: "Increased risk of lactic acidosis",
                clinicalEffect: "Alcohol potentiates the effect of metformin on lactate metabolism.",
                recommendation: "Limit alcohol consumption. Avoid binge drinking. Monitor for symptoms of lactic acidosis."
            ),
            DrugInteraction(
                drugA: "metformin", drugB: "ibuprofen",
                severity: .moderate,
                description: "May decrease renal function",
                clinicalEffect: "NSAIDs can reduce renal blood flow, potentially increasing metformin concentration.",
                recommendation: "Monitor renal function. Use lowest effective NSAID dose for shortest duration."
            ),

            // ACE inhibitor interactions
            DrugInteraction(
                drugA: "lisinopril", drugB: "potassium",
                severity: .major,
                description: "Risk of hyperkalemia",
                clinicalEffect: "ACE inhibitors reduce aldosterone, decreasing potassium excretion. Additional potassium can cause dangerous levels.",
                recommendation: "Avoid potassium supplements unless directed by physician. Monitor serum potassium levels."
            ),
            DrugInteraction(
                drugA: "lisinopril", drugB: "ibuprofen",
                severity: .moderate,
                description: "Reduced antihypertensive effect",
                clinicalEffect: "NSAIDs can reduce the blood pressure-lowering effect of ACE inhibitors and increase renal risk.",
                recommendation: "Monitor blood pressure. Consider acetaminophen as an alternative analgesic."
            ),

            // Statin interactions
            DrugInteraction(
                drugA: "atorvastatin", drugB: "amiodarone",
                severity: .major,
                description: "Increased risk of rhabdomyolysis",
                clinicalEffect: "Amiodarone inhibits CYP3A4, increasing statin levels significantly.",
                recommendation: "Limit atorvastatin dose to 40mg daily when co-administered with amiodarone."
            ),
            DrugInteraction(
                drugA: "simvastatin", drugB: "amlodipine",
                severity: .moderate,
                description: "Increased statin exposure",
                clinicalEffect: "Amlodipine inhibits CYP3A4, moderately increasing simvastatin levels.",
                recommendation: "Limit simvastatin dose to 20mg daily when used with amlodipine."
            ),

            // Omeprazole interactions
            DrugInteraction(
                drugA: "omeprazole", drugB: "clopidogrel",
                severity: .major,
                description: "Reduced antiplatelet effect",
                clinicalEffect: "Omeprazole inhibits CYP2C19, reducing conversion of clopidogrel to its active metabolite.",
                recommendation: "Use pantoprazole or famotidine instead of omeprazole with clopidogrel."
            ),

            // Amoxicillin interactions
            DrugInteraction(
                drugA: "amoxicillin", drugB: "methotrexate",
                severity: .major,
                description: "Increased methotrexate toxicity",
                clinicalEffect: "Amoxicillin may decrease renal clearance of methotrexate, increasing toxicity risk.",
                recommendation: "Monitor methotrexate levels closely. Consider alternative antibiotic."
            ),

            // Common OTC interactions
            DrugInteraction(
                drugA: "aspirin", drugB: "ibuprofen",
                severity: .moderate,
                description: "Reduced cardioprotective effect of aspirin",
                clinicalEffect: "Ibuprofen may competitively inhibit the irreversible platelet inhibition by aspirin.",
                recommendation: "Take aspirin at least 30 minutes before or 8 hours after ibuprofen."
            ),

            // Antidepressant interactions
            DrugInteraction(
                drugA: "sertraline", drugB: "tramadol",
                severity: .major,
                description: "Risk of serotonin syndrome",
                clinicalEffect: "Both drugs increase serotonin levels. Combined use can cause dangerous serotonin syndrome.",
                recommendation: "Avoid combination. If necessary, start with low doses and monitor for serotonin syndrome symptoms."
            ),
            DrugInteraction(
                drugA: "fluoxetine", drugB: "tramadol",
                severity: .major,
                description: "Risk of serotonin syndrome and seizures",
                clinicalEffect: "Fluoxetine inhibits CYP2D6 and increases serotonin. High risk when combined with tramadol.",
                recommendation: "Avoid combination. Use alternative analgesic."
            ),

            // Diabetes drug interactions
            DrugInteraction(
                drugA: "glipizide", drugB: "fluconazole",
                severity: .major,
                description: "Increased hypoglycemia risk",
                clinicalEffect: "Fluconazole inhibits CYP2C9, increasing sulfonylurea levels and risk of severe hypoglycemia.",
                recommendation: "Reduce glipizide dose by 50% and monitor blood glucose frequently during fluconazole treatment."
            ),

            // Blood pressure drug interactions
            DrugInteraction(
                drugA: "amlodipine", drugB: "atorvastatin",
                severity: .minor,
                description: "Slightly increased statin levels",
                clinicalEffect: "Amlodipine may moderately increase atorvastatin exposure via CYP3A4 inhibition.",
                recommendation: "Generally safe. Consider not exceeding atorvastatin 80mg daily."
            ),
        ]
    }

    /// Drug information database with common medications
    private static func buildDrugDatabase() -> [String: DrugInfo] {
        var db: [String: DrugInfo] = [:]

        let drugs: [DrugInfo] = [
            DrugInfo(
                genericName: "amoxicillin",
                brandNames: ["Amoxil", "Trimox"],
                drugClass: "Penicillin Antibiotic",
                commonDosages: ["250mg", "500mg", "875mg"],
                sideEffects: ["Diarrhea", "Nausea", "Skin rash", "Vomiting"],
                contraindications: ["Penicillin allergy", "Mononucleosis"],
                foodInteractions: ["Can be taken with or without food"]
            ),
            DrugInfo(
                genericName: "metformin",
                brandNames: ["Glucophage", "Fortamet"],
                drugClass: "Biguanide Antidiabetic",
                commonDosages: ["500mg", "850mg", "1000mg"],
                sideEffects: ["GI upset", "Diarrhea", "Nausea", "Metallic taste"],
                contraindications: ["Severe renal impairment", "Metabolic acidosis", "Diabetic ketoacidosis"],
                foodInteractions: ["Take with meals to reduce GI effects", "Avoid excessive alcohol"]
            ),
            DrugInfo(
                genericName: "lisinopril",
                brandNames: ["Prinivil", "Zestril"],
                drugClass: "ACE Inhibitor",
                commonDosages: ["5mg", "10mg", "20mg", "40mg"],
                sideEffects: ["Dry cough", "Dizziness", "Headache", "Hyperkalemia"],
                contraindications: ["Angioedema history", "Pregnancy", "Bilateral renal artery stenosis"],
                foodInteractions: ["Avoid potassium-rich foods in excess", "Can be taken with or without food"]
            ),
            DrugInfo(
                genericName: "atorvastatin",
                brandNames: ["Lipitor"],
                drugClass: "HMG-CoA Reductase Inhibitor (Statin)",
                commonDosages: ["10mg", "20mg", "40mg", "80mg"],
                sideEffects: ["Muscle pain", "Headache", "Nausea", "Elevated liver enzymes"],
                contraindications: ["Active liver disease", "Pregnancy", "Breastfeeding"],
                foodInteractions: ["Avoid grapefruit juice (increases drug levels)", "Can be taken with or without food"]
            ),
            DrugInfo(
                genericName: "omeprazole",
                brandNames: ["Prilosec", "Losec"],
                drugClass: "Proton Pump Inhibitor",
                commonDosages: ["20mg", "40mg"],
                sideEffects: ["Headache", "Nausea", "Diarrhea", "B12 deficiency (long-term)"],
                contraindications: ["Hypersensitivity to PPIs"],
                foodInteractions: ["Take 30 minutes before meals on empty stomach"]
            ),
            DrugInfo(
                genericName: "ibuprofen",
                brandNames: ["Advil", "Motrin"],
                drugClass: "NSAID",
                commonDosages: ["200mg", "400mg", "600mg", "800mg"],
                sideEffects: ["GI upset", "Nausea", "Dizziness", "GI bleeding (chronic use)"],
                contraindications: ["GI bleeding", "Severe renal impairment", "Third trimester pregnancy", "CABG surgery"],
                foodInteractions: ["Take with food or milk to reduce stomach irritation"]
            ),
            DrugInfo(
                genericName: "aspirin",
                brandNames: ["Bayer", "Ecotrin"],
                drugClass: "NSAID / Antiplatelet",
                commonDosages: ["81mg", "325mg", "500mg"],
                sideEffects: ["GI upset", "Bleeding", "Tinnitus (high doses)"],
                contraindications: ["Aspirin allergy", "Active GI bleeding", "Children with viral illness (Reye's syndrome)"],
                foodInteractions: ["Take with food to reduce stomach irritation", "Avoid alcohol"]
            ),
            DrugInfo(
                genericName: "amlodipine",
                brandNames: ["Norvasc"],
                drugClass: "Calcium Channel Blocker",
                commonDosages: ["2.5mg", "5mg", "10mg"],
                sideEffects: ["Edema", "Dizziness", "Flushing", "Headache"],
                contraindications: ["Severe aortic stenosis", "Cardiogenic shock"],
                foodInteractions: ["Avoid grapefruit juice", "Can be taken with or without food"]
            ),
            DrugInfo(
                genericName: "sertraline",
                brandNames: ["Zoloft"],
                drugClass: "SSRI Antidepressant",
                commonDosages: ["25mg", "50mg", "100mg"],
                sideEffects: ["Nausea", "Diarrhea", "Insomnia", "Sexual dysfunction", "Drowsiness"],
                contraindications: ["MAO inhibitor use (within 14 days)", "Pimozide use"],
                foodInteractions: ["Can be taken with or without food"]
            ),
            DrugInfo(
                genericName: "warfarin",
                brandNames: ["Coumadin", "Jantoven"],
                drugClass: "Anticoagulant",
                commonDosages: ["1mg", "2mg", "5mg", "10mg"],
                sideEffects: ["Bleeding", "Bruising", "Hair loss"],
                contraindications: ["Active bleeding", "Pregnancy", "Severe hepatic disease"],
                foodInteractions: ["Maintain consistent Vitamin K intake", "Avoid large amounts of leafy green vegetables suddenly", "Avoid cranberry juice in excess"]
            ),
        ]

        for drug in drugs {
            db[drug.genericName] = drug
        }

        return db
    }
}
