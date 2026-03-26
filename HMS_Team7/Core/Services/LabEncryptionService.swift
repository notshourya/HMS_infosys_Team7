//
//  LabEncryptionService.swift
//  HMS_Team7
//
//  E2EE orchestration for lab results + built-in test panel library.
//  Called from LabResultUploadView (which is @MainActor).
//

import Foundation

// MARK: - Lab Panel Library

enum LabPanelLibrary {

    /// Returns true when the test name matches an imaging/radiology modality.
    /// These tests don't produce numeric parameters — they need a findings + PDF flow instead.
    static func isImaging(_ testName: String) -> Bool {
        let name = testName.lowercased()
        let keywords = [
            "x-ray", "xray", "x ray", "radiograph",
            "mri", "magnetic resonance",
            "ct scan", "ct-scan", "computed tomography",
            "ultrasound", "usg", "sonography", "doppler",
            "ecg", "ekg", "electrocardiogram",
            "echo", "echocardiogram",
            "pet scan", "nuclear",
            "mammogram", "mammography",
            "dexa", "bone density",
            "endoscopy", "colonoscopy",
            "biopsy",
        ]
        return keywords.contains { name.contains($0) }
    }

    /// Returns a pre-filled LabReportTemplate matching the given test name (fuzzy match).
    /// Falls back to a generic single-section template if no match.
    static func template(for testName: String) -> LabReportTemplate {
        let name = testName.lowercased()
        if name.contains("cbc") || name.contains("complete blood count") || name.contains("blood count") {
            return cbcTemplate()
        } else if name.contains("lipid") || name.contains("cholesterol") {
            return lipidTemplate()
        } else if name.contains("liver") || name.contains("lft") || name.contains("hepatic") {
            return lftTemplate()
        } else if name.contains("kidney") || name.contains("kft") || name.contains("renal") || name.contains("rft") {
            return kftTemplate()
        } else if name.contains("thyroid") || name.contains("tft") || name.contains("tsh") {
            return tftTemplate()
        } else if name.contains("hba1c") || name.contains("haemoglobin a1c") || name.contains("hemoglobin a1c") || name.contains("glycated") {
            return hba1cTemplate()
        } else if name.contains("glucose") || name.contains("sugar") || name.contains("fasting") {
            return glucoseTemplate()
        } else if name.contains("urine") || name.contains("urinalysis") || name.contains("urea") {
            return urineTemplate()
        } else if name.contains("iron") || name.contains("ferritin") || name.contains("tibc") {
            return ironTemplate()
        } else if name.contains("coagulation") || name.contains("pt/inr") || name.contains("aptt") || name.contains("clotting") {
            return coagulationTemplate()
        } else if name.contains("electrolyte") || name.contains("sodium") || name.contains("potassium") {
            return electrolytesTemplate()
        } else if name.contains("cardiac") || name.contains("troponin") || name.contains("bnp") || name.contains("heart") {
            return cardiacTemplate()
        } else if name.contains("crp") || name.contains("esr") || name.contains("inflammatory") {
            return crpEsrTemplate()
        } else if name.contains("culture") || name.contains("sensitivity") || name.contains("bactec") {
            return cultureTemplate()
        } else if name.contains("vitamin") || name.contains("b12") || name.contains("d3") || name.contains("folate") {
            return vitaminTemplate()
        } else {
            return genericTemplate(testName: testName)
        }
    }

    // MARK: - 15 Panel Definitions

