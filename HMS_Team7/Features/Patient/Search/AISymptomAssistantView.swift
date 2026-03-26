import SwiftUI
import SwiftData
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
    @Environment(\.modelContext) private var modelContext

    @State private var blocks: [ConversationBlock] = []
    @State private var phase: AssistantPhase = .idle
    @State private var inputText = ""
    @State private var showBookingSheet = false
    @State private var showHistorySheet = false

    @State private var handoffDoctor: HMSDoctor?
    @State private var handoffDepartment: Department?
    @State private var handoffDate: Date?
    @State private var handoffSlot: String?

    @State private var patientContext: PatientContext?
    @State private var originalSymptomText = ""

    @State private var speechService = SpeechRecognitionService()

    private var model = SystemLanguageModel.default
    private let service = SymptomAssistantService()
    private let accentColor: Color = .blue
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
                    .scaleEffect(1.5)
                Text("The AI model is downloading. Please try again later.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        default:
            PatientSearchView()
        }
    }

    // MARK: - Shareable Summary

    private var shareableSummary: String {
        var lines: [String] = []
        lines.append("Symptom Assistant — Summary")
        lines.append("Date: \(Date().formatted(date: .long, time: .shortened))")
        lines.append("")

        for block in blocks {
            switch block {
            case .aiMessage(_, let text):
                lines.append("Assistant: \(text)")
            case .userMessage(_, let text):
                lines.append("You: \(text)")
            case .conditionCards(_, let conditions):
                lines.append("Areas of concern:")
                for c in conditions {
                    lines.append("  • \(c.name) — \(c.description)")
                }
            default:
                break
            }
        }

        lines.append("")
        lines.append("Note: This is not medical advice. Please consult a healthcare professional.")
        return lines.joined(separator: "\n")
    }

    @State private var showShareSheet = false

    private var conversationView: some View {
        NavigationStack {
            conversationContent
                .background(backgroundGradient)
                .navigationTitle("Symptom Assistant")
                .navigationBarTitleDisplayMode(.inline)
                .searchable(
                    text: $inputText,
                    prompt: "Describe what you're feeling..."
                )
                .onSubmit(of: .search, submitSymptomsFromKeyboard)
                .toolbar { assistantToolbar }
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
            .sheet(isPresented: $showHistorySheet) {
                ChatHistoryView { session in
                    loadSession(session)
                }
            }
            .sheet(isPresented: $showShareSheet) {
                ActivityViewController(text: shareableSummary)
            }
            .onChange(of: speechService.transcript) { _, newValue in
                if speechService.isListening {
                    inputText = newValue
                }
            }
            .onDisappear {
                speechService.teardown()
            }
        }
    }

    private var conversationContent: some View {
        ScrollViewReader { proxy in
            ScrollView {
                conversationBlocks
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: blocks.count) {
                scrollToLatestMessage(with: proxy)
            }
        }
    }

    private var conversationBlocks: some View {
        VStack(spacing: 16) {
            disclaimerBanner
                .animateOnAppear(delay: 0)

            if blocks.isEmpty {
                greetingSection
                    .animateOnAppear(delay: 0.08)
            }

            ForEach(Array(blocks.enumerated()), id: \.element.id) { index, block in
                blockView(for: block)
                    .id(block.id)
                    .animateOnAppear(delay: Double(index) * 0.06)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 40)
    }

    private var backgroundGradient: some View {
        RadialGradient(
            colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
            center: .top,
            startRadius: 10,
            endRadius: 1000
        )
        .ignoresSafeArea()
    }

    @ToolbarContentBuilder
    private var assistantToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button {
                showHistorySheet = true
            } label: {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.callout.weight(.semibold))
                    .symbolRenderingMode(.hierarchical)
            }
            .accessibilityLabel("Chat History")
        }

        ToolbarItem(placement: .topBarTrailing) {
            Button(action: toggleVoiceInput) {
                Image(systemName: speechService.isListening ? "mic.fill" : "mic")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(speechService.isListening ? Color.red : Color.blue)
                    .symbolEffect(.pulse, isActive: speechService.isListening)
            }
            .accessibilityLabel(speechService.isListening ? "Stop listening" : "Voice input")
        }

        ToolbarItem(placement: .topBarTrailing) {
            Button {
                showShareSheet = true
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.callout.weight(.semibold))
                    .symbolRenderingMode(.hierarchical)
            }
            .disabled(blocks.isEmpty)
            .accessibilityLabel("Share Summary")
        }

        ToolbarItem(placement: .topBarTrailing) {
            Button {
                saveCurrentSession()
                resetConversation()
            } label: {
                Image(systemName: "plus.bubble")
                    .font(.callout.weight(.semibold))
                    .symbolRenderingMode(.hierarchical)
            }
            .accessibilityLabel("New Chat")
        }
    }
}

