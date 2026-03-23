import SwiftUI
import FoundationModels

// MARK: - Types

@available(iOS 26, *)
enum AssistantPhase {
    case idle
    case gatheringSymptoms
    case askingConsent
    case analyzing
    case showingConditions
    case recommendingDoctors
    case selectingSlot
    case handoffToBooking
}

@available(iOS 26, *)
struct PossibleCondition: Identifiable {
    let id = UUID()
    let name: String
    let description: String
    let relevantDepartments: [UUID]
    let urgencyNote: String?
}

@available(iOS 26, *)
enum ConversationBlock: Identifiable {
    case aiMessage(id: UUID = UUID(), text: String)
    case userMessage(id: UUID = UUID(), text: String)
    case consentPrompt(id: UUID = UUID())
    case conditionCards(id: UUID = UUID(), conditions: [PossibleCondition])
    case doctorCards(id: UUID = UUID(), doctors: [HMSDoctor], department: Department)
    case slotPicker(id: UUID = UUID(), doctor: HMSDoctor)
    case loading(id: UUID = UUID())

    var id: UUID {
        switch self {
        case .aiMessage(let id, _), .userMessage(let id, _),
             .consentPrompt(let id), .conditionCards(let id, _),
             .doctorCards(let id, _, _), .slotPicker(let id, _),
             .loading(let id):
            return id
        }
    }
}

// MARK: - Main View

@available(iOS 26, *)
struct AISymptomAssistantView: View {
    @EnvironmentObject private var dataStore: HMSDataStore
    @EnvironmentObject private var authService: AuthService
    @EnvironmentObject private var healthKitService: HealthKitService

    @State private var blocks: [ConversationBlock] = []
    @State private var phase: AssistantPhase = .idle
    @State private var inputText = ""
    @State private var showBookingSheet = false

    @State private var handoffDoctor: HMSDoctor?
    @State private var handoffDepartment: Department?
    @State private var handoffDate: Date?
    @State private var handoffSlot: String?

    @State private var patientContext: PatientContext?
    @State private var originalSymptomText = ""

    private var model = SystemLanguageModel.default
    private let service = SymptomAssistantService()
    private let suggestionChips = [
        "Headache", "Stomach pain", "Fever", "Back pain",
        "Chest pain", "Skin rash", "Sore throat", "Dizziness"
    ]

    var body: some View {
        switch model.availability {
        case .available:
            conversationView
        case .unavailable(.appleIntelligenceNotEnabled):
            ContentUnavailableView(
                "Apple Intelligence Required",
                systemImage: "brain",
                description: Text("Turn on Apple Intelligence in Settings to use the Symptom Assistant.")
            )
        case .unavailable(.modelNotReady):
            VStack(spacing: 16) {
                ProgressView()
                Text("The AI model is downloading. Please try again later.")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        default:
            PatientSearchView()
        }
    }

    private var conversationView: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            disclaimerBanner

                            if blocks.isEmpty {
                                greetingSection
                            }

                            ForEach(blocks) { block in
                                blockView(for: block)
                                    .id(block.id)
                            }
                        }
                        .padding()
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: blocks.count) {
                        if let lastId = blocks.last?.id {
                            withAnimation {
                                proxy.scrollTo(lastId, anchor: .bottom)
                            }
                        }
                    }
                }

                if phase != .handoffToBooking {
                    inputBar
                }
            }
            .navigationTitle("Symptom Assistant")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("New", systemImage: "arrow.counterclockwise") {
                        resetConversation()
                    }
                }
            }
            .task {
                let deptNames = dataStore.departments.filter(\.isActive).map(\.name)
                await service.configure(departmentNames: deptNames)
            }
            .sheet(isPresented: $showBookingSheet, onDismiss: {
                if phase == .handoffToBooking {
                    blocks.append(.aiMessage(text: "Your appointment has been set up! Is there anything else I can help with?"))
                    phase = .idle
                }
            }) {
                if let doctor = handoffDoctor,
                   let dept = handoffDepartment {
                    AppointmentBookingView(
                        prefillDoctor: doctor,
                        prefillDepartment: dept,
                        prefillDate: handoffDate,
                        prefillTimeSlot: handoffSlot
                    )
                }
            }
        }
    }
}