    static func cbcTemplate() -> LabReportTemplate {
        LabReportTemplate(panelName: "Complete Blood Count (CBC)", reportedAt: Date(), sections: [
            LabReportSection(title: "Red Blood Cell Indices", parameters: [
                param("Haemoglobin", .numeric(0), "g/dL", "M: 13.0–17.0, F: 12.0–15.0"),
                param("RBC Count", .numeric(0), "×10⁶/µL", "4.5–5.5"),
                param("Haematocrit (PCV)", .numeric(0), "%", "M: 40–52, F: 36–47"),
                param("MCV", .numeric(0), "fL", "80–100"),
                param("MCH", .numeric(0), "pg", "27–33"),
                param("MCHC", .numeric(0), "g/dL", "32–36"),
                param("RDW-CV", .numeric(0), "%", "11.5–14.5"),
            ]),
            LabReportSection(title: "White Blood Cell Differential", parameters: [
                param("Total WBC", .numeric(0), "×10³/µL", "4.0–11.0"),
                param("Neutrophils", .numeric(0), "%", "40–70"),
                param("Lymphocytes", .numeric(0), "%", "20–40"),
                param("Monocytes", .numeric(0), "%", "2–10"),
                param("Eosinophils", .numeric(0), "%", "1–6"),
                param("Basophils", .numeric(0), "%", "0–1"),
            ]),
            LabReportSection(title: "Platelets", parameters: [
                param("Platelet Count", .numeric(0), "×10³/µL", "150–400"),
                param("MPV", .numeric(0), "fL", "7.5–12.5"),
            ]),
        ])
    }

    static func lipidTemplate() -> LabReportTemplate {
        LabReportTemplate(panelName: "Lipid Profile", reportedAt: Date(), sections: [
            LabReportSection(title: "Lipid Profile", parameters: [
                param("Total Cholesterol", .numeric(0), "mg/dL", "<200 (Desirable)"),
                param("HDL Cholesterol", .numeric(0), "mg/dL", "M: >40, F: >50"),
                param("LDL Cholesterol", .numeric(0), "mg/dL", "<130 (Optimal: <100)"),
                param("VLDL Cholesterol", .numeric(0), "mg/dL", "<30"),
                param("Triglycerides", .numeric(0), "mg/dL", "<150"),
                param("TC/HDL Ratio", .ratio(0, 1), nil, "<5.0"),
                param("LDL/HDL Ratio", .ratio(0, 1), nil, "<3.5"),
            ]),
        ])
    }

    static func lftTemplate() -> LabReportTemplate {
        LabReportTemplate(panelName: "Liver Function Test (LFT)", reportedAt: Date(), sections: [
            LabReportSection(title: "Liver Enzymes", parameters: [
                param("ALT (SGPT)", .numeric(0), "U/L", "M: 10–40, F: 7–35"),
                param("AST (SGOT)", .numeric(0), "U/L", "M: 10–40, F: 7–35"),
                param("ALP", .numeric(0), "U/L", "40–129"),
                param("GGT", .numeric(0), "U/L", "M: 10–71, F: 6–42"),
            ]),
            LabReportSection(title: "Bilirubin", parameters: [
                param("Total Bilirubin", .numeric(0), "mg/dL", "0.2–1.2"),
                param("Direct Bilirubin", .numeric(0), "mg/dL", "0–0.4"),
                param("Indirect Bilirubin", .numeric(0), "mg/dL", "0.2–0.8"),
            ]),
            LabReportSection(title: "Proteins", parameters: [
                param("Total Protein", .numeric(0), "g/dL", "6.0–8.3"),
                param("Albumin", .numeric(0), "g/dL", "3.5–5.0"),
                param("Globulin", .numeric(0), "g/dL", "2.0–3.5"),
                param("A/G Ratio", .ratio(0, 1), nil, "1.2–2.2"),
            ]),
        ])
    }

