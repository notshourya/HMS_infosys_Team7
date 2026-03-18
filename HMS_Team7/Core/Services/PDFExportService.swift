//
//  PDFExportService.swift
//  HMS
//
//  Hospital Management System — Medical-Grade PDF Export Service
//  Generates professional HTML→PDF documents for prescriptions &
//  lab reports using WKWebView.createPDF(). Inspired by real
//  clinical lab report formats (bordered tables, signature blocks,
//  page numbering). Shared via iOS share sheet.
//

import SwiftUI
import WebKit
import CoreImage.CIFilterBuiltins
import Combine
import os

// MARK: - PDF Document Types

enum PDFDocumentType {
    case prescription
    case labResult
    case medicalReport
    case appointmentSummary
}

// MARK: - Lab Result Entry (structured test parameter)

struct LabResultEntry: Codable {
    var parameter: String
    var method: String?
    var value: String
    var unit: String
    var referenceRange: String
    var flag: ResultFlagType

    enum ResultFlagType: String, Codable {
        case normal
        case low
        case high
        case critical
    }
}

// MARK: - Lab Result Section (group of parameters under a heading)

struct LabResultSection: Codable {
    var sectionName: String
    var entries: [LabResultEntry]
}

// MARK: - PDFExportService

@MainActor
class PDFExportService: ObservableObject {

    @Published var isGenerating: Bool = false
    @Published var lastGeneratedURL: URL?

    // Retained references for async PDF rendering (WKWebView.navigationDelegate is weak)
    private var _pdfWebView: WKWebView?
    private var _pdfDelegate: PDFNavigationDelegate?

    // Hospital branding constants
    private let hospitalName = "HMS Medical Centre"
    private let hospitalTagline = "Hospital Management System"
    private let hospitalAddress = "123 Healthcare Avenue, Medical District, HC 10001"
    private let hospitalPhone = "+1 (800) HMS-CARE"
    private let hospitalEmail = "records@hmsmedical.org"

    // ═══════════════════════════════════════════════
    // MARK: - Prescription PDF
    // ═══════════════════════════════════════════════