// MARK: - Share Sheet

struct ActivityViewController: UIViewControllerRepresentable {
    let text: String

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [text], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

// MARK: - Subviews

@available(iOS 26, *)
extension AISymptomAssistantView {
    private var disclaimerBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "info.circle.fill")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text("This is not medical advice. Always consult a healthcare professional.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 4)
    }

    private var greetingSection: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Hi \(authService.currentUserName.components(separatedBy: " ").first ?? "there") \u{1F44B}")
                    .font(.system(size: 28, weight: .bold, design: .rounded))

                Text("Tell me what you're experiencing and I'll help you find the right specialist.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Common symptoms")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)

                FlowLayout(spacing: 8) {
                    ForEach(suggestionChips, id: \.self) { chip in
                        Button {
                            inputText = chip
                            submitSymptoms()
                        } label: {
                            Text(chip)
                                .font(.subheadline.weight(.medium))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(.thinMaterial, in: Capsule())
                                .overlay(
                                    Capsule()
                                        .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.horizontal, 4)
    }
}

// MARK: - Block Rendering

@available(iOS 26, *)
extension AISymptomAssistantView {
    @ViewBuilder
    private func blockView(for block: ConversationBlock) -> some View {
        switch block {
        case .aiMessage(_, let text):
            aiMessageBubble(text)

        case .userMessage(_, let text):
            userMessageBubble(text)

        case .consentPrompt:
            consentPromptView

        case .conditionCards(_, let conditions):
            VStack(spacing: 10) {
                ForEach(conditions) { condition in
                    ConditionCardView(condition: condition) {
                        selectCondition(condition)
                    }
                }
            }

        case .doctorCards(_, let doctors, let department):
            VStack(spacing: 10) {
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
            loadingBubble
        }
    }

    private func aiMessageBubble(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            ZStack {
                Circle()
                    .fill(Color.blue.opacity(0.15))
                    .frame(width: 32, height: 32)
                Image(systemName: "stethoscope")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.blue.gradient)
            }

            Text(text)
                .font(.body)
                .padding(14)
                .glassEffect(in: .rect(cornerRadius: 18))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func userMessageBubble(_ text: String) -> some View {
        HStack {
            Spacer(minLength: 60)
            Text(text)
                .font(.body)
                .foregroundStyle(.white)
                .padding(14)
                .background(
                    LinearGradient(
                        colors: [.blue, .blue.opacity(0.85)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: RoundedRectangle(cornerRadius: 18)
                )
        }
    }

    private var loadingBubble: some View {
        HStack(alignment: .top, spacing: 10) {
            ZStack {
                Circle()
                    .fill(Color.blue.opacity(0.15))
                    .frame(width: 32, height: 32)
                Image(systemName: "stethoscope")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.blue.gradient)
            }

            HStack(spacing: 14) {
                ProgressView()
                VStack(alignment: .leading, spacing: 2) {
                    Text("Analyzing your symptoms...")
                        .font(.subheadline)
                    Text("Finding the best specialists for you")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(14)
            .glassEffect(in: .rect(cornerRadius: 18))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var hasMedicalHistory: Bool {
        !dataStore.medicalHistory.isEmpty || !dataStore.medicationOrders.isEmpty
    }

    private var consentPromptView: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    Circle()
                        .fill(Color.blue.opacity(0.15))
                        .frame(width: 32, height: 32)
                    Image(systemName: "stethoscope")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.blue.gradient)
                }
                Text(hasMedicalHistory
                    ? "Would you like me to consider your medical history for better suggestions?"
                    : "I don't see any medical history on file. Would you like me to use your Apple Health data instead?")
                    .font(.body)
            }

            if phase == .askingConsent {
                if hasMedicalHistory {
                    HStack(spacing: 12) {
                        Button {
                            handleConsent(source: .medicalHistory)
                        } label: {
                            Label("Yes, use my history", systemImage: "checkmark.circle.fill")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(.blue)

                        Button {
                            handleConsent(source: .skip)
                        } label: {
                            Text("Skip")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glass)
                    }
                } else {
                    VStack(spacing: 10) {
                        Button {
                            handleConsent(source: .appleHealth)
                        } label: {
                            Label("Use Apple Health Data", systemImage: "heart.fill")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(.pink)

                        Button {
                            handleConsent(source: .skip)
                        } label: {
                            Text("Skip, just find me a doctor")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glass)
                    }
                }
            }
        }
        .glassCard(cornerRadius: 20)
    }
}

// MARK: - Actions

@available(iOS 26, *)
extension AISymptomAssistantView {
    private func submitSymptomsFromKeyboard() {
        if speechService.isListening {
            speechService.stopListening()
        }
        submitSymptoms()
    }

    private func scrollToLatestMessage(with proxy: ScrollViewProxy) {
        guard let lastId = blocks.last?.id else { return }

        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
            proxy.scrollTo(lastId, anchor: .bottom)
        }
    }

    private func toggleVoiceInput() {
        if speechService.isListening {
            speechService.stopListening()
            if !speechService.transcript.isEmpty {
                inputText = speechService.transcript
            }
            return
        }

        Task {
            let isAuthorized = await speechService.requestAuthorization()
            guard isAuthorized else {
                speechService.errorMessage = "Please allow speech recognition access in Settings."
                return
            }
            speechService.startListening()
        }
    }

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
        if !healthKitService.isAuthorized {
            _ = await healthKitService.requestAuthorization()
        }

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
            var ctx = PatientContext()
            ctx.healthKitNotes = healthNotes
            patientContext = ctx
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
            blocks.append(.aiMessage(text: urgency))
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
            blocks.append(.aiMessage(text: "I'd love to help — could you tell me a bit more about what you're physically feeling? That way I can find the right specialist for you."))
            phase = .gatheringSymptoms
        } else {
            blocks.append(.aiMessage(text: "Based on what you've shared, here are some areas where a specialist can help you:"))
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
            blocks.append(.aiMessage(text: "I couldn't find available specialists for this right now. You can try booking through the general department or contact the hospital directly."))
            return
        }

        if let department = dataStore.departments.first(where: { departmentIds.contains($0.id) }) {
            blocks.append(.aiMessage(text: "Here are specialists who can help:"))
            blocks.append(.doctorCards(doctors: Array(matchingDoctors.prefix(5)), department: department))
            phase = .recommendingDoctors
        }
    }

    private func selectDoctor(_ doctor: HMSDoctor, department: Department) {
        handoffDoctor = doctor
        handoffDepartment = department
        blocks.append(.aiMessage(text: "Great choice! Pick a date and time that works for you:"))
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
        speechService.stopListening()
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

// MARK: - Chat Persistence

@available(iOS 26, *)
extension AISymptomAssistantView {
    private func saveCurrentSession() {
        guard !blocks.isEmpty,
              let patientId = authService.currentUserId else { return }

        // Build title from original symptom text
        let title = originalSymptomText.isEmpty
            ? "Symptom Chat"
            : String(originalSymptomText.prefix(50))

        // Build summary from AI messages
        let aiMessages = blocks.compactMap { block -> String? in
            if case .aiMessage(_, let text) = block { return text }
            return nil
        }
        let summary = aiMessages.first ?? "No summary available"

        // Collect suggested departments
        let deptNames = blocks.compactMap { block -> String? in
            if case .conditionCards(_, let conditions) = block {
                return conditions.map(\.name).joined(separator: ", ")
            }
            return nil
        }.joined(separator: ", ")

        let session = SymptomChatSession(
            patientId: patientId,
            title: title,
            summary: summary,
            suggestedDepartments: deptNames
        )
        modelContext.insert(session)
        try? modelContext.save()
    }

    private func loadSession(_ session: SymptomChatSession) {
        resetConversation()
        // Show read-only summary of past session
        blocks.append(.aiMessage(text: "Here's a summary from your previous chat:"))
        blocks.append(.aiMessage(text: "\"\(session.title)\" — \(session.summary)"))
        if !session.suggestedDepartments.isEmpty {
            blocks.append(.aiMessage(text: "Areas discussed: \(session.suggestedDepartments)"))
        }
        blocks.append(.aiMessage(text: "Would you like to continue exploring these symptoms, or describe something new?"))
        phase = .gatheringSymptoms
        originalSymptomText = session.title
    }
}