    static func kftTemplate() -> LabReportTemplate {
        LabReportTemplate(panelName: "Kidney Function Test (KFT)", reportedAt: Date(), sections: [
            LabReportSection(title: "Nitrogenous Waste", parameters: [
                param("Blood Urea Nitrogen", .numeric(0), "mg/dL", "7–20"),
                param("Serum Creatinine", .numeric(0), "mg/dL", "M: 0.7–1.3, F: 0.5–1.1"),
                param("Uric Acid", .numeric(0), "mg/dL", "M: 3.5–7.2, F: 2.6–6.0"),
                param("eGFR", .numeric(0), "mL/min/1.73m²", ">60"),
            ]),
            LabReportSection(title: "Electrolytes", parameters: [
                param("Sodium", .numeric(0), "mEq/L", "135–145"),
                param("Potassium", .numeric(0), "mEq/L", "3.5–5.1"),
                param("Chloride", .numeric(0), "mEq/L", "98–107"),
                param("Bicarbonate", .numeric(0), "mEq/L", "22–29"),
            ]),
        ])
    }

    static func tftTemplate() -> LabReportTemplate {
        LabReportTemplate(panelName: "Thyroid Function Test (TFT)", reportedAt: Date(), sections: [
            LabReportSection(title: "Thyroid Hormones", parameters: [
                param("TSH", .numeric(0), "mIU/L", "0.4–4.0"),
                param("Free T4 (fT4)", .numeric(0), "ng/dL", "0.8–1.8"),
                param("Free T3 (fT3)", .numeric(0), "pg/mL", "2.3–4.2"),
                param("Total T4", .numeric(0), "µg/dL", "5.0–12.0"),
                param("Total T3", .numeric(0), "ng/dL", "80–200"),
            ]),
            LabReportSection(title: "Antibodies (if ordered)", parameters: [
                param("Anti-TPO", .numeric(0), "IU/mL", "<35"),
                param("Anti-Thyroglobulin", .numeric(0), "IU/mL", "<115"),
            ]),
        ])
    }

    static func hba1cTemplate() -> LabReportTemplate {
        LabReportTemplate(panelName: "HbA1c (Glycated Haemoglobin)", reportedAt: Date(), sections: [
            LabReportSection(title: "Glycaemic Control", parameters: [
                param("HbA1c", .numeric(0), "%", "<5.7 Normal, 5.7–6.4 Pre-DM, ≥6.5 DM"),
                param("HbA1c (mmol/mol)", .numeric(0), "mmol/mol", "<39"),
                param("Estimated Average Glucose", .numeric(0), "mg/dL", "<117"),
            ]),
        ])
    }

    static func glucoseTemplate() -> LabReportTemplate {
        LabReportTemplate(panelName: "Blood Glucose (Fasting)", reportedAt: Date(), sections: [
            LabReportSection(title: "Blood Glucose", parameters: [
                param("Fasting Blood Glucose", .numeric(0), "mg/dL", "70–100"),
                param("Post-Prandial Glucose (2h)", .numeric(0), "mg/dL", "<140"),
                param("Random Blood Glucose", .numeric(0), "mg/dL", "<200"),
                param("Fasting Insulin", .numeric(0), "µIU/mL", "2–25"),
                param("HOMA-IR", .numeric(0), nil, "<2.0"),
            ]),
        ])
    }

    static func urineTemplate() -> LabReportTemplate {
        LabReportTemplate(panelName: "Urine Analysis (Urinalysis)", reportedAt: Date(), sections: [
            LabReportSection(title: "Physical Properties", parameters: [
                param("Colour", .text("Yellow"), nil, "Pale to Dark Yellow"),
                param("Appearance", .text("Clear"), nil, "Clear"),
                param("Specific Gravity", .numeric(1.015), nil, "1.001–1.030"),
                param("pH", .numeric(6.0), nil, "4.5–8.0"),
            ]),
            LabReportSection(title: "Chemical Analysis", parameters: [
                param("Protein", .semiQuant("Nil"), nil, "Nil"),
                param("Glucose", .semiQuant("Nil"), nil, "Nil"),
                param("Ketones", .semiQuant("Nil"), nil, "Nil"),
                param("Bilirubin", .semiQuant("Nil"), nil, "Nil"),
                param("Blood", .semiQuant("Nil"), nil, "Nil"),
                param("Nitrites", .semiQuant("Nil"), nil, "Negative"),
                param("Leukocyte Esterase", .semiQuant("Nil"), nil, "Negative"),
            ]),
            LabReportSection(title: "Microscopy", parameters: [
                param("RBCs", .numeric(0), "/hpf", "0–2"),
                param("WBCs/Pus Cells", .numeric(0), "/hpf", "0–5"),
                param("Epithelial Cells", .numeric(0), "/hpf", "0–5"),
                param("Casts", .text("Nil"), "/lpf", "Nil"),
                param("Crystals", .text("Nil"), nil, "Nil"),
            ]),
        ])
    }