// MARK: - Subviews

@available(iOS 26, *)
extension AISymptomAssistantView {
    private var disclaimerBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle.fill")
                .foregroundColor(.blue)
            Text("This is not medical advice. Please consult a healthcare professional for diagnosis.")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(10)
        .background(Color.blue.opacity(0.08))
        .cornerRadius(10)
    }

    private var greetingSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Hi \(authService.currentUserName.components(separatedBy: " ").first ?? "there"), what are you experiencing?")
                .font(.title2.bold())

            Text("Describe your symptoms or tap a common one below")
                .font(.subheadline)
                .foregroundColor(.secondary)

            FlowLayout(spacing: 8) {
                ForEach(suggestionChips, id: \.self) { chip in
                    Button {
                        inputText = chip
                        submitSymptoms()
                    } label: {
                        Text(chip)
                            .font(.subheadline)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Color.accentColor.opacity(0.1))
                            .foregroundColor(.accentColor)
                            .cornerRadius(20)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var inputBar: some View {
        HStack(spacing: 8) {
            TextField("Describe your symptoms...", text: $inputText, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...4)
                .padding(10)
                .background(Color(.systemGray6))
                .cornerRadius(20)
                .disabled(phase == .analyzing || phase == .askingConsent)

            Button {
                submitSymptoms()
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.title2)
                    .foregroundColor(inputText.trimmingCharacters(in: .whitespaces).isEmpty ? .gray : .accentColor)
            }
            .disabled(inputText.trimmingCharacters(in: .whitespaces).isEmpty || phase == .analyzing)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(Color(.systemBackground))
    }
}

// MARK: - Block Rendering
// Note: FlowLayout is reused from MedicalProfileView.swift

@available(iOS 26, *)
extension AISymptomAssistantView {
    @ViewBuilder
    private func blockView(for block: ConversationBlock) -> some View {
        switch block {
        case .aiMessage(_, let text):
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "cross.circle.fill")
                    .foregroundColor(.accentColor)
                    .font(.title3)
                Text(text)
                    .font(.body)
                    .padding(12)
                    .background(Color(.systemGray6))
                    .cornerRadius(16)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

        case .userMessage(_, let text):
            HStack {
                Spacer()
                Text(text)
                    .font(.body)
                    .foregroundColor(.white)
                    .padding(12)
                    .background(Color.accentColor)
                    .cornerRadius(16)
            }

        case .consentPrompt:
            consentPromptView

        case .conditionCards(_, let conditions):
            VStack(spacing: 8) {
                ForEach(conditions) { condition in
                    ConditionCardView(condition: condition) {
                        selectCondition(condition)
                    }
                }
            }

        case .doctorCards(_, let doctors, let department):
            VStack(spacing: 8) {
                ForEach(doctors) { doctor in
                    DoctorRecommendationCard(
                        doctor: doctor,
                        departmentName: department.name
                    ) {
                        selectDoctor(doctor, department: department)
                    }
                }
            }

        case .slotPicker(_, let doctor):
            SlotPickerView(doctor: doctor) { date, slot in
                selectSlot(date: date, slot: slot, doctor: doctor)
            }

        case .loading:
            HStack(spacing: 8) {
                ProgressView()
                Text("Analyzing your symptoms...")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            .padding()
        }
    }

    private var hasMedicalHistory: Bool {
        !dataStore.medicalHistory.isEmpty || !dataStore.medicationOrders.isEmpty
    }

    private var consentPromptView: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "cross.circle.fill")
                    .foregroundColor(.accentColor)
                    .font(.title3)
                Text(hasMedicalHistory
                    ? "Would you like me to consider your medical history for better suggestions?"
                    : "I don't see any medical history on file. Would you like me to use your Apple Health data instead?")
                    .font(.body)
            }
            if phase == .askingConsent {
                if hasMedicalHistory {
                    HStack(spacing: 12) {
                        Button("Yes, use my history") {
                            handleConsent(source: .medicalHistory)
                        }
                        .buttonStyle(.borderedProminent)

                        Button("No, skip") {
                            handleConsent(source: .skip)
                        }
                        .buttonStyle(.bordered)
                    }
                } else {
                    VStack(spacing: 8) {
                        Button {
                            handleConsent(source: .appleHealth)
                        } label: {
                            Label("Use Apple Health Data", systemImage: "heart.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.pink)

                        Button("Skip, just find me a doctor") {
                            handleConsent(source: .skip)
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
        }
        .padding()
        .background(Color(.systemGray6))
        .cornerRadius(12)
    }
}

// MARK: - Actions

@available(iOS 26, *)
extension AISymptomAssistantView {
    private func submitSymptoms() {
        let text = inputText.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }

        blocks.append(.userMessage(text: text))
        inputText = ""

        if phase == .gatheringSymptoms || phase == .idle {
            if phase == .idle {
                originalSymptomText = text
                phase = .askingConsent
                blocks.append(.consentPrompt())
            } else {
                phase = .analyzing
                blocks.append(.loading())
                Task { await analyzeFollowUp(text) }
            }
        }
    }

    private enum ConsentSource {
        case medicalHistory
        case appleHealth
        case skip
    }

    private func handleConsent(source: ConsentSource) {
        switch source {
        case .medicalHistory:
            patientContext = buildPatientContext()
            blocks.append(.userMessage(text: "Yes, use my medical history"))
            phase = .analyzing
            blocks.append(.loading())
            Task { await analyzeSymptoms(originalSymptomText) }

        case .appleHealth:
            blocks.append(.userMessage(text: "Use my Apple Health data"))
            phase = .analyzing
            blocks.append(.loading())
            Task {
                await fetchHealthKitAndAnalyze()
            }

        case .skip:
            patientContext = nil
            blocks.append(.userMessage(text: "Skip, just find me a doctor"))
            phase = .analyzing
            blocks.append(.loading())
            Task { await analyzeSymptoms(originalSymptomText) }
        }
    }

    private func fetchHealthKitAndAnalyze() async {
        // Request authorization if not already granted
        if !healthKitService.isAuthorized {
            _ = await healthKitService.requestAuthorization()
        }

        // Fetch latest vitals
        await healthKitService.fetchAllVitals()

        let summary = healthKitService.healthSummary
        var healthNotes: [String] = []

        if let hr = summary.latestHeartRate {
            healthNotes.append("Heart rate: \(Int(hr)) bpm")
        }
        if let sys = summary.latestSystolic, let dia = summary.latestDiastolic {
            healthNotes.append("Blood pressure: \(Int(sys))/\(Int(dia))")
        }
        if let spo2 = summary.latestBloodOxygen {
            healthNotes.append("Blood oxygen: \(Int(spo2 * 100))%")
        }
        if let steps = summary.todaySteps {
            healthNotes.append("Steps today: \(Int(steps))")
        }
        if let sleep = summary.lastNightSleep {
            healthNotes.append("Sleep last night: \(String(format: "%.1f", sleep)) hrs")
        }
        if let rhr = summary.restingHeartRate {
            healthNotes.append("Resting heart rate: \(Int(rhr)) bpm")
        }

        if healthNotes.isEmpty {
            patientContext = nil
        } else {
            patientContext = PatientContext(
                conditions: [],
                currentMedications: [],
                recentLabTests: [],
                allergies: [],
                healthKitNotes: healthNotes
            )
        }

        await analyzeSymptoms(originalSymptomText)
    }

    private func analyzeSymptoms(_ text: String) async {
        do {
            let analysis = try await service.analyzeSymptoms(text, medicalHistory: patientContext)
            blocks.removeAll { if case .loading = $0 { return true }; return false }
            handleAnalysisResult(analysis)
        } catch {
            blocks.removeAll { if case .loading = $0 { return true }; return false }
            blocks.append(.aiMessage(text: "I'm sorry, I couldn't analyze your symptoms right now. Please try again."))
            phase = .gatheringSymptoms
        }
    }

    private func analyzeFollowUp(_ text: String) async {
        do {
            let analysis = try await service.refineWithFollowUp(text)
            blocks.removeAll { if case .loading = $0 { return true }; return false }
            handleAnalysisResult(analysis)
        } catch {
            blocks.removeAll { if case .loading = $0 { return true }; return false }
            blocks.append(.aiMessage(text: "I'm sorry, something went wrong. Please try again."))
            phase = .gatheringSymptoms
        }
    }

    private func handleAnalysisResult(_ analysis: SymptomAnalysis) {
        if let followUp = analysis.followUpQuestion, analysis.possibleConditions.isEmpty {
            blocks.append(.aiMessage(text: followUp))
            phase = .gatheringSymptoms
            return
        }

        if let urgency = analysis.urgencyNote {
            blocks.append(.aiMessage(text: "\u{26A0}\u{FE0F} \(urgency)"))
        }

        let matchedDepartments = analysis.suggestedDepartments.compactMap { name in
            dataStore.departments.first { dept in
                dept.name.localizedCaseInsensitiveContains(name) ||
                name.localizedCaseInsensitiveContains(dept.name)
            }
        }

        let conditions = analysis.possibleConditions.map { suggestion in
            PossibleCondition(
                name: suggestion.name,
                description: suggestion.description,
                relevantDepartments: matchedDepartments.map(\.id),
                urgencyNote: analysis.urgencyNote
            )
        }

        if conditions.isEmpty {
            blocks.append(.aiMessage(text: "I couldn't identify specific conditions from your description. Could you provide more details about your symptoms?"))
            phase = .gatheringSymptoms
        } else {
            blocks.append(.aiMessage(text: "Based on what you've described, here are some possibilities:"))
            blocks.append(.conditionCards(conditions: conditions))
            phase = .showingConditions
        }
    }

    private func selectCondition(_ condition: PossibleCondition) {
        let departmentIds = condition.relevantDepartments
        let matchingDoctors = dataStore.doctors.filter { doctor in
            departmentIds.contains(doctor.departmentId) && doctor.isActive
        }

        if matchingDoctors.isEmpty {
            blocks.append(.aiMessage(text: "I couldn't find available specialists for \(condition.name) right now. You can try booking through the general department or contact the hospital directly."))
            return
        }

        if let department = dataStore.departments.first(where: { departmentIds.contains($0.id) }) {
            blocks.append(.aiMessage(text: "Here are specialists who can help with \(condition.name):"))
            blocks.append(.doctorCards(doctors: Array(matchingDoctors.prefix(5)), department: department))
            phase = .recommendingDoctors
        }
    }

    private func selectDoctor(_ doctor: HMSDoctor, department: Department) {
        handoffDoctor = doctor
        handoffDepartment = department
        blocks.append(.aiMessage(text: "Great choice! Select a date and time for your appointment with \(doctor.name):"))
        blocks.append(.slotPicker(doctor: doctor))
        phase = .selectingSlot
    }

    private func selectSlot(date: Date, slot: String, doctor: HMSDoctor) {
        handoffDate = date
        handoffSlot = slot
        phase = .handoffToBooking
        showBookingSheet = true
    }

    private func resetConversation() {
        blocks = []
        phase = .idle
        inputText = ""
        originalSymptomText = ""
        patientContext = nil
        handoffDoctor = nil
        handoffDepartment = nil
        handoffDate = nil
        handoffSlot = nil
        Task { await service.resetSession() }
    }

    private func buildPatientContext() -> PatientContext {
        PatientContext(
            conditions: dataStore.medicalHistory.map(\.title),
            currentMedications: dataStore.medicationOrders
                .filter { $0.orderStatus != .cancelled && $0.orderStatus != .dispensed }
                .map(\.medicationName),
            recentLabTests: dataStore.labTests.prefix(5).map(\.testName),
            allergies: []
        )
    }
}