    /// Generate a medical-grade prescription PDF
    func generatePrescriptionPDF(
        prescription: HMSPrescription,
        patient: HMSPatient,
        doctor: HMSDoctor?,
        department: Department?,
        medicationOrders: [MedicationOrder] = [],
        linkedLabTests: [HMSLabTest] = []
    ) async -> URL? {
        isGenerating = true
        defer { isGenerating = false }

        // Parse structured data
        var structuredMeds: [[String: Any]] = []
        var structuredLabTests: [[String: Any]] = []
        var doctorNotes: String = ""

        doctorNotes = prescription.doctorNotes ?? ""
        structuredMeds = prescription.medications.map { med in
            var d: [String: Any] = [
                "name": med.medicationName,
                "dosage": med.dosage,
                "frequency": med.frequency,
            ]
            if let v = med.durationDays    { d["durationDays"] = v }
            if let v = med.totalQuantity   { d["quantity"] = v }
            if let v = med.instructions    { d["instructions"] = v }
            return d
        }
        structuredLabTests = prescription.labTests.map { test in
            var d: [String: Any] = ["name": test.testName]
            if let v = test.instructions { d["instructions"] = v }
            return d
        }

        let doctorName = doctor?.fullName ?? "Doctor"
        let doctorDesignation = doctor?.designation ?? ""
        let doctorRegNo = doctor?.registrationNumber ?? ""
        let departmentName = department?.name ?? "General Medicine"
        let dateStr = prescription.createdAt.formatted(date: .abbreviated, time: .omitted)
        let validStr = prescription.validUntil.formatted(date: .abbreviated, time: .omitted)
        let rxId = String(prescription.id.uuidString.prefix(8)).uppercased()
        let qrDataURI = generateQRCodeDataURI("HMS-RX:\(prescription.id.uuidString)")

        // Build medication rows HTML
        var medsHTML = ""
        if !structuredMeds.isEmpty {
            for (i, med) in structuredMeds.enumerated() {
                let name = med["name"] as? String ?? "—"
                let dosage = med["dosage"] as? String ?? "—"
                let frequency = med["frequency"] as? String ?? "—"
                let durationDays = med["durationDays"] as? Int
                let duration = durationDays != nil ? "\(durationDays!) days" : "—"
                let quantity = med["quantity"] as? Int
                let instructions = med["instructions"] as? String ?? ""
                let qtyStr = quantity != nil ? "×\(quantity!)" : "—"

                medsHTML += """
                <tr>
                    <td class="med-num">\(i + 1)</td>
                    <td class="med-name">
                        \(escapeHTML(name))
                        \(instructions.isEmpty ? "" : "<div class=\"med-instructions\">\(escapeHTML(instructions))</div>")
                    </td>
                    <td class="med-cell">\(escapeHTML(dosage))</td>
                    <td class="med-cell">\(escapeHTML(frequency))</td>
                    <td class="med-cell">\(escapeHTML(duration))</td>
                    <td class="med-cell">\(escapeHTML(qtyStr))</td>
                </tr>
                """
            }
        } else {
            // Fallback to medication orders
            let orders = medicationOrders.filter { $0.prescriptionId == prescription.id }
            for (i, order) in orders.enumerated() {
                medsHTML += """
                <tr>
                    <td class="med-num">\(i + 1)</td>
                    <td class="med-name">\(escapeHTML(order.medicationName))</td>
                    <td class="med-cell">—</td>
                    <td class="med-cell">—</td>
                    <td class="med-cell">—</td>
                    <td class="med-cell">×\(order.quantityOrdered)</td>
                </tr>
                """
            }
        }

        if medsHTML.isEmpty {
            medsHTML = """
            <tr><td colspan="6" class="empty-row">No medications prescribed</td></tr>
            """
        }

        // Build lab tests HTML
        var labTestsHTML = ""
        let allLabTests: [(String, String, String)] = structuredLabTests.map { test in
            (test["name"] as? String ?? "Unknown",
             test["type"] as? String ?? "",
             test["instructions"] as? String ?? "")
        }
        let additionalLinked = linkedLabTests.filter { lt in
            !structuredLabTests.contains(where: { ($0["name"] as? String) == lt.testName })
        }.map { ($0.testName, $0.collectionType.rawValue, "") }

        let combinedLabs = allLabTests + additionalLinked
        if !combinedLabs.isEmpty {
            labTestsHTML = """
            <div class="section-block">
                <div class="section-title">INVESTIGATIONS ORDERED</div>
                <table class="lab-orders-table">
                    <thead><tr>
                        <th style="width: 30px;">#</th>
                        <th>Test Name</th>
                        <th style="width: 100px;">Type</th>
                        <th>Instructions</th>
                    </tr></thead>
                    <tbody>
            """
            for (i, lab) in combinedLabs.enumerated() {
                labTestsHTML += """
                    <tr>
                        <td>\(i + 1)</td>
                        <td>\(escapeHTML(lab.0))</td>
                        <td>\(escapeHTML(lab.1.capitalized))</td>
                        <td class="lab-instr">\(lab.2.isEmpty ? "—" : escapeHTML(lab.2))</td>
                    </tr>
                """
            }
            labTestsHTML += "</tbody></table></div>"
        }

        // Version badge
        let versionBadge = prescription.version > 1
            ? "<span class=\"version-badge\">v\(prescription.version) — Amended</span>"
            : "<span class=\"version-badge version-original\">Original</span>"

        let html = """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=595, initial-scale=1.0">
        <style>
            @page {
                size: A4;
                margin: 0;
            }
            * { margin: 0; padding: 0; box-sizing: border-box; }
            body {
                font-family: -apple-system, 'Helvetica Neue', Arial, sans-serif;
                font-size: 9pt;
                color: #1a1a1a;
                background: white;
                padding: 0;
                -webkit-print-color-adjust: exact;
            }
            .page {
                width: 100%;
                min-height: 100%;
                padding: 28pt 36pt 60pt 36pt;
                position: relative;
            }

            /* ── Letterhead ── */
            .letterhead {
                display: flex;
                align-items: center;
                justify-content: space-between;
                padding-bottom: 10pt;
                border-bottom: 2.5pt solid #1a5276;
            }
            .hospital-logo {
                width: 52pt;
                height: 52pt;
                background: linear-gradient(135deg, #1a5276, #2980b9);
                border-radius: 8pt;
                display: flex;
                align-items: center;
                justify-content: center;
                color: white;
                font-size: 22pt;
                font-weight: 700;
                flex-shrink: 0;
            }
            .hospital-info {
                flex: 1;
                text-align: center;
                padding: 0 12pt;
            }
            .hospital-name {
                font-size: 15pt;
                font-weight: 700;
                color: #1a5276;
                letter-spacing: 1pt;
            }
            .hospital-tagline {
                font-size: 7.5pt;
                color: #666;
                margin-top: 2pt;
                letter-spacing: 0.5pt;
            }
            .hospital-contact {
                font-size: 6.5pt;
                color: #888;
                margin-top: 3pt;
            }
            .rx-symbol {
                font-size: 36pt;
                font-weight: 700;
                color: #1a5276;
                opacity: 0.2;
                flex-shrink: 0;
                width: 52pt;
                text-align: center;
            }

            /* ── Document Title ── */
            .doc-title-bar {
                background: #1a5276;
                color: white;
                text-align: center;
                padding: 6pt 0;
                font-size: 11pt;
                font-weight: 700;
                letter-spacing: 2pt;
                margin-top: 10pt;
            }

            /* ── Patient / Doctor Info Grid ── */
            .info-grid {
                display: grid;
                grid-template-columns: 1fr 1fr;
                gap: 0;
                border: 1pt solid #ccc;
                margin-top: 10pt;
                font-size: 8pt;
            }
            .info-cell {
                padding: 5pt 8pt;
                border-bottom: 0.5pt solid #e0e0e0;
            }
            .info-cell:nth-child(odd) {
                border-right: 0.5pt solid #e0e0e0;
            }
            .info-label {
                font-weight: 700;
                color: #555;
                font-size: 6.5pt;
                text-transform: uppercase;
                letter-spacing: 0.3pt;
            }
            .info-value {
                color: #1a1a1a;
                margin-top: 1pt;
                font-size: 8.5pt;
            }

            /* ── Section Titles ── */
            .section-block { margin-top: 14pt; }
            .section-title {
                font-size: 9pt;
                font-weight: 700;
                color: #1a5276;
                border-bottom: 1.5pt solid #1a5276;
                padding-bottom: 3pt;
                margin-bottom: 6pt;
                letter-spacing: 0.8pt;
            }

            /* ── Medications Table ── */
            .meds-table {
                width: 100%;
                border-collapse: collapse;
                font-size: 8pt;
                margin-top: 4pt;
            }
            .meds-table thead th {
                background: #f0f4f8;
                font-weight: 700;
                font-size: 7pt;
                text-transform: uppercase;
                letter-spacing: 0.3pt;
                color: #444;
                padding: 5pt 6pt;
                text-align: left;
                border: 0.5pt solid #ccc;
            }
            .meds-table tbody td {
                padding: 5pt 6pt;
                border: 0.5pt solid #ddd;
                vertical-align: top;
            }
            .med-num {
                text-align: center;
                font-weight: 600;
                color: #1a5276;
                width: 24pt;
            }
            .med-name { font-weight: 600; }
            .med-instructions {
                font-size: 7pt;
                color: #666;
                font-style: italic;
                margin-top: 2pt;
                padding-left: 4pt;
                border-left: 1.5pt solid #ddd;
            }
            .med-cell { text-align: center; }
            .empty-row {
                text-align: center;
                color: #999;
                font-style: italic;
                padding: 12pt;
            }

            /* ── Doctor Notes ── */
            .notes-block {
                margin-top: 14pt;
                padding: 8pt 10pt;
                background: #f9fafb;
                border: 0.5pt solid #e0e0e0;
                border-left: 3pt solid #1a5276;
                font-size: 8pt;
                line-height: 1.5;
                color: #333;
            }
            .notes-label {
                font-weight: 700;
                font-size: 7pt;
                color: #1a5276;
                text-transform: uppercase;
                letter-spacing: 0.5pt;
                margin-bottom: 4pt;
            }

            /* ── Lab Orders Table ── */
            .lab-orders-table {
                width: 100%;
                border-collapse: collapse;
                font-size: 8pt;
                margin-top: 4pt;
            }
            .lab-orders-table th {
                background: #f0f4f8;
                font-weight: 700;
                font-size: 7pt;
                text-transform: uppercase;
                padding: 4pt 6pt;
                text-align: left;
                border: 0.5pt solid #ccc;
                color: #444;
            }
            .lab-orders-table td {
                padding: 4pt 6pt;
                border: 0.5pt solid #ddd;
            }
            .lab-instr { font-size: 7pt; color: #666; font-style: italic; }

            /* ── Signature Block ── */
            .signature-row {
                display: flex;
                justify-content: space-between;
                margin-top: 40pt;
                padding-top: 0;
            }
            .signature-col {
                text-align: center;
                width: 45%;
            }
            .sig-line {
                border-top: 1pt solid #333;
                margin-top: 36pt;
                padding-top: 4pt;
            }
            .sig-name { font-weight: 700; font-size: 8.5pt; }
            .sig-title { font-size: 7pt; color: #666; }
            .sig-reg { font-size: 6.5pt; color: #888; margin-top: 1pt; }

            /* ── QR + Footer ── */
            .footer-row {
                display: flex;
                align-items: flex-end;
                justify-content: space-between;
                margin-top: 20pt;
                padding-top: 8pt;
                border-top: 0.5pt solid #ddd;
            }
            .qr-block { text-align: center; }
            .qr-block img { width: 56pt; height: 56pt; }
            .qr-label { font-size: 5.5pt; color: #999; margin-top: 2pt; }
            .footer-text {
                font-size: 6pt;
                color: #aaa;
                text-align: right;
                line-height: 1.6;
            }
            .validity-badge {
                display: inline-block;
                background: #e8f5e9;
                color: #2e7d32;
                font-size: 7pt;
                font-weight: 600;
                padding: 2pt 6pt;
                border-radius: 3pt;
            }
            .validity-expired {
                background: #fbe9e7;
                color: #c62828;
            }
            .version-badge {
                display: inline-block;
                background: #fff3e0;
                color: #e65100;
                font-size: 6.5pt;
                font-weight: 600;
                padding: 1.5pt 5pt;
                border-radius: 2pt;
                margin-left: 6pt;
            }
            .version-original {
                background: #e8f5e9;
                color: #2e7d32;
            }
            .confidential-watermark {
                position: absolute;
                top: 50%;
                left: 50%;
                transform: translate(-50%, -50%) rotate(-35deg);
                font-size: 64pt;
                font-weight: 700;
                color: rgba(0,0,0,0.03);
                letter-spacing: 8pt;
                pointer-events: none;
                white-space: nowrap;
            }
        </style>
        </head>
        <body>
        <div class="page">
            <div class="confidential-watermark">CONFIDENTIAL</div>

            <!-- Letterhead -->
            <div class="letterhead">
                <div class="hospital-logo">H</div>
                <div class="hospital-info">
                    <div class="hospital-name">\(escapeHTML(hospitalName))</div>
                    <div class="hospital-tagline">\(escapeHTML(hospitalTagline))</div>
                    <div class="hospital-contact">\(escapeHTML(hospitalAddress)) · \(escapeHTML(hospitalPhone))</div>
                </div>
                <div class="rx-symbol">℞</div>
            </div>

            <!-- Title Bar -->
            <div class="doc-title-bar">PRESCRIPTION \(versionBadge)</div>

            <!-- Patient / Doctor Info -->
            <div class="info-grid">
                <div class="info-cell">
                    <div class="info-label">Patient Name</div>
                    <div class="info-value">\(escapeHTML(patient.fullName))</div>
                </div>
                <div class="info-cell">
                    <div class="info-label">Prescribing Doctor</div>
                    <div class="info-value">Dr. \(escapeHTML(doctorName)) \(doctorDesignation.isEmpty ? "" : "(\(escapeHTML(doctorDesignation)))")</div>
                </div>
                <div class="info-cell">
                    <div class="info-label">Age / Gender</div>
                    <div class="info-value">\(patient.age) yrs / \(escapeHTML(patient.gender))</div>
                </div>
                <div class="info-cell">
                    <div class="info-label">Department</div>
                    <div class="info-value">\(escapeHTML(departmentName))</div>
                </div>
                <div class="info-cell">
                    <div class="info-label">Blood Type</div>
                    <div class="info-value">\(escapeHTML(patient.bloodType ?? "—"))</div>
                </div>
                <div class="info-cell">
                    <div class="info-label">Prescription Date</div>
                    <div class="info-value">\(escapeHTML(dateStr))</div>
                </div>
                <div class="info-cell">
                    <div class="info-label">Rx ID</div>
                    <div class="info-value">\(rxId)</div>
                </div>
                <div class="info-cell">
                    <div class="info-label">Valid Until</div>
                    <div class="info-value">
                        \(escapeHTML(validStr))
                        \(prescription.status == .expired
                            ? "<span class=\"validity-badge validity-expired\">EXPIRED</span>"
                            : "<span class=\"validity-badge\">ACTIVE</span>")
                    </div>
                </div>
            </div>

            <!-- Medications -->
            <div class="section-block">
                <div class="section-title">℞ MEDICATIONS</div>
                <table class="meds-table">
                    <thead><tr>
                        <th style="width: 24pt;">#</th>
                        <th>Medication</th>
                        <th style="width: 56pt;">Dosage</th>
                        <th style="width: 72pt;">Frequency</th>
                        <th style="width: 56pt;">Duration</th>
                        <th style="width: 36pt;">Qty</th>
                    </tr></thead>
                    <tbody>
                        \(medsHTML)
                    </tbody>
                </table>
            </div>

            <!-- Doctor Notes -->
            \(doctorNotes.isEmpty ? "" : """
            <div class="notes-block">
                <div class="notes-label">Clinical Notes</div>
                \(escapeHTML(doctorNotes))
            </div>
            """)

            <!-- Lab Tests Ordered -->
            \(labTestsHTML)

            <!-- Signature Block -->
            <div class="signature-row">
                <div class="signature-col">
                    <div class="sig-line">
                        <div class="sig-name">Dr. \(escapeHTML(doctorName))</div>
                        <div class="sig-title">\(escapeHTML(doctorDesignation))</div>
                        \(doctorRegNo.isEmpty ? "" : "<div class=\"sig-reg\">Reg. No: \(escapeHTML(doctorRegNo))</div>")
                    </div>
                </div>
                <div class="signature-col">
                    <div class="sig-line">
                        <div class="sig-name">Pharmacist</div>
                        <div class="sig-title">Dispensing Verification</div>
                    </div>
                </div>
            </div>

            <!-- QR + Footer -->
            <div class="footer-row">
                <div class="qr-block">
                    <img src="\(qrDataURI)" alt="QR" />
                    <div class="qr-label">Scan to verify</div>
                </div>
                <div class="footer-text">
                    Generated on \(escapeHTML(Date().formatted(date: .abbreviated, time: .shortened)))<br/>
                    This is a computer-generated document.<br/>
                    All health data processed on-device. Privacy protected under HMS encryption policy.
                </div>
            </div>
        </div>
        </body>
        </html>
        """

        return await renderHTMLToPDF(html: html, filename: "Prescription_\(rxId)")
    }