    static func ironTemplate() -> LabReportTemplate {
        LabReportTemplate(panelName: "Iron Studies", reportedAt: Date(), sections: [
            LabReportSection(title: "Iron Metabolism", parameters: [
                param("Serum Iron", .numeric(0), "µg/dL", "M: 65–176, F: 50–170"),
                param("TIBC", .numeric(0), "µg/dL", "250–370"),
                param("Transferrin Saturation", .numeric(0), "%", "20–50"),
                param("Serum Ferritin", .numeric(0), "ng/mL", "M: 24–336, F: 11–307"),
                param("Transferrin", .numeric(0), "mg/dL", "200–360"),
            ]),
        ])
    }

    static func coagulationTemplate() -> LabReportTemplate {
        LabReportTemplate(panelName: "Coagulation Profile", reportedAt: Date(), sections: [
            LabReportSection(title: "Coagulation Tests", parameters: [
                param("PT", .numeric(0), "seconds", "11–14"),
                param("INR", .numeric(0), nil, "0.8–1.2 (therapeutic: 2.0–3.0)"),
                param("aPTT", .numeric(0), "seconds", "25–35"),
                param("Thrombin Time", .numeric(0), "seconds", "14–19"),
                param("Fibrinogen", .numeric(0), "mg/dL", "200–400"),
                param("D-Dimer", .numeric(0), "µg/mL FEU", "<0.5"),
            ]),
        ])
    }

    static func electrolytesTemplate() -> LabReportTemplate {
        LabReportTemplate(panelName: "Serum Electrolytes", reportedAt: Date(), sections: [
            LabReportSection(title: "Major Electrolytes", parameters: [
                param("Sodium (Na⁺)", .numeric(0), "mEq/L", "135–145"),
                param("Potassium (K⁺)", .numeric(0), "mEq/L", "3.5–5.1"),
                param("Chloride (Cl⁻)", .numeric(0), "mEq/L", "98–107"),
                param("Bicarbonate (HCO₃⁻)", .numeric(0), "mEq/L", "22–29"),
                param("Calcium (Ca²⁺)", .numeric(0), "mg/dL", "8.5–10.5"),
                param("Magnesium (Mg²⁺)", .numeric(0), "mg/dL", "1.7–2.2"),
                param("Phosphorus (PO₄)", .numeric(0), "mg/dL", "2.5–4.5"),
            ]),
        ])
    }

    static func cardiacTemplate() -> LabReportTemplate {
        LabReportTemplate(panelName: "Cardiac Markers", reportedAt: Date(), sections: [
            LabReportSection(title: "Cardiac Enzymes & Proteins", parameters: [
                param("Troponin I (hsTnI)", .numeric(0), "ng/L", "<16 (M), <12 (F)"),
                param("Troponin T (hsTnT)", .numeric(0), "ng/L", "<14"),
                param("CK-MB", .numeric(0), "U/L", "0–25"),
                param("Total CK", .numeric(0), "U/L", "M: 38–174, F: 26–140"),
                param("LDH", .numeric(0), "U/L", "135–225"),
                param("Myoglobin", .numeric(0), "µg/L", "M: 19–92, F: 12–76"),
            ]),
            LabReportSection(title: "Heart Failure Markers", parameters: [
                param("BNP", .numeric(0), "pg/mL", "<100"),
                param("NT-proBNP", .numeric(0), "pg/mL", "<125 (<75y), <450 (≥75y)"),
            ]),
        ])
    }

