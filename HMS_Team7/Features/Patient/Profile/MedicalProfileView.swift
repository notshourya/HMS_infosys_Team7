//
//  MedicalProfileView.swift
//  HMS
//
//  Hospital Management System — Production-Grade Patient Medical Profile View
//
//  Full medical profile with editable sections, source badges, OCR review queue,
//  and audit trail. Linked to onboarding data + auto-updated from HealthKit / OCR / prescriptions.
//

import SwiftUI
import QuickLook

struct MedicalProfileView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var healthKitService: HealthKitService
    @Environment(\.dismiss) private var dismiss

    @State private var liveVitals: VitalsSnapshot?
    @State private var lastSynced: Date?
    @State private var showAddAllergy = false
    @State private var showAddMedication = false
    @State private var showAddCondition = false
    @State private var newAllergyName = ""
    @State private var newAllergySeverity: AllergySeverity = .moderate
    @State private var newMedName = ""
    @State private var newMedDosage = ""
    @State private var newMedFrequency = ""
    @State private var newConditionName = ""
    @State private var uploadedRecordPreviewURL: URL?
    @State private var showScanSheet = false

    private var profile: PatientMedicalProfile { dataStore.medicalProfile }
    private var uploadedMedicalRecords: [MedicalHistoryEntry] {
        dataStore.medicalHistory.filter(\.isUploadedDocument)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    vitalsSection
                    if healthKitService.isAuthorized { liveHealthSection }
                    allergiesSection
                    conditionsSection
                    medicationsSection
                    diagnosesSection
                    surgeryFamilySection
                    immunizationsSection
                    if !profile.pendingReviewItems.isEmpty { reviewQueueSection }
                    linkedRecordsSection
                    emergencySection
                    auditSection
                    Spacer(minLength: 40)
                }
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Medical Profile")
            .navigationBarTitleDisplayMode(.inline)
            .quickLookPreview($uploadedRecordPreviewURL)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(.headline)
                }
            }
            .sheet(isPresented: $showScanSheet) {
                ScanDocumentSheet()
            }
            .task {
                await refreshLiveHealth()
                await refreshMedicalRecords()
            }
        }
    }

    // MARK: - Vitals (Editable)

    @ViewBuilder
    private var vitalsSection: some View {
        // Resolve values: prefer profile (manually entered), fall back to HealthKit
        let heightValue: String = {
            if let h = profile.heightCm { return "\(Int(h)) cm" }
            if let h = liveVitals?.height { return "\(Int(h)) cm" }
            return "—"
        }()
        let heightFromHK = profile.heightCm == nil && liveVitals?.height != nil

        let weightValue: String = {
            if let w = profile.weightKg { return String(format: "%.1f kg", w) }
            if let w = liveVitals?.weight { return String(format: "%.1f kg", w) }
            return "—"
        }()
        let weightFromHK = profile.weightKg == nil && liveVitals?.weight != nil

        let bmiValue: String = {
            if let b = profile.bmi { return String(format: "%.1f", b) }
            if let h = liveVitals?.height, let w = liveVitals?.weight, h > 0 {
                let bmi = w / ((h / 100) * (h / 100))
                return String(format: "%.1f", bmi)
            }
            return "—"
        }()

        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Personal Vitals", icon: "heart.text.clipboard")
                .padding(.horizontal, 20)

            VStack(spacing: 0) {
                vitalRow(label: "Blood Type", value: profile.bloodType ?? "—", icon: "drop.fill", color: .red, fromHK: false)
                Divider().padding(.leading, 52)
                vitalRow(label: "Height", value: heightValue, icon: "ruler", color: .blue, fromHK: heightFromHK)
                Divider().padding(.leading, 52)
                vitalRow(label: "Weight", value: weightValue, icon: "scalemass", color: .green, fromHK: weightFromHK)
                Divider().padding(.leading, 52)
                vitalRow(label: "BMI", value: bmiValue, icon: "figure.stand", color: .orange, fromHK: false)
            }
            .padding(16)
            .glassCard()
            .padding(.horizontal, 20)
        }
    }

    private func vitalRow(label: String, value: String, icon: String, color: Color, fromHK: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(color)
                .frame(width: 20)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            HStack(spacing: 6) {
                Text(value)
                    .font(.caption.bold())
                if fromHK {
                    HStack(spacing: 3) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 7))
                        Text("HK")
                            .font(.system(size: 8, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(.pink))
                }
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: - Live Health (HealthKit)

    @ViewBuilder
    private var liveHealthSection: some View {
        let s = healthKitService.healthSummary
        VStack(alignment: .leading, spacing: 12) {
            // Header with refresh button
            HStack {
                SectionHeader(title: "Live Health", icon: "heart.fill")
                Spacer()
                if healthKitService.isLoading {
                    ProgressView().scaleEffect(0.75)
                } else {
                    Button {
                        Task { await refreshLiveHealth() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 20)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                if let hr = s.latestHeartRate {
                    liveVitalCard(label: "Heart Rate", value: "\(Int(hr))", unit: "bpm",
                                  icon: "heart.fill", color: .red,
                                  status: rangeStatus(.heartRate, value: hr))
                }
                if let rhr = s.restingHeartRate {
                    liveVitalCard(label: "Resting HR", value: "\(Int(rhr))", unit: "bpm",
                                  icon: "heart.circle.fill", color: .pink,
                                  status: rangeStatus(.restingHeartRate, value: rhr))
                }
                if let sys = s.latestSystolic, let dia = s.latestDiastolic {
                    liveVitalCard(label: "Blood Pressure", value: "\(Int(sys))/\(Int(dia))", unit: "mmHg",
                                  icon: "waveform.path.ecg", color: .orange,
                                  status: rangeStatus(.bloodPressureSystolic, value: sys))
                }
                if let spo2 = s.latestBloodOxygen {
                    liveVitalCard(label: "SpO2", value: String(format: "%.0f", spo2), unit: "%",
                                  icon: "lungs.fill", color: .cyan,
                                  status: rangeStatus(.bloodOxygen, value: spo2))
                }
                if let rr = s.respiratoryRate {
                    liveVitalCard(label: "Resp Rate", value: "\(Int(rr))", unit: "br/min",
                                  icon: "wind", color: .teal,
                                  status: rangeStatus(.respiratoryRate, value: rr))
                }
                if let gl = liveVitals?.bloodGlucose {
                    liveVitalCard(label: "Blood Glucose", value: "\(Int(gl))", unit: "mg/dL",
                                  icon: "drop.fill", color: .purple,
                                  status: rangeStatus(.bloodSugar, value: gl))
                }
                if let hrv = liveVitals?.hrv {
                    liveVitalCard(label: "HRV", value: "\(Int(hrv))", unit: "ms",
                                  icon: "waveform.ecg", color: .pink,
                                  status: rangeStatus(.hrv, value: hrv))
                }
                if let vo2 = liveVitals?.vo2Max {
                    liveVitalCard(label: "VO2 Max", value: String(format: "%.1f", vo2), unit: "mL/kg/min",
                                  icon: "flame.fill", color: .orange,
                                  status: rangeStatus(.vo2Max, value: vo2))
                }
                if let steps = s.todaySteps {
                    liveVitalCard(label: "Steps Today", value: Int(steps).formatted(), unit: "steps",
                                  icon: "figure.walk", color: .green,
                                  status: rangeStatus(.steps, value: steps))
                }
                if let sleep = s.lastNightSleep {
                    liveVitalCard(label: "Sleep", value: String(format: "%.1f", sleep), unit: "hrs",
                                  icon: "bed.double.fill", color: .indigo,
                                  status: rangeStatus(.sleepHours, value: sleep))
                }
            }
            .padding(.horizontal, 20)

            // Legend + timestamp
            HStack {
                HStack(spacing: 10) {
                    ForEach([("In Range", Color.green), ("Borderline", Color.orange), ("Out of Range", Color.red)], id: \.0) { label, color in
                        HStack(spacing: 4) {
                            Circle().fill(color).frame(width: 6, height: 6)
                            Text(label).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer()
                if let synced = lastSynced {
                    Text("Synced \(synced.timeAgoString)")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 20)
        }
    }

    private func rangeStatus(_ metric: HealthMetricType, value: Double) -> Color {
        let r = metric.normalRange
        if value >= r.low && value <= r.high { return .green }
        let buffer = (r.high - r.low) * 0.15
        if value >= r.low - buffer && value <= r.high + buffer { return .orange }
        return .red
    }

    private func refreshLiveHealth() async {
        liveVitals = await healthKitService.fetchExtendedVitals()
        if let liveVitals {
            dataStore.updateVitalsFromHealthKit(liveVitals)
            lastSynced = Date()
        }
    }

    private func liveVitalCard(label: String, value: String, unit: String, icon: String, color: Color, status: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: icon)
                    .font(.subheadline)
                    .foregroundStyle(color.gradient)
                    .accessibilityHidden(true)
                Spacer()
                Circle()
                    .fill(status)
                    .frame(width: 8, height: 8)
            }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.title3.bold().monospacedDigit())
                    .foregroundStyle(.primary)
                    .contentTransition(.numericText())
                Text(unit)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(12)
        .glassCard()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value) \(unit)")
    }


    // MARK: - Allergies

    @ViewBuilder
    private var allergiesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(title: "Allergies", icon: "allergens.fill")
                Spacer()
                Button { showAddAllergy.toggle() } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.body)
                        .foregroundStyle(.purple)
                }
            }
            .padding(.horizontal, 20)

            if profile.allergies.isEmpty {
                emptyState(text: "No allergies recorded")
            } else {
                FlowLayout(spacing: 8) {
                    ForEach(profile.allergies) { allergy in
                        allergyChip(allergy)
                    }
                }
                .padding(.horizontal, 20)
            }

            if showAddAllergy {
                addAllergyForm
            }
        }
    }

    private func allergyChip(_ allergy: Allergy) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(severityColor(allergy.severity))
                .frame(width: 8, height: 8)
            Text(allergy.name)
                .font(.caption.bold())
            if let sev = allergy.severity {
                Text(sev.displayName)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Button {
                withAnimation(.spring(response: 0.3)) {
                    dataStore.medicalProfile.allergies.removeAll { $0.id == allergy.id }
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .glassCard()
    }

    @ViewBuilder
    private var addAllergyForm: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                TextField("Allergy name", text: $newAllergyName)
                    .font(.caption)
                    .padding(10)
                    .glassCard()
                Picker("Severity", selection: $newAllergySeverity) {
                    ForEach(AllergySeverity.allCases, id: \.self) { sev in
                        Text(sev.displayName).tag(sev)
                    }
                }
                .pickerStyle(.menu)
                .font(.caption)
            }
            Button {
                guard !newAllergyName.isEmpty else { return }
                let allergy = Allergy(id: UUID(), name: newAllergyName, severity: newAllergySeverity, source: .manual, addedAt: Date())
                withAnimation(.spring(response: 0.3)) {
                    dataStore.medicalProfile.allergies.append(allergy)
                    newAllergyName = ""
                    showAddAllergy = false
                }
                HapticService.success()
            } label: {
                Text("Add Allergy")
                    .font(.caption.bold())
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .tint(.purple)
        }
        .padding(.horizontal, 20)
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    // MARK: - Conditions

    @ViewBuilder
    private var conditionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(title: "Conditions", icon: "stethoscope")
                Spacer()
                Button { showAddCondition.toggle() } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.body)
                        .foregroundStyle(.purple)
                }
            }
            .padding(.horizontal, 20)

            if profile.existingConditions.isEmpty {
                emptyState(text: "No conditions recorded")
            } else {
                VStack(spacing: 0) {
                    ForEach(profile.existingConditions) { condition in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(condition.name)
                                        .font(.caption.bold())
                                    if let code = condition.icd10Code {
                                        Text(code)
                                            .font(.caption2)
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(Capsule().fill(.blue.opacity(0.7)))
                                    }
                                }
                                if let date = condition.diagnosedDate {
                                    Text("Since \(date.mediumDateString)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            sourceBadge(condition.source)
                        }
                        .padding(.vertical, 8)
                        if condition.id != profile.existingConditions.last?.id {
                            Divider()
                        }
                    }
                }
                .padding(16)
                .glassCard()
                .padding(.horizontal, 20)
            }

            if showAddCondition {
                HStack(spacing: 10) {
                    TextField("Condition name", text: $newConditionName)
                        .font(.caption)
                        .padding(10)
                        .glassCard()
                    Button {
                        guard !newConditionName.isEmpty else { return }
                        let condition = Condition(id: UUID(), name: newConditionName, icd10Code: nil, diagnosedDate: Date(), source: .manual, isCurrent: true)
                        withAnimation(.spring(response: 0.3)) {
                            dataStore.medicalProfile.existingConditions.append(condition)
                            newConditionName = ""
                            showAddCondition = false
                        }
                        HapticService.success()
                    } label: {
                        Image(systemName: "plus")
                            .font(.caption.bold())
                            .foregroundStyle(.white)
                            .padding(10)
                            .background(Circle().fill(.purple))
                    }
                }
                .padding(.horizontal, 20)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    // MARK: - Medications

    @ViewBuilder
    private var medicationsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(title: "Current Medications", icon: "pills.fill")
                Spacer()
                Button { showAddMedication.toggle() } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.body)
                        .foregroundStyle(.purple)
                }
            }
            .padding(.horizontal, 20)

            if profile.currentMedications.isEmpty {
                emptyState(text: "No medications recorded")
            } else {
                VStack(spacing: 8) {
                    ForEach(profile.currentMedications.filter(\.isActive)) { med in
                        HStack(spacing: 12) {
                            ZStack {
                                Circle().fill(Color.green.opacity(0.12)).frame(width: 36, height: 36)
                                Image(systemName: "pills.fill").font(.caption).foregroundStyle(.green)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(med.name)
                                        .font(.caption.bold())
                                    if let code = med.rxNormCode {
                                        Text("RxN: \(code)")
                                            .font(.system(size: 8))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 4)
                                            .padding(.vertical, 1)
                                            .background(Capsule().fill(.teal.opacity(0.7)))
                                    }
                                }
                                HStack(spacing: 4) {
                                    if let val = med.dosageValue, let unit = med.dosageUnit {
                                        Text("\(Int(val))\(unit)")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    if let freq = med.frequency {
                                        Text("• \(freq)")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            Spacer()
                            sourceBadge(med.source)
                        }
                        .padding(12)
                        .glassCard()
                    }
                }
                .padding(.horizontal, 20)
            }

            if showAddMedication {
                addMedicationForm
            }
        }
    }

    @ViewBuilder
    private var addMedicationForm: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                TextField("Medication name", text: $newMedName)
                    .font(.caption)
                    .padding(10)
                    .glassCard()
                TextField("Dosage (e.g. 500mg)", text: $newMedDosage)
                    .font(.caption)
                    .padding(10)
                    .glassCard()
            }
            HStack(spacing: 10) {
                TextField("Frequency (e.g. Twice daily)", text: $newMedFrequency)
                    .font(.caption)
                    .padding(10)
                    .glassCard()
                Button {
                    guard !newMedName.isEmpty else { return }
                    let med = ProfileMedication(id: UUID(), name: newMedName, rxNormCode: nil, dosageValue: nil, dosageUnit: nil, frequency: newMedFrequency.isEmpty ? nil : newMedFrequency, route: nil, source: .manual, isActive: true, startDate: Date(), endDate: nil)
                    withAnimation(.spring(response: 0.3)) {
                        dataStore.medicalProfile.currentMedications.append(med)
                        newMedName = ""
                        newMedDosage = ""
                        newMedFrequency = ""
                        showAddMedication = false
                    }
                    HapticService.success()
                } label: {
                    Image(systemName: "plus")
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                        .padding(10)
                        .background(Circle().fill(.purple))
                }
            }
        }
        .padding(.horizontal, 20)
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    // MARK: - Diagnoses

    @ViewBuilder
    private var diagnosesSection: some View {
        if !profile.diagnoses.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Diagnoses", icon: "doc.text.magnifyingglass")
                    .padding(.horizontal, 20)

                VStack(spacing: 0) {
                    ForEach(profile.diagnoses) { dx in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(dx.name).font(.caption.bold())
                                    if let code = dx.icd10Code {
                                        Text(code)
                                            .font(.system(size: 8))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 4)
                                            .padding(.vertical, 1)
                                            .background(Capsule().fill(.blue.opacity(0.7)))
                                    }
                                }
                                if let date = dx.diagnosedDate {
                                    Text(date.mediumDateString)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if let conf = dx.confidence {
                                confidenceBadge(conf)
                            }
                            sourceBadge(dx.source)
                        }
                        .padding(.vertical, 8)
                        if dx.id != profile.diagnoses.last?.id {
                            Divider()
                        }
                    }
                }
                .padding(16)
                .glassCard()
                .padding(.horizontal, 20)
            }
        }
    }

    // MARK: - Surgery & Family

    @ViewBuilder
    private var surgeryFamilySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !profile.surgicalHistory.isEmpty {
                SectionHeader(title: "Surgical History", icon: "bandage.fill")
                    .padding(.horizontal, 20)

                VStack(spacing: 0) {
                    ForEach(profile.surgicalHistory) { record in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(record.procedure).font(.caption.bold())
                                if let date = record.date {
                                    Text(date.mediumDateString).font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            sourceBadge(record.source)
                        }
                        .padding(.vertical, 6)
                    }
                }
                .padding(16)
                .glassCard()
                .padding(.horizontal, 20)
            }

            if !profile.familyHistory.isEmpty {
                SectionHeader(title: "Family History", icon: "figure.2.and.child.holdinghands")
                    .padding(.horizontal, 20)

                FlowLayout(spacing: 8) {
                    ForEach(profile.familyHistory) { item in
                        HStack(spacing: 6) {
                            Text(item.condition).font(.caption.bold())
                            Text(item.relationship)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .glassCard()
                    }
                }
                .padding(.horizontal, 20)
            }
        }
    }

    // MARK: - Immunizations

    @ViewBuilder
    private var immunizationsSection: some View {
        if !profile.immunizations.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Immunizations", icon: "syringe.fill")
                    .padding(.horizontal, 20)

                VStack(spacing: 0) {
                    ForEach(profile.immunizations) { imm in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(imm.name).font(.caption.bold())
                                if let date = imm.date {
                                    Text(date.mediumDateString).font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            sourceBadge(imm.source)
                        }
                        .padding(.vertical, 6)
                    }
                }
                .padding(16)
                .glassCard()
                .padding(.horizontal, 20)
            }
        }
    }

    // MARK: - OCR Review Queue

    @ViewBuilder
    private var reviewQueueSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(title: "Pending Review", icon: "doc.text.viewfinder")
                Spacer()
                Text("\(profile.pendingReviewItems.count)")
                    .font(.caption2.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(.orange))
            }
            .padding(.horizontal, 20)

            Text("Items extracted from document scans awaiting your confirmation")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 20)

            ForEach(profile.pendingReviewItems) { item in
                HStack(spacing: 12) {
                    Image(systemName: item.fieldType.icon)
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .frame(width: 24)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(item.extractedValue)
                                .font(.caption.bold())
                            confidenceBadge(item.confidence)
                        }
                        if let detail = item.extractedDetail {
                            Text(detail)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Text(item.fieldType.displayName)
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    // Approve
                    Button {
                        withAnimation(.spring(response: 0.3)) {
                            dataStore.approveReviewItem(item)
                        }
                        HapticService.success()
                    } label: {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.green)
                    }

                    // Reject
                    Button {
                        withAnimation(.spring(response: 0.3)) {
                            dataStore.rejectReviewItem(item)
                        }
                        HapticService.impact(.light)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.red.opacity(0.7))
                    }
                }
                .padding(12)
                .glassCard()
                .padding(.horizontal, 20)
            }
        }
    }

    // MARK: - Linked Records

    @ViewBuilder
    private var linkedRecordsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(title: "Linked Records", icon: "link")
                Spacer()
                Button {
                    showScanSheet = true
                } label: {
                    Label("Add Record", systemImage: "plus.circle.fill")
                        .font(.caption.bold())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.blue)
            }
            .padding(.horizontal, 20)

            HStack(spacing: 12) {
                recordCountCard(label: "Prescriptions", count: profile.linkedPrescriptionIds.count, icon: "doc.text.fill", color: .green)
                recordCountCard(label: "Lab Tests", count: profile.linkedLabTestIds.count, icon: "testtube.2", color: .blue)
                recordCountCard(label: "Records", count: uploadedMedicalRecords.count, icon: "folder.fill", color: .orange)
            }
            .padding(.horizontal, 20)

            if uploadedMedicalRecords.isEmpty {
                Text("No uploaded medical record files yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 20)
            } else {
                ForEach(uploadedMedicalRecords) { record in
                    let metadata = record.attachmentMetadata
                    Button {
                        Task { await openMedicalRecord(record) }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "doc.text.magnifyingglass")
                                .font(.caption)
                                .foregroundStyle(.orange)
                                .frame(width: 20)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(metadata?.fileName ?? record.title)
                                    .font(.caption.bold())
                                    .foregroundStyle(.primary)
                                Text(record.eventDate.mediumDateString)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2.bold())
                                .foregroundStyle(.tertiary)
                        }
                        .padding(12)
                        .glassCard()
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 20)
                }
            }
        }
    }

    private func recordCountCard(label: String, count: Int, icon: String, color: Color) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(color)
            Text("\(count)")
                .font(.title3.bold())
            Text(label)
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(12)
        .glassCard()
    }

    // MARK: - Emergency Contact

    @ViewBuilder
    private var emergencySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Emergency Contact", icon: "staroflife.fill")
                .padding(.horizontal, 20)

            HStack(spacing: 12) {
                Image(systemName: "phone.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(profile.emergencyContactName ?? "Not set")
                        .font(.caption.bold())
                    if let phone = profile.emergencyContactPhone {
                        Text(phone)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }
            .padding(16)
            .glassCard()
            .padding(.horizontal, 20)
        }
    }

    // MARK: - Audit Trail

    @ViewBuilder
    private var auditSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Data Sources", icon: "clock.arrow.circlepath")
                .padding(.horizontal, 20)

            VStack(spacing: 0) {
                ForEach(profile.dataSourceLog.suffix(5).reversed()) { entry in
                    HStack(spacing: 12) {
                        Image(systemName: entry.source.icon)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .frame(width: 16)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.detail ?? entry.fieldUpdated)
                                .font(.caption2)
                            Text("\(entry.source.displayName) • \(entry.timestamp.mediumDateString)")
                                .font(.system(size: 9))
                                .foregroundStyle(.tertiary)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 6)
                    if entry.id != profile.dataSourceLog.suffix(5).reversed().last?.id {
                        Divider()
                    }
                }
            }
            .padding(16)
            .glassCard()
            .padding(.horizontal, 20)
        }
    }

    // MARK: - Helpers

    private func sourceBadge(_ source: ProfileSourceType) -> some View {
        HStack(spacing: 3) {
            Image(systemName: source.icon)
                .font(.system(size: 8))
            Text(source.displayName)
                .font(.system(size: 8))
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(Capsule().fill(Color.secondary.opacity(0.1)))
    }

    private func confidenceBadge(_ confidence: Double) -> some View {
        let pct = Int(confidence * 100)
        let color: Color = confidence >= 0.8 ? .green : confidence >= 0.7 ? .orange : .red
        return Text("\(pct)%")
            .font(.system(size: 8, weight: .bold))
            .foregroundStyle(color)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(Capsule().fill(color.opacity(0.12)))
    }

    private func severityColor(_ severity: AllergySeverity?) -> Color {
        switch severity {
        case .mild: return .yellow
        case .moderate: return .orange
        case .severe: return .red
        case nil: return .gray
        }
    }

    private func emptyState(text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "plus.circle.dashed")
                .font(.body)
                .foregroundStyle(.secondary)
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .glassCard()
        .padding(.horizontal, 20)
    }

    @MainActor
    private func refreshMedicalRecords() async {
        guard let patientId = auth.currentUserId,
              let accessToken = auth.currentAccessToken else { return }
        try? await dataStore.refreshMedicalHistory(accessToken: accessToken, patientId: patientId)
    }

    @MainActor
    private func openMedicalRecord(_ record: MedicalHistoryEntry) async {
        guard let metadata = record.attachmentMetadata,
              let accessToken = auth.currentAccessToken else { return }

        do {
            let data = try await MedicalRecordStorageService.shared.downloadDocument(
                path: metadata.storagePath,
                keyBase64: metadata.encryptionKey,
                accessToken: accessToken
            )
            let tmpURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("\(record.id.uuidString).\(metadata.fileExtension)")
            try data.write(to: tmpURL, options: .atomic)
            uploadedRecordPreviewURL = tmpURL
        } catch {
            uploadedRecordPreviewURL = nil
        }
    }
}

// MARK: - Flow Layout (for tag chips)

struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let result = generateFrames(in: proposal.width ?? 0, subviews: subviews)
        return result.size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = generateFrames(in: bounds.width, subviews: subviews)
        for (index, frame) in result.frames.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func generateFrames(in maxWidth: CGFloat, subviews: Subviews) -> (frames: [CGRect], size: CGSize) {
        var frames: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > maxWidth && x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }
        return (frames, CGSize(width: maxWidth, height: y + rowHeight))
    }
}

#Preview {
    MedicalProfileView()
        .environmentObject(AuthService())
        .environmentObject(HMSDataStore())
        .environmentObject(HealthKitService())
}
