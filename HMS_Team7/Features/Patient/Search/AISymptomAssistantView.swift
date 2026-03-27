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
    @EnvironmentObject private var a11y: PatientAccessibilitySettings
    @EnvironmentObject private var readAloudService: PatientReadAloudService
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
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

    @State private var latestAnalysis: SymptomAnalysis?
    @State private var hasRequestedHealthContext = false
    @State private var consentPromptMessage = ""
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

    private var shouldReduceMotion: Bool {
        systemReduceMotion || a11y.reduceMotionEnabled
    }

    private var screenTitle: String {
        a11y.copy("Symptom Assistant", plain: "Symptom Help")
    }

    private var searchPrompt: String {
        a11y.copy("Describe what you're feeling...", plain: "Tell us what you feel...")
    }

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

        if let latestAnalysis {
            lines.append("Summary: \(latestAnalysis.patientSummary)")
            lines.append("Support: \(latestAnalysis.supportiveMessage)")
            lines.append("")
        }

        for block in blocks {
            switch block {
            case .aiMessage(_, let text):
                lines.append("Assistant: \(text)")
            case .userMessage(_, let text):
                lines.append("You: \(text)")
            case .conditionCards(_, let conditions):
                lines.append("Suggested care areas:")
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
                .navigationTitle(screenTitle)
                .navigationBarTitleDisplayMode(.inline)
                .searchable(
                    text: $inputText,
                    prompt: searchPrompt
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
            .patientTouchTarget()
            .accessibilityLabel("Chat History")
        }

        ToolbarItem(placement: .topBarTrailing) {
            Button(action: toggleVoiceInput) {
                Image(systemName: speechService.isListening ? "mic.fill" : "mic")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(speechService.isListening ? Color.red : Color.blue)
                    .symbolEffect(.pulse, isActive: !shouldReduceMotion && speechService.isListening)
            }
            .patientTouchTarget()
            .accessibilityLabel(speechService.isListening ? "Stop listening" : "Voice input")
        }

        if a11y.readAloudEnabled {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    readAloudService.toggle(shareableSummary)
                } label: {
                    Image(systemName: readAloudService.isSpeaking ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.callout.weight(.semibold))
                        .symbolRenderingMode(.hierarchical)
                }
                .patientTouchTarget()
                .disabled(blocks.isEmpty)
                .accessibilityLabel(readAloudService.isSpeaking ? "Stop reading conversation summary" : "Read conversation summary aloud")
            }
        }

        ToolbarItem(placement: .topBarTrailing) {
            Button {
                showShareSheet = true
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.callout.weight(.semibold))
                    .symbolRenderingMode(.hierarchical)
            }
            .patientTouchTarget()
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
            .patientTouchTarget()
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
                .accessibilityHidden(true)
            Text(a11y.copy("This is not medical advice. Always consult a healthcare professional.", plain: "This tool gives general guidance only. Please speak with a doctor for medical advice."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
    }

    private var greetingSection: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Hi \(authService.currentUserName.components(separatedBy: " ").first ?? "there") \u{1F44B}")
                    .font(.system(size: a11y.scaledSize(28), weight: .bold, design: .rounded))

                Text(a11y.copy("Tell me what you're experiencing and I'll help you find the right specialist.", plain: "Tell me what feels wrong and I will help you find the right doctor."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 10) {
                Text(a11y.copy("Common symptoms", plain: "Popular searches"))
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
                        .accessibilityLabel("Common symptom: \(chip)")
                        .accessibilityHint("Starts a search for \(chip).")
                    }
                }
            }
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .contain)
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
                    .accessibilityHidden(true)
            }

            Text(text)
                .font(.body)
                .padding(14)
                .glassEffect(in: .rect(cornerRadius: 18))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Assistant: \(text)")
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
        .accessibilityElement(children: .combine)
        .accessibilityLabel("You said: \(text)")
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
                    .accessibilityHidden(true)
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
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Assistant is analyzing your symptoms and finding the best specialists for you.")
    }

    private var hasMedicalHistory: Bool {
        !dataStore.medicalHistory.isEmpty || !dataStore.medicationOrders.isEmpty || !dataStore.labTests.isEmpty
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
                Text(consentPromptMessage.isEmpty
                    ? "I can use extra health context to refine the doctor match and booking suggestions."
                    : consentPromptMessage)
                    .font(.body)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(consentPromptMessage.isEmpty
                ? "Assistant asks whether you want to use extra health context for better doctor matching."
                : "Assistant says: \(consentPromptMessage)")

            if phase == .askingConsent {
                VStack(spacing: 10) {
                    if hasMedicalHistory {
                        Button {
                            handleConsent(source: .medicalHistory)
                        } label: {
                            Label("Use My Medical History", systemImage: "checkmark.circle.fill")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(.blue)
                    }

                    Button {
                        handleConsent(source: .appleHealth)
                    } label: {
                        Label("Use Apple Health Data", systemImage: "heart.fill")
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(.pink)

                    if hasMedicalHistory {
                        Button {
                            handleConsent(source: .combinedHistory)
                        } label: {
                            Label("Use Both", systemImage: "sparkles")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glass)
                    }

                    Button {
                        handleConsent(source: .skip)
                    } label: {
                        Text("Skip For Now")
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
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

        if phase == .idle {
            originalSymptomText = text
            phase = .analyzing
            blocks.append(.loading())
            Task { await analyzeSymptoms(text) }
        } else if phase == .gatheringSymptoms {
            phase = .analyzing
            blocks.append(.loading())
            Task { await analyzeFollowUp(text) }
        }
    }

    private enum ConsentSource {
        case medicalHistory
        case appleHealth
        case combinedHistory
        case skip
    }

    private func handleConsent(source: ConsentSource) {
        switch source {
        case .medicalHistory:
            patientContext = buildPatientContext()
            blocks.append(.userMessage(text: "Use my medical history"))
            blocks.append(.aiMessage(text: "Thanks. I'll use your medical history to refine the best department and doctor match."))
            phase = .analyzing
            blocks.append(.loading())
            Task { await analyzeSymptoms(originalSymptomText) }

        case .appleHealth:
            blocks.append(.userMessage(text: "Use my Apple Health data"))
            blocks.append(.aiMessage(text: "Thanks. I'll use your recent Apple Health trends to refine the recommendation."))
            phase = .analyzing
            blocks.append(.loading())
            Task {
                await fetchHealthKitAndAnalyze()
            }

        case .combinedHistory:
            patientContext = buildPatientContext()
            blocks.append(.userMessage(text: "Use both my history and Apple Health data"))
            blocks.append(.aiMessage(text: "Perfect. I'll combine your medical history with Apple Health trends to improve the doctor match and booking help."))
            phase = .analyzing
            blocks.append(.loading())
            Task {
                await fetchHealthKitAndAnalyze(mergingWithExistingContext: true)
            }

        case .skip:
            patientContext = nil
            blocks.append(.userMessage(text: "Skip for now"))
            if let latestAnalysis {
                blocks.append(.aiMessage(text: "No problem. I'll guide you using what you've shared so far."))
                presentRecommendations(from: latestAnalysis, includeIntro: false)
            } else {
                phase = .analyzing
                blocks.append(.loading())
                Task { await analyzeSymptoms(originalSymptomText) }
            }
        }
    }

    private func fetchHealthKitAndAnalyze(mergingWithExistingContext: Bool = false) async {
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
            if !mergingWithExistingContext {
                patientContext = nil
            }
        } else {
            var ctx = mergingWithExistingContext ? (patientContext ?? PatientContext()) : PatientContext()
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
        latestAnalysis = analysis

        if let followUp = analysis.followUpQuestion,
           !followUp.isEmpty,
           (analysis.possibleConditions.isEmpty || analysis.suggestedDepartments.isEmpty) {
            appendAnalysisIntro(analysis)
            blocks.append(.aiMessage(text: followUp))
            phase = .gatheringSymptoms
            return
        }

        if patientContext == nil,
           !hasRequestedHealthContext,
           let healthDataReason = analysis.healthDataReason,
           !healthDataReason.isEmpty {
            appendAnalysisIntro(analysis)
            consentPromptMessage = healthDataReason
            hasRequestedHealthContext = true
            blocks.append(.consentPrompt())
            phase = .askingConsent
            return
        }

        presentRecommendations(from: analysis, includeIntro: true)
    }

    private func appendAnalysisIntro(_ analysis: SymptomAnalysis) {
        if !analysis.supportiveMessage.isEmpty {
            blocks.append(.aiMessage(text: analysis.supportiveMessage))
        }

        if !analysis.patientSummary.isEmpty {
            blocks.append(.aiMessage(text: "Here's what I understood: \(analysis.patientSummary)"))
        }

        if let safetyNote = analysis.safetyNote, !safetyNote.isEmpty {
            blocks.append(.aiMessage(text: safetyNote))
        }
    }

    private func presentRecommendations(from analysis: SymptomAnalysis, includeIntro: Bool) {
        if includeIntro {
            appendAnalysisIntro(analysis)
        }

        let matchedDepartments = matchedDepartments(from: analysis)

        let conditions = analysis.possibleConditions.map { suggestion in
            PossibleCondition(
                name: suggestion.name,
                description: suggestion.description,
                relevantDepartments: matchedDepartments.map(\.id),
                urgencyNote: analysis.safetyNote
            )
        }

        if conditions.isEmpty {
            blocks.append(.aiMessage(text: "I'd love to help — could you tell me a bit more about what you're physically feeling? That way I can find the right specialist for you."))
            phase = .gatheringSymptoms
            return
        }

        blocks.append(.aiMessage(text: "Here are the care areas that best match what you described. These are not diagnoses, just the kinds of specialists who can help next."))
        blocks.append(.conditionCards(conditions: conditions))

        if let primaryDepartment = primaryDepartment(from: analysis, matchedDepartments: matchedDepartments) {
            let rankedDoctors = rankedDoctors(for: primaryDepartment)
            let departmentReason = analysis.suggestedDepartments.first(where: {
                departmentMatches($0.name, department: primaryDepartment)
            })?.reason ?? "This department is a good starting point for the symptoms you described."

            blocks.append(.aiMessage(text: "A good next step is \(primaryDepartment.name). \(departmentReason) \(analysis.bookingGuidance)"))

            if !rankedDoctors.isEmpty {
                blocks.append(.aiMessage(text: "I picked these doctors from \(primaryDepartment.name) based on availability and fit, so you can move straight into booking."))
                blocks.append(.doctorCards(doctors: Array(rankedDoctors.prefix(4)), department: primaryDepartment))
                phase = .recommendingDoctors
            } else {
                blocks.append(.aiMessage(text: "I couldn't find doctors in that department right now, but you can still continue with booking from the department list."))
                phase = .showingConditions
            }
        } else {
            blocks.append(.aiMessage(text: "General Medicine would be a safe place to start, and I can help you book from there."))
            phase = .showingConditions
        }
    }

    private func matchedDepartments(from analysis: SymptomAnalysis) -> [Department] {
        let explicitMatches = analysis.suggestedDepartments.compactMap(bestDepartmentMatch(for:))

        if !explicitMatches.isEmpty {
            return explicitMatches
        }

        let fallbackMatches = analysis.possibleConditions.compactMap { suggestion in
            dataStore.departments.first { department in
                let searchableText = [department.name, department.description ?? "", department.symptomKeywords.joined(separator: " ")]
                    .joined(separator: " ")
                    .lowercased()
                return searchableText.contains(suggestion.name.lowercased())
            }
        }

        if !fallbackMatches.isEmpty {
            return deduplicatedDepartments(fallbackMatches)
        }

        if let fallback = dataStore.departments.first(where: { $0.name.localizedCaseInsensitiveContains("general") }) {
            return [fallback]
        }

        return []
    }

    private func primaryDepartment(from analysis: SymptomAnalysis, matchedDepartments: [Department]) -> Department? {
        if let firstRecommended = analysis.suggestedDepartments.first,
           let primary = matchedDepartments.first(where: { departmentMatches(firstRecommended.name, department: $0) }) {
            return primary
        }

        return matchedDepartments.first
    }

    private func bestDepartmentMatch(for recommendation: DepartmentRecommendation) -> Department? {
        let activeDepartments = dataStore.departments.filter(\.isActive)

        if let exactMatch = activeDepartments.first(where: { $0.name.caseInsensitiveCompare(recommendation.name) == .orderedSame }) {
            return exactMatch
        }

        return activeDepartments.first(where: { departmentMatches(recommendation.name, department: $0) })
    }

    private func deduplicatedDepartments(_ departments: [Department]) -> [Department] {
        var seen = Set<UUID>()
        return departments.filter { department in
            seen.insert(department.id).inserted
        }
    }

    private func rankedDoctors(for department: Department) -> [HMSDoctor] {
        dataStore.doctors
            .filter { $0.departmentId == department.id && $0.isActive }
            .sorted { lhs, rhs in
                let lhsHasSchedule = lhs.availabilitySchedule != nil
                let rhsHasSchedule = rhs.availabilitySchedule != nil
                if lhsHasSchedule != rhsHasSchedule {
                    return lhsHasSchedule && !rhsHasSchedule
                }
                if lhs.tags.count != rhs.tags.count {
                    return lhs.tags.count > rhs.tags.count
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
    }

    private func departmentMatches(_ name: String, department: Department) -> Bool {
        department.name.localizedCaseInsensitiveContains(name) ||
        name.localizedCaseInsensitiveContains(department.name)
    }

    private func selectCondition(_ condition: PossibleCondition) {
        let departmentIds = condition.relevantDepartments
        let matchingDepartments = dataStore.departments.filter { departmentIds.contains($0.id) }
        let matchingDoctors = matchingDepartments.flatMap(rankedDoctors(for:))

        if matchingDoctors.isEmpty {
            blocks.append(.aiMessage(text: "I couldn't find available specialists for this right now. You can try booking through the general department or contact the hospital directly."))
            return
        }

        if let department = matchingDepartments.first {
            blocks.append(.aiMessage(text: "Here are specialists who can help with \(condition.name.lowercased())."))
            blocks.append(.doctorCards(doctors: Array(matchingDoctors.prefix(5)), department: department))
            phase = .recommendingDoctors
        }
    }

    private func selectDoctor(_ doctor: HMSDoctor, department: Department) {
        handoffDoctor = doctor
        handoffDepartment = department
        let bookingMessage = latestAnalysis?.bookingGuidance ?? "Pick a date and time that works for you."
        blocks.append(.aiMessage(text: "Great choice. \(bookingMessage)"))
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
        latestAnalysis = nil
        hasRequestedHealthContext = false
        consentPromptMessage = ""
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