    static func crpEsrTemplate() -> LabReportTemplate {
        LabReportTemplate(panelName: "Inflammatory Markers (CRP / ESR)", reportedAt: Date(), sections: [
            LabReportSection(title: "Acute Phase Reactants", parameters: [
                param("CRP (C-Reactive Protein)", .numeric(0), "mg/L", "<5.0"),
                param("hs-CRP", .numeric(0), "mg/L", "<1.0 (low CV risk)"),
                param("ESR (Westergren)", .numeric(0), "mm/hr", "M: 0–15, F: 0–20"),
                param("Procalcitonin (PCT)", .numeric(0), "ng/mL", "<0.10"),
                param("IL-6", .numeric(0), "pg/mL", "<7.0"),
            ]),
        ])
    }

    static func cultureTemplate() -> LabReportTemplate {
        LabReportTemplate(panelName: "Blood Culture & Sensitivity", reportedAt: Date(), sections: [
            LabReportSection(title: "Culture Result", parameters: [
                param("Organism Grown", .text("No Growth"), nil, "No Growth"),
                param("Colony Count", .text("Nil"), "/mL", "Nil"),
                param("Gram Stain", .text("No organisms"), nil, "No organisms seen"),
            ]),
            LabReportSection(title: "Antibiotic Sensitivity", parameters: [
                param("Amoxicillin", .text("—"), nil, "Sensitive / Resistant / Intermediate"),
                param("Ciprofloxacin", .text("—"), nil, "Sensitive / Resistant / Intermediate"),
                param("Ceftriaxone", .text("—"), nil, "Sensitive / Resistant / Intermediate"),
                param("Meropenem", .text("—"), nil, "Sensitive / Resistant / Intermediate"),
                param("Vancomycin", .text("—"), nil, "Sensitive / Resistant / Intermediate"),
            ]),
        ])
    }

    static func vitaminTemplate() -> LabReportTemplate {
        LabReportTemplate(panelName: "Vitamin Profile", reportedAt: Date(), sections: [
            LabReportSection(title: "Fat-Soluble Vitamins", parameters: [
                param("25-OH Vitamin D3", .numeric(0), "ng/mL", "30–100 (Optimal: 40–80)"),
                param("Vitamin A (Retinol)", .numeric(0), "µg/dL", "30–65"),
                param("Vitamin E (α-Tocopherol)", .numeric(0), "mg/L", "5.5–17.0"),
            ]),
            LabReportSection(title: "Water-Soluble Vitamins", parameters: [
                param("Vitamin B12 (Cobalamin)", .numeric(0), "pg/mL", "200–900"),
                param("Folate (Folic Acid)", .numeric(0), "ng/mL", "3.1–17.5"),
                param("Vitamin B6 (Pyridoxine)", .numeric(0), "µg/L", "5–50"),
                param("Vitamin C (Ascorbic Acid)", .numeric(0), "mg/dL", "0.4–1.5"),
                param("Homocysteine", .numeric(0), "µmol/L", "5–15"),
            ]),
        ])
    }

    static func genericTemplate(testName: String) -> LabReportTemplate {
        LabReportTemplate(panelName: testName, reportedAt: Date(), sections: [
            LabReportSection(title: "Results", parameters: [
                param("Parameter 1", .numeric(0), nil, nil),
                param("Parameter 2", .numeric(0), nil, nil),
            ]),
        ])
    }

    // MARK: - Helper

    private static func param(
        _ name: String,
        _ value: LabParamValue,
        _ unit: String?,
        _ referenceRange: String?
    ) -> LabReportParameter {
        LabReportParameter(
            name: name,
            value: value,
            unit: unit,
            referenceRange: referenceRange,
            flag: .normal
        )
    }

    // MARK: - Post-decrypt Section Reorganization