    // ═══════════════════════════════════════════════
    // MARK: - Lab Report PDF (SRM-Inspired)
    // ═══════════════════════════════════════════════

    /// Generate a medical-grade lab report PDF inspired by clinical hospital formats
    func generateLabResultPDF(
        labTest: HMSLabTest,
        patient: HMSPatient,
        doctor: HMSDoctor?,
        department: Department?,
        resultSections: [LabResultSection] = []
    ) async -> URL? {
        isGenerating = true
        defer { isGenerating = false }

        let doctorName = doctor?.fullName ?? "Doctor"
        let doctorDesignation = doctor?.designation ?? ""
        let departmentName = department?.name ?? "Pathology"
        let dateStr = labTest.scheduledDate.formatted(date: .abbreviated, time: .omitted)
        let reportId = String(labTest.id.uuidString.prefix(8)).uppercased()
        let qrDataURI = generateQRCodeDataURI("HMS-LAB:\(labTest.id.uuidString)")
        let collectionStr = labTest.collectionType == .home ? "Home Collection" : "Lab Visit"
        let statusStr = labTest.status.rawValue.replacingOccurrences(of: "_", with: " ").capitalized

        // Build mock/real result rows if we have sections
        let sections = resultSections.isEmpty ? sampleResultSections(for: labTest.testName) : resultSections

        var resultsHTML = ""
        for section in sections {
            // Section header row
            resultsHTML += """
            <tr class="section-header-row">
                <td colspan="5">\(escapeHTML(section.sectionName))</td>
            </tr>
            """
            for entry in section.entries {
                let isAbnormal = entry.flag != .normal
                let flagClass = isAbnormal ? "abnormal" : ""
                let flagSymbol: String
                switch entry.flag {
                case .normal: flagSymbol = ""
                case .high: flagSymbol = " ↑"
                case .low: flagSymbol = " ↓"
                case .critical: flagSymbol = " ⚠︎"
                }
                resultsHTML += """
                <tr class="\(flagClass)">
                    <td class="param-name">\(escapeHTML(entry.parameter))</td>
                    <td class="method-cell">\(escapeHTML(entry.method ?? "—"))</td>
                    <td class="result-cell">\(escapeHTML(entry.value))\(flagSymbol)</td>
                    <td class="range-cell">\(escapeHTML(entry.referenceRange))</td>
                    <td class="unit-cell">\(escapeHTML(entry.unit))</td>
                </tr>
                """
            }
        }

        let html = """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=595, initial-scale=1.0">
        <style>
            @page {
                size: A4;
                margin: 0;
            }
            * { margin: 0; padding: 0; box-sizing: border-box; }
            body {
                font-family: -apple-system, 'Helvetica Neue', Arial, sans-serif;
                font-size: 8.5pt;
                color: #1a1a1a;
                background: white;
                -webkit-print-color-adjust: exact;
            }
            .page {
                width: 100%;
                min-height: 100%;
                padding: 24pt 32pt 56pt 32pt;
                position: relative;
            }

            /* ── Letterhead ── */
            .letterhead {
                display: flex;
                align-items: center;
                gap: 10pt;
                padding-bottom: 6pt;
            }
            .hospital-logo {
                width: 48pt;
                height: 48pt;
                background: linear-gradient(135deg, #0d6b4e, #1a9e72);
                border-radius: 6pt;
                display: flex;
                align-items: center;
                justify-content: center;
                color: white;
                font-size: 20pt;
                font-weight: 700;
                flex-shrink: 0;
            }
            .hospital-info-center {
                flex: 1;
                text-align: center;
            }
            .hospital-name {
                font-size: 14pt;
                font-weight: 700;
                color: #0d6b4e;
                letter-spacing: 1.5pt;
            }
            .hospital-tagline {
                font-size: 7pt;
                color: #666;
                margin-top: 1pt;
            }
            .hospital-contact {
                font-size: 6pt;
                color: #888;
                margin-top: 2pt;
            }
            .lab-seal {
                width: 48pt;
                height: 48pt;
                border: 2pt solid #0d6b4e;
                border-radius: 50%;
                display: flex;
                align-items: center;
                justify-content: center;
                flex-shrink: 0;
            }
            .lab-seal-text {
                font-size: 5.5pt;
                font-weight: 700;
                color: #0d6b4e;
                text-align: center;
                line-height: 1.2;
            }
            .double-line {
                border-top: 2pt solid #0d6b4e;
                border-bottom: 0.5pt solid #0d6b4e;
                height: 4pt;
                margin-top: 4pt;
            }

            /* ── Report Titles ── */
            .report-title {
                text-align: center;
                font-size: 10.5pt;
                font-weight: 700;
                color: #1a1a1a;
                margin-top: 10pt;
                letter-spacing: 1pt;
            }
            .report-subtitle {
                text-align: center;
                font-size: 8pt;
                font-weight: 700;
                color: #444;
                margin-top: 2pt;
                letter-spacing: 0.5pt;
            }

            /* ── Patient Info Grid ── */
            .patient-grid {
                display: grid;
                grid-template-columns: 1fr 1fr 1fr;
                border: 1pt solid #333;
                margin-top: 10pt;
                font-size: 7.5pt;
            }
            .pg-cell {
                padding: 4pt 6pt;
                border-bottom: 0.5pt solid #ccc;
                border-right: 0.5pt solid #ccc;
            }
            .pg-cell:nth-child(3n) { border-right: none; }
            .pg-label {
                font-weight: 700;
                color: #555;
                font-size: 6.5pt;
            }
            .pg-value {
                font-size: 8pt;
                margin-top: 1pt;
            }

            /* ── Results Table ── */
            .results-table {
                width: 100%;
                border-collapse: collapse;
                margin-top: 12pt;
                font-size: 7.5pt;
            }
            .results-table thead th {
                background: #f5f5f5;
                font-weight: 700;
                font-size: 7pt;
                text-transform: uppercase;
                letter-spacing: 0.3pt;
                color: #333;
                padding: 5pt 6pt;
                text-align: left;
                border: 1pt solid #999;
            }
            .results-table tbody td {
                padding: 4pt 6pt;
                border: 0.5pt solid #bbb;
                border-left: 1pt solid #999;
                border-right: 1pt solid #999;
            }
            .results-table tbody tr:last-child td {
                border-bottom: 1pt solid #999;
            }
            .section-header-row td {
                background: #eef3f0;
                font-weight: 700;
                font-size: 7.5pt;
                color: #0d6b4e;
                padding: 4pt 6pt;
                border: 1pt solid #999;
                letter-spacing: 0.3pt;
            }
            .param-name { font-weight: 500; padding-left: 10pt !important; }
            .method-cell { color: #666; font-size: 7pt; }
            .result-cell { font-weight: 600; text-align: center; }
            .range-cell { font-size: 7pt; color: #555; text-align: center; }
            .unit-cell { font-size: 7pt; color: #555; text-align: center; }
            tr.abnormal .result-cell {
                color: #c62828;
                font-weight: 700;
            }
            tr.abnormal .param-name::after {
                content: " *";
                color: #c62828;
                font-weight: 700;
            }

            /* ── Abnormal Note ── */
            .abnormal-note {
                margin-top: 6pt;
                font-size: 6.5pt;
                color: #c62828;
                font-style: italic;
            }

            /* ── Specimen Info ── */
            .specimen-bar {
                display: flex;
                gap: 24pt;
                margin-top: 8pt;
                padding: 4pt 6pt;
                background: #fafafa;
                border: 0.5pt solid #ddd;
                font-size: 7pt;
            }
            .specimen-label { font-weight: 700; color: #555; }
            .specimen-value { color: #1a1a1a; }

            /* ── Signature Block ── */
            .sig-row {
                display: flex;
                justify-content: space-between;
                margin-top: 36pt;
            }
            .sig-col {
                text-align: center;
                width: 30%;
            }
            .sig-line-lab {
                border-top: 1pt solid #333;
                margin-top: 30pt;
                padding-top: 3pt;
            }
            .sig-name { font-weight: 700; font-size: 8pt; }
            .sig-title { font-size: 6.5pt; color: #666; }

            /* ── Footer ── */
            .footer-bar {
                display: flex;
                align-items: flex-end;
                justify-content: space-between;
                margin-top: 16pt;
                padding-top: 6pt;
                border-top: 1pt solid #999;
            }
            .qr-block { text-align: center; }
            .qr-block img { width: 48pt; height: 48pt; }
            .qr-label { font-size: 5pt; color: #999; margin-top: 1pt; }
            .footer-text {
                font-size: 5.5pt;
                color: #aaa;
                text-align: right;
                line-height: 1.6;
            }
            .page-number {
                text-align: center;
                font-size: 6pt;
                color: #999;
                margin-top: 8pt;
            }
            .confidential-watermark {
                position: absolute;
                top: 50%;
                left: 50%;
                transform: translate(-50%, -50%) rotate(-35deg);
                font-size: 60pt;
                font-weight: 700;
                color: rgba(0,0,0,0.025);
                letter-spacing: 8pt;
                pointer-events: none;
                white-space: nowrap;
            }
        </style>
        </head>
        <body>
        <div class="page">
            <div class="confidential-watermark">CONFIDENTIAL</div>

            <!-- Letterhead -->
            <div class="letterhead">
                <div class="hospital-logo">H</div>
                <div class="hospital-info-center">
                    <div class="hospital-name">\(escapeHTML(hospitalName))</div>
                    <div class="hospital-tagline">\(escapeHTML(hospitalTagline))</div>
                    <div class="hospital-contact">\(escapeHTML(hospitalAddress)) · \(escapeHTML(hospitalPhone))</div>
                </div>
                <div class="lab-seal">
                    <div class="lab-seal-text">CENTRAL<br/>LAB</div>
                </div>
            </div>
            <div class="double-line"></div>

            <!-- Report Titles -->
            <div class="report-title">CENTRAL LABORATORY REPORT</div>
            <div class="report-subtitle">DIAGNOSTIC DIVISION — \(escapeHTML(departmentName.uppercased())) REPORT</div>

            <!-- Patient Info Grid -->
            <div class="patient-grid">
                <div class="pg-cell">
                    <div class="pg-label">Patient Name</div>
                    <div class="pg-value">\(escapeHTML(patient.fullName))</div>
                </div>
                <div class="pg-cell">
                    <div class="pg-label">Age / Gender</div>
                    <div class="pg-value">\(patient.age) Yrs / \(escapeHTML(patient.gender))</div>
                </div>
                <div class="pg-cell">
                    <div class="pg-label">Blood Type</div>
                    <div class="pg-value">\(escapeHTML(patient.bloodType ?? "—"))</div>
                </div>
                <div class="pg-cell">
                    <div class="pg-label">Patient ID</div>
                    <div class="pg-value">\(String(patient.id.uuidString.prefix(8)).uppercased())</div>
                </div>
                <div class="pg-cell">
                    <div class="pg-label">Referred By</div>
                    <div class="pg-value">Dr. \(escapeHTML(doctorName))\(doctorDesignation.isEmpty ? "" : ", \(escapeHTML(doctorDesignation))")</div>
                </div>
                <div class="pg-cell">
                    <div class="pg-label">Department</div>
                    <div class="pg-value">\(escapeHTML(departmentName))</div>
                </div>
                <div class="pg-cell">
                    <div class="pg-label">Lab No.</div>
                    <div class="pg-value">\(reportId)</div>
                </div>
                <div class="pg-cell">
                    <div class="pg-label">Collection Date</div>
                    <div class="pg-value">\(escapeHTML(dateStr))</div>
                </div>
                <div class="pg-cell">
                    <div class="pg-label">Report Date</div>
                    <div class="pg-value">\(Date().formatted(date: .abbreviated, time: .omitted))</div>
                </div>
            </div>

            <!-- Specimen Info -->
            <div class="specimen-bar">
                <div><span class="specimen-label">Specimen: </span><span class="specimen-value">\(labTest.testName.contains("Blood") || labTest.testName.contains("CBC") || labTest.testName.contains("Lipid") || labTest.testName.contains("HbA1c") ? "Whole Blood (EDTA)" : "Serum")</span></div>
                <div><span class="specimen-label">Collection: </span><span class="specimen-value">\(escapeHTML(collectionStr))</span></div>
                <div><span class="specimen-label">Status: </span><span class="specimen-value">\(escapeHTML(statusStr))</span></div>
            </div>

            <!-- Results Table -->
            <table class="results-table">
                <thead>
                    <tr>
                        <th style="width: 35%;">Examination Name</th>
                        <th style="width: 15%;">Method</th>
                        <th style="width: 15%;">Result</th>
                        <th style="width: 20%;">Reference Range</th>
                        <th style="width: 15%;">Unit</th>
                    </tr>
                </thead>
                <tbody>
                    \(resultsHTML)
                </tbody>
            </table>

            <div class="abnormal-note">* Values marked with an asterisk are outside the normal reference range.</div>

            <!-- Signature Block (3-column like SRM) -->
            <div class="sig-row">
                <div class="sig-col">
                    <div class="sig-line-lab">
                        <div class="sig-name">Lab Technician</div>
                        <div class="sig-title">Medical Laboratory Technology</div>
                    </div>
                </div>
                <div class="sig-col">
                    <div class="sig-line-lab">
                        <div class="sig-name">Verified By</div>
                        <div class="sig-title">Quality Assurance</div>
                    </div>
                </div>
                <div class="sig-col">
                    <div class="sig-line-lab">
                        <div class="sig-name">Pathologist</div>
                        <div class="sig-title">Head of Laboratory</div>
                    </div>
                </div>
            </div>

            <!-- Footer -->
            <div class="footer-bar">
                <div class="qr-block">
                    <img src="\(qrDataURI)" alt="QR" />
                    <div class="qr-label">Scan to verify</div>
                </div>
                <div class="footer-text">
                    Generated on \(escapeHTML(Date().formatted(date: .abbreviated, time: .shortened)))<br/>
                    This is a computer-generated report and does not require a physical signature.<br/>
                    All health data processed on-device. Privacy protected under HMS encryption policy.
                </div>
            </div>

            <div class="page-number">Page 1 of 1</div>
        </div>
        </body>
        </html>
        """

        return await renderHTMLToPDF(html: html, filename: "LabReport_\(reportId)")
    }