    /// When a decoded template has a single flat "TEST RESULTS" / "Results" section,
    /// this function redistributes its parameters into the proper named sections defined
    /// by the panel library, matching parameters by name (case-insensitive fuzzy match).
    /// Already-sectioned templates are returned unchanged.
    static func reorganizeSections(
        _ template: LabReportTemplate,
        testName: String
    ) -> LabReportTemplate {
        // Only reorganize if the template looks "flat" (single generic section)
        let genericTitles = ["test results", "results", "result", "parameters", "all results", "test result"]
        guard template.sections.count == 1,
              let flatSection = template.sections.first,
              genericTitles.contains(flatSection.title.trimmingCharacters(in: .whitespaces).lowercased())
        else { return template }

        // Get the expected section structure from the panel library
        let panelTemplate = LabPanelLibrary.template(for: testName)
        guard panelTemplate.sections.count > 1 else { return template }

        var flatParams = flatSection.parameters  // all params to distribute
        var rebuiltSections: [LabReportSection] = []

        for panelSection in panelTemplate.sections {
            // Collect params that fuzzy-match any name in this panel section
            let sectionNames = Set(panelSection.parameters.map { $0.name.lowercased() })
            var matched: [LabReportParameter] = []
            var remaining: [LabReportParameter] = []

            for p in flatParams {
                let pLower = p.name.lowercased()
                // Accept if parameter name contains or is contained by a panel param name
                let hits = sectionNames.filter { panelName in
                    pLower.contains(panelName) || panelName.contains(pLower)
                }
                if hits.isEmpty {
                    remaining.append(p)
                } else {
                    matched.append(p)
                }
            }
            flatParams = remaining  // only unmatched params carry forward

            if !matched.isEmpty {
                rebuiltSections.append(LabReportSection(title: panelSection.title, parameters: matched))
            }
        }

        // Any leftover params go into an "Other" section
        if !flatParams.isEmpty {
            rebuiltSections.append(LabReportSection(title: "Other", parameters: flatParams))
        }

        // Fall back to original if nothing matched
        guard !rebuiltSections.isEmpty else { return template }

        var updated = template
        updated.sections = rebuiltSections
        return updated
    }
}

// MARK: - Prescription Lab Test Catalog

struct PrescriptionLabTestItem: Identifiable {
    let id = UUID()
    let name: String
    let category: String
    let hint: String?   // e.g. "Fasting required"
}

enum PrescriptionLabTestCatalog {