    // ═══════════════════════════════════════════════
    // MARK: - Appointment Summary PDF
    // ═══════════════════════════════════════════════

    func generateAppointmentSummaryPDF(
        appointment: HMSAppointment,
        patientName: String,
        doctorName: String,
        departmentName: String
    ) -> URL? {
        isGenerating = true
        defer { isGenerating = false }

        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792))

        let data = renderer.pdfData { context in
            context.beginPage()
            let pageRect = context.pdfContextBounds

            drawHeader(in: pageRect, context: context)

            drawCenteredText(
                "APPOINTMENT SUMMARY",
                at: CGPoint(x: pageRect.midX, y: 100),
                font: .systemFont(ofSize: 18, weight: .bold),
                color: .systemPurple
            )

            var yOffset: CGFloat = 140

            drawLabelValue("Patient:", value: patientName, at: CGPoint(x: 40, y: yOffset))
            drawLabelValue("Doctor:", value: doctorName, at: CGPoint(x: 320, y: yOffset))
            yOffset += 25
            drawLabelValue("Department:", value: departmentName, at: CGPoint(x: 40, y: yOffset))
            drawLabelValue("Status:", value: appointment.status.displayName, at: CGPoint(x: 320, y: yOffset))
            yOffset += 25
            drawLabelValue("Scheduled:", value: appointment.scheduledAt.formatted(date: .abbreviated, time: .shortened), at: CGPoint(x: 40, y: yOffset))
            drawLabelValue("Time Slot:", value: appointment.timeSlot, at: CGPoint(x: 320, y: yOffset))

            yOffset += 35
            drawLine(from: CGPoint(x: 40, y: yOffset), to: CGPoint(x: 572, y: yOffset), color: .systemGray4)
            yOffset += 20

            if let reason = appointment.reasonText {
                drawLabelValue("Notes:", value: reason, at: CGPoint(x: 40, y: yOffset), maxWidth: 530)
            }

            drawFooter(in: pageRect, context: context)
        }

        return savePDF(data: data, filename: "Appointment_\(appointment.id.uuidString.prefix(8))")
    }

    // ═══════════════════════════════════════════════
    // MARK: - Share Sheet
    // ═══════════════════════════════════════════════

    /// Present the iOS share sheet for a PDF URL
    func sharePDF(url: URL) {
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let window = scene.windows.first,
              let rootVC = window.rootViewController else { return }

        let activityVC = UIActivityViewController(
            activityItems: [url],
            applicationActivities: nil
        )

        if let popover = activityVC.popoverPresentationController {
            popover.sourceView = rootVC.view
            popover.sourceRect = CGRect(x: rootVC.view.bounds.midX, y: rootVC.view.bounds.midY, width: 0, height: 0)
            popover.permittedArrowDirections = []
        }

        rootVC.present(activityVC, animated: true)
    }

    // ═══════════════════════════════════════════════
    // MARK: - HTML → PDF Renderer
    // ═══════════════════════════════════════════════

    /// Render HTML string to PDF using WKWebView (async to avoid main-thread deadlock)
    private func renderHTMLToPDF(html: String, filename: String) async -> URL? {
        await withCheckedContinuation { continuation in
            let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 595, height: 842))
            self._pdfWebView = webView

            let delegate = PDFNavigationDelegate { [weak self] in
                let pdfConfig = WKPDFConfiguration()
                pdfConfig.rect = CGRect(x: 0, y: 0, width: 595, height: 842) // A4 at 72dpi

                webView.createPDF(configuration: pdfConfig) { result in
                    let url: URL?
                    switch result {
                    case .success(let data):
                        url = self?.savePDF(data: data, filename: filename)
                    case .failure(let error):
                        Logger.pdf.error("HTML→PDF failed: \(error)")
                        url = nil
                    }
                    // Release retained references
                    self?._pdfWebView = nil
                    self?._pdfDelegate = nil
                    continuation.resume(returning: url)
                }
            }
            self._pdfDelegate = delegate
            webView.navigationDelegate = delegate
            webView.loadHTMLString(html, baseURL: nil)
        }
    }

    // ═══════════════════════════════════════════════
    // MARK: - QR Code Generator
    // ═══════════════════════════════════════════════

    /// Generate a QR code as a base64 data URI for embedding in HTML
    private func generateQRCodeDataURI(_ content: String) -> String {
        let context = CIContext()
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else {
            return "data:image/png;base64,"
        }
        filter.setValue(content.data(using: .ascii), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")

        guard let ciImage = filter.outputImage else {
            return "data:image/png;base64,"
        }

        // Scale up for clarity
        let transform = CGAffineTransform(scaleX: 8, y: 8)
        let scaledImage = ciImage.transformed(by: transform)

        guard let cgImage = context.createCGImage(scaledImage, from: scaledImage.extent) else {
            return "data:image/png;base64,"
        }

        let uiImage = UIImage(cgImage: cgImage)
        guard let pngData = uiImage.pngData() else {
            return "data:image/png;base64,"
        }

        return "data:image/png;base64,\(pngData.base64EncodedString())"
    }

    // ═══════════════════════════════════════════════
    // MARK: - Sample Lab Result Data
    // ═══════════════════════════════════════════════

    /// Generate sample result sections based on test name (used when no real data exists)
    private func sampleResultSections(for testName: String) -> [LabResultSection] {
        let name = testName.lowercased()

        if name.contains("cbc") || name.contains("blood count") || name.contains("haemogram") {
            return [
                LabResultSection(sectionName: "COMPLETE BLOOD COUNT", entries: [
                    LabResultEntry(parameter: "Hemoglobin", method: "Colorimetric", value: "14.2", unit: "g/dL", referenceRange: "13.0 – 17.0", flag: .normal),
                    LabResultEntry(parameter: "Total RBC Count", method: "Impedance", value: "4.85", unit: "mill/cu.mm", referenceRange: "4.50 – 5.50", flag: .normal),
                    LabResultEntry(parameter: "Packed Cell Volume (PCV)", method: "Calculated", value: "42.1", unit: "%", referenceRange: "38.0 – 50.0", flag: .normal),
                    LabResultEntry(parameter: "Mean Corpuscular Volume", method: "Calculated", value: "86.8", unit: "fL", referenceRange: "80.0 – 100.0", flag: .normal),
                    LabResultEntry(parameter: "MCH", method: "Calculated", value: "29.3", unit: "pg", referenceRange: "27.0 – 33.0", flag: .normal),
                    LabResultEntry(parameter: "MCHC", method: "Calculated", value: "33.7", unit: "g/dL", referenceRange: "32.0 – 36.0", flag: .normal),
                    LabResultEntry(parameter: "RDW-CV", method: "Calculated", value: "13.1", unit: "%", referenceRange: "11.5 – 14.5", flag: .normal),
                ]),
                LabResultSection(sectionName: "WHITE BLOOD CELL COUNT", entries: [
                    LabResultEntry(parameter: "Total WBC Count", method: "Impedance", value: "7800", unit: "/cu.mm", referenceRange: "4000 – 11000", flag: .normal),
                    LabResultEntry(parameter: "Neutrophils", method: "VCS Technology", value: "72", unit: "%", referenceRange: "40 – 70", flag: .high),
                    LabResultEntry(parameter: "Lymphocytes", method: "VCS Technology", value: "20", unit: "%", referenceRange: "20 – 40", flag: .normal),
                    LabResultEntry(parameter: "Monocytes", method: "VCS Technology", value: "5", unit: "%", referenceRange: "2 – 10", flag: .normal),
                    LabResultEntry(parameter: "Eosinophils", method: "VCS Technology", value: "2", unit: "%", referenceRange: "1 – 6", flag: .normal),
                    LabResultEntry(parameter: "Basophils", method: "VCS Technology", value: "1", unit: "%", referenceRange: "0 – 2", flag: .normal),
                ]),
                LabResultSection(sectionName: "PLATELET PARAMETERS", entries: [
                    LabResultEntry(parameter: "Platelet Count", method: "Impedance", value: "245000", unit: "/cu.mm", referenceRange: "150000 – 410000", flag: .normal),
                    LabResultEntry(parameter: "Mean Platelet Volume", method: "Calculated", value: "9.8", unit: "fL", referenceRange: "7.5 – 11.5", flag: .normal),
                ]),
            ]
        } else if name.contains("lipid") {
            return [
                LabResultSection(sectionName: "LIPID PROFILE", entries: [
                    LabResultEntry(parameter: "Total Cholesterol", method: "Enzymatic", value: "215", unit: "mg/dL", referenceRange: "< 200", flag: .high),
                    LabResultEntry(parameter: "HDL Cholesterol", method: "Direct", value: "55", unit: "mg/dL", referenceRange: "> 40", flag: .normal),
                    LabResultEntry(parameter: "LDL Cholesterol", method: "Calculated", value: "135", unit: "mg/dL", referenceRange: "< 130", flag: .high),
                    LabResultEntry(parameter: "Triglycerides", method: "Enzymatic", value: "145", unit: "mg/dL", referenceRange: "< 150", flag: .normal),
                    LabResultEntry(parameter: "VLDL Cholesterol", method: "Calculated", value: "29", unit: "mg/dL", referenceRange: "< 30", flag: .normal),
                    LabResultEntry(parameter: "Total/HDL Ratio", method: "Calculated", value: "3.9", unit: "", referenceRange: "< 5.0", flag: .normal),
                ]),
            ]
        } else if name.contains("hba1c") || name.contains("hemoglobin") || name.contains("glycated") {
            return [
                LabResultSection(sectionName: "GLYCATED HEMOGLOBIN", entries: [
                    LabResultEntry(parameter: "HbA1c", method: "HPLC", value: "6.1", unit: "%", referenceRange: "< 5.7", flag: .high),
                    LabResultEntry(parameter: "Estimated Average Glucose", method: "Calculated", value: "128", unit: "mg/dL", referenceRange: "< 117", flag: .high),
                    LabResultEntry(parameter: "Fasting Glucose", method: "GOD-POD", value: "105", unit: "mg/dL", referenceRange: "70 – 100", flag: .high),
                ]),
            ]
        } else {
            return [
                LabResultSection(sectionName: "TEST RESULTS", entries: [
                    LabResultEntry(parameter: "Parameter 1", method: "Standard", value: "5.2", unit: "U/L", referenceRange: "3.0 – 8.0", flag: .normal),
                    LabResultEntry(parameter: "Parameter 2", method: "Standard", value: "12.8", unit: "mg/dL", referenceRange: "5.0 – 15.0", flag: .normal),
                    LabResultEntry(parameter: "Parameter 3", method: "Standard", value: "18.5", unit: "ng/mL", referenceRange: "10.0 – 20.0", flag: .normal),
                ]),
            ]
        }
    }

    // ═══════════════════════════════════════════════
    // MARK: - Private Helpers
    // ═══════════════════════════════════════════════

    private func escapeHTML(_ string: String) -> String {
        string
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    // Legacy Core Graphics helpers (used by appointment summary)

    private func drawHeader(in pageRect: CGRect, context: UIGraphicsPDFRendererContext) {
        let headerRect = CGRect(x: 0, y: 0, width: pageRect.width, height: 70)
        UIColor.systemBlue.withAlphaComponent(0.1).setFill()
        UIBezierPath(rect: headerRect).fill()

        let hospitalNameStr = "HMS — Hospital Management System"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 16, weight: .bold),
            .foregroundColor: UIColor.systemBlue
        ]
        let size = hospitalNameStr.size(withAttributes: attrs)
        hospitalNameStr.draw(at: CGPoint(x: 40, y: (70 - size.height) / 2), withAttributes: attrs)

        let confAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 8, weight: .medium),
            .foregroundColor: UIColor.systemGray
        ]
        "CONFIDENTIAL".draw(at: CGPoint(x: pageRect.width - 100, y: 30), withAttributes: confAttrs)
    }

    private func drawFooter(in pageRect: CGRect, context: UIGraphicsPDFRendererContext) {
        let y = pageRect.height - 50

        drawLine(from: CGPoint(x: 40, y: y), to: CGPoint(x: 572, y: y), color: .systemGray5)

        let footerAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 7),
            .foregroundColor: UIColor.systemGray
        ]

        let dateStr = Date().formatted(date: .abbreviated, time: .shortened)
        "Generated on \(dateStr) — This document is for medical purposes only.".draw(at: CGPoint(x: 40, y: y + 8), withAttributes: footerAttrs)
        "All health data processed on-device. Privacy protected under HMS encryption policy.".draw(at: CGPoint(x: 40, y: y + 20), withAttributes: footerAttrs)
    }

    private func drawText(_ text: String, at point: CGPoint, font: UIFont, color: UIColor) {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        (text as NSString).draw(at: point, withAttributes: attrs)
    }

    private func drawCenteredText(_ text: String, at point: CGPoint, font: UIFont, color: UIColor) {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let size = text.size(withAttributes: attrs)
        text.draw(at: CGPoint(x: point.x - size.width / 2, y: point.y), withAttributes: attrs)
    }

    private func drawLabelValue(_ label: String, value: String, at point: CGPoint, maxWidth: CGFloat = 240) {
        let labelAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 10, weight: .semibold),
            .foregroundColor: UIColor.systemGray
        ]
        let valueAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 10),
            .foregroundColor: UIColor.label
        ]

        label.draw(at: point, withAttributes: labelAttrs)
        let labelSize = label.size(withAttributes: labelAttrs)

        let valueRect = CGRect(x: point.x + labelSize.width + 4, y: point.y, width: maxWidth - labelSize.width, height: 40)
        (value as NSString).draw(in: valueRect, withAttributes: valueAttrs)
    }

    private func drawLine(from: CGPoint, to: CGPoint, color: UIColor) {
        let path = UIBezierPath()
        path.move(to: from)
        path.addLine(to: to)
        color.setStroke()
        path.lineWidth = 0.5
        path.stroke()
    }

    private func savePDF(data: Data, filename: String) -> URL? {
        let tempDir = FileManager.default.temporaryDirectory
        let fileURL = tempDir.appendingPathComponent("\(filename).pdf")
        do {
            try data.write(to: fileURL)
            lastGeneratedURL = fileURL
            return fileURL
        } catch {
            Logger.pdf.error("Failed to save PDF: \(error)")
            return nil
        }
    }
}

// MARK: - WKWebView Navigation Delegate for PDF Rendering

private class PDFNavigationDelegate: NSObject, WKNavigationDelegate {
    let onFinish: () -> Void

    init(onFinish: @escaping () -> Void) {
        self.onFinish = onFinish
        super.init()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // Small delay to ensure CSS is fully rendered
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.onFinish()
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        Logger.pdf.error("Navigation failed: \(error)")
        onFinish()
    }
}

// MARK: - UIFont Italic Helper

private extension UIFont {
    func italic() -> UIFont {
        guard let descriptor = fontDescriptor.withSymbolicTraits(.traitItalic) else { return self }
        return UIFont(descriptor: descriptor, size: 0)
    }
}