    static let all: [PrescriptionLabTestItem] = [
        // Blood Count
        .init(name: "Complete Blood Count (CBC)",         category: "Blood Count",    hint: nil),
        .init(name: "Peripheral Blood Smear",             category: "Blood Count",    hint: nil),
        .init(name: "Reticulocyte Count",                 category: "Blood Count",    hint: nil),
        .init(name: "ESR (Erythrocyte Sedimentation Rate)", category: "Blood Count",  hint: nil),

        // Metabolic
        .init(name: "Basic Metabolic Panel (BMP)",        category: "Metabolic",      hint: "Fasting required"),
        .init(name: "Comprehensive Metabolic Panel (CMP)", category: "Metabolic",     hint: "Fasting required"),
        .init(name: "Fasting Blood Glucose",              category: "Metabolic",      hint: "8–12 h fast"),
        .init(name: "HbA1c (Glycated Hemoglobin)",        category: "Metabolic",      hint: nil),
        .init(name: "Insulin Fasting",                    category: "Metabolic",      hint: "8–12 h fast"),
        .init(name: "OGTT (Glucose Tolerance Test)",      category: "Metabolic",      hint: "2-hour test"),

        // Lipids
        .init(name: "Lipid Panel",                        category: "Lipids",         hint: "10–12 h fast"),
        .init(name: "LDL Cholesterol",                    category: "Lipids",         hint: "Fasting required"),
        .init(name: "HDL Cholesterol",                    category: "Lipids",         hint: nil),
        .init(name: "Triglycerides",                      category: "Lipids",         hint: "10–12 h fast"),

        // Liver
        .init(name: "Liver Function Tests (LFT)",         category: "Liver",          hint: nil),
        .init(name: "GGT (Gamma-Glutamyl Transferase)",   category: "Liver",          hint: nil),
        .init(name: "Bilirubin (Total & Direct)",         category: "Liver",          hint: nil),
        .init(name: "Albumin (Serum)",                    category: "Liver",          hint: nil),

        // Kidney
        .init(name: "Kidney Function Tests (KFT)",        category: "Kidney",         hint: nil),
        .init(name: "Serum Creatinine",                   category: "Kidney",         hint: nil),
        .init(name: "Blood Urea Nitrogen (BUN)",          category: "Kidney",         hint: nil),
        .init(name: "eGFR",                               category: "Kidney",         hint: nil),
        .init(name: "Uric Acid",                          category: "Kidney",         hint: nil),

        // Thyroid
        .init(name: "TSH (Thyroid Stimulating Hormone)",  category: "Thyroid",        hint: nil),
        .init(name: "Free T3",                            category: "Thyroid",        hint: nil),
        .init(name: "Free T4",                            category: "Thyroid",        hint: nil),
        .init(name: "Anti-TPO Antibodies",                category: "Thyroid",        hint: nil),

        // Inflammation
        .init(name: "CRP (C-Reactive Protein)",           category: "Inflammation",   hint: nil),
        .init(name: "hs-CRP (High-Sensitivity CRP)",      category: "Inflammation",   hint: nil),
        .init(name: "Procalcitonin (PCT)",                 category: "Inflammation",   hint: nil),

        // Cardiac
        .init(name: "Troponin I",                         category: "Cardiac",        hint: nil),
        .init(name: "BNP / NT-proBNP",                   category: "Cardiac",        hint: nil),
        .init(name: "D-Dimer",                            category: "Cardiac",        hint: nil),
        .init(name: "CPK (Creatine Phosphokinase)",       category: "Cardiac",        hint: nil),

        // Coagulation
        .init(name: "PT/INR",                             category: "Coagulation",    hint: nil),
        .init(name: "aPTT",                               category: "Coagulation",    hint: nil),
        .init(name: "Platelet Count",                     category: "Coagulation",    hint: nil),

        // Hormones
        .init(name: "Testosterone (Total)",               category: "Hormones",       hint: "Morning sample"),
        .init(name: "FSH / LH",                           category: "Hormones",       hint: nil),
        .init(name: "Prolactin",                          category: "Hormones",       hint: nil),
        .init(name: "Cortisol (Morning)",                 category: "Hormones",       hint: "8–9 AM sample"),
        .init(name: "DHEA-S",                             category: "Hormones",       hint: nil),
        .init(name: "Beta-hCG (Pregnancy Test)",          category: "Hormones",       hint: nil),

        // Vitamins & Minerals
        .init(name: "Vitamin D (25-OH)",                  category: "Vitamins & Minerals", hint: nil),
        .init(name: "Vitamin B12",                        category: "Vitamins & Minerals", hint: nil),
        .init(name: "Folate (Serum)",                     category: "Vitamins & Minerals", hint: nil),
        .init(name: "Ferritin",                           category: "Vitamins & Minerals", hint: nil),
        .init(name: "Iron Studies (Serum Iron, TIBC)",    category: "Vitamins & Minerals", hint: nil),
        .init(name: "Magnesium (Serum)",                  category: "Vitamins & Minerals", hint: nil),
        .init(name: "Calcium (Serum)",                    category: "Vitamins & Minerals", hint: nil),
        .init(name: "Phosphorus (Serum)",                 category: "Vitamins & Minerals", hint: nil),

        // Urine
        .init(name: "Urinalysis (UA)",                    category: "Urine",          hint: "Midstream clean-catch"),
        .init(name: "Urine Culture & Sensitivity",        category: "Urine",          hint: "Midstream clean-catch"),
        .init(name: "24-hour Urine Protein",              category: "Urine",          hint: "24 h collection"),
        .init(name: "Microalbuminuria",                   category: "Urine",          hint: "Spot urine"),

        // Microbiology
        .init(name: "Blood Culture",                      category: "Microbiology",   hint: "Before antibiotics"),
        .init(name: "Throat Swab Culture",                category: "Microbiology",   hint: nil),
        .init(name: "Sputum Culture",                     category: "Microbiology",   hint: nil),
        .init(name: "Stool Culture",                      category: "Microbiology",   hint: nil),
        .init(name: "AFB Smear (TB Screen)",              category: "Microbiology",   hint: "Early morning sputum"),

        // Serology / Infections
        .init(name: "HIV Screening (ELISA/Combo)",        category: "Serology",       hint: "Consent required"),
        .init(name: "HBsAg (Hepatitis B Surface Antigen)", category: "Serology",      hint: nil),
        .init(name: "Anti-HCV (Hepatitis C Antibody)",    category: "Serology",       hint: nil),
        .init(name: "VDRL / RPR (Syphilis Screen)",       category: "Serology",       hint: nil),
        .init(name: "Dengue NS1 Antigen + IgM/IgG",      category: "Serology",       hint: nil),
        .init(name: "Malaria Rapid Test (RDT)",           category: "Serology",       hint: nil),
        .init(name: "Typhoid IgM (Widal / Tubex)",        category: "Serology",       hint: nil),
        .init(name: "COVID-19 RT-PCR",                    category: "Serology",       hint: "Nasopharyngeal swab"),

        // Tumor Markers
        .init(name: "PSA (Prostate Specific Antigen)",    category: "Tumor Markers",  hint: nil),
        .init(name: "AFP (Alpha-Fetoprotein)",            category: "Tumor Markers",  hint: nil),
        .init(name: "CEA (Carcinoembryonic Antigen)",     category: "Tumor Markers",  hint: nil),
        .init(name: "CA-125",                             category: "Tumor Markers",  hint: nil),
        .init(name: "CA 19-9",                            category: "Tumor Markers",  hint: nil),
    ]

    static let categories: [String] = {
        var seen = Set<String>()
        return all.compactMap { seen.insert($0.category).inserted ? $0.category : nil }
    }()

    static func search(_ query: String) -> [PrescriptionLabTestItem] {
        guard !query.isEmpty else { return [] }
        let q = query.lowercased()
        return all.filter {
            $0.name.lowercased().contains(q) || $0.category.lowercased().contains(q)
        }.prefix(8).map { $0 }
    }
}

// MARK: - Encryption Helpers

enum LabEncryptionHelper {

    /// JSON-encodes a RecipientKeyWrap → base64 string for DB storage
    static func encodeKeyWrap(_ wrap: RecipientKeyWrap) -> String? {
        guard let data = try? JSONEncoder().encode(wrap) else { return nil }
        return data.base64EncodedString()
    }

    /// Decodes a base64 RecipientKeyWrap string from DB
    static func decodeKeyWrap(_ string: String) -> RecipientKeyWrap? {
        guard let data = Data(base64Encoded: string) else { return nil }
        return try? JSONDecoder().decode(RecipientKeyWrap.self, from: data)
    }

    /// Converts LabReportTemplate → [LabResultParameter] for legacy summary column
    static func toLegacyParameters(_ template: LabReportTemplate) -> [LabResultParameter] {
        template.allParameters.map { param in
            LabResultParameter(
                testParameter: param.name,
                value: param.value.displayString,
                unit: param.unit,
                referenceRange: param.referenceRange,
                flag: param.flag.asLabResultFlag
            )
        }
    }

    /// Counts abnormal parameters across all sections
    static func abnormalCount(in template: LabReportTemplate) -> Int {
        template.allParameters.filter(\.flag.isAbnormal).count
    }
}
