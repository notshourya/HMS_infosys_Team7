# AI Symptom Assistant Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the patient Search tab with an AI-powered conversational symptom assistant using Apple's on-device Foundation Models (iOS 26+), with graceful fallback to existing keyword search.

**Architecture:** Single-view state machine (`AISymptomAssistantView`) drives a conversation of typed blocks (text, cards, pickers). A `SymptomAssistantService` actor wraps Foundation Models for structured symptom analysis. The assistant recommends conditions and doctors inline, then hands off to the existing booking confirmation flow.

**Tech Stack:** SwiftUI, Apple Foundation Models (`FoundationModels` framework, iOS 26+), `@Generable` for structured output, existing Supabase services for doctor/slot data.

**Spec:** `docs/superpowers/specs/2026-03-23-ai-symptom-assistant-design.md`

---

## File Map

| File | Action | Responsibility |
|------|--------|----------------|
| `HMS_Team7/Core/Services/SymptomAssistantService.swift` | Create | Foundation Models actor, system prompt, `@Generable` types, symptom analysis |
| `HMS_Team7/Features/Patient/Search/AISymptomAssistantView.swift` | Create | Main conversational view, state machine, conversation blocks, text input |
| `HMS_Team7/Features/Patient/Search/Components/ConditionCardView.swift` | Create | Tappable condition suggestion card |
| `HMS_Team7/Features/Patient/Search/Components/DoctorRecommendationCard.swift` | Create | Doctor recommendation card with department/tags |
| `HMS_Team7/Features/Patient/Search/Components/SlotPickerView.swift` | Create | Inline date picker + time slot grid |
| `HMS_Team7/Features/Patient/Dashboard/PatientContentView.swift` | Modify (lines 55-57) | Conditional search tab: AI view on iOS 26+, existing search on older |
| `HMS_Team7/Features/Patient/Appointments/AppointmentBookingView.swift` | Modify (lines 132-135, 440-479) | Symptom path redirect + pre-filled init for handoff |

---

### Task 1: SymptomAssistantService — Foundation Models Actor

**Files:**
- Create: `HMS_Team7/Core/Services/SymptomAssistantService.swift`

**Context:** This is the AI brain. It wraps Apple's `FoundationModels` framework in an actor, sends a system prompt instructing the model to act as a medical triage assistant, and returns structured `@Generable` output. Follow the actor pattern from `GeminiExtractionService.swift` (lines 43-46). Reference Apple docs: `FoundationModels` framework, `LanguageModelSession`, `@Generable` macro.

- [ ] **Step 1: Create the file with `@Generable` output types**

Create `HMS_Team7/Core/Services/SymptomAssistantService.swift` with:

```swift
import Foundation
import FoundationModels

// MARK: - Generable Output Types

@available(iOS 26, *)
@Generable
struct ConditionSuggestion {
    @Guide(description: "Name of the possible condition")
    var name: String
    @Guide(description: "Brief, non-diagnostic description of the condition in 1-2 sentences")
    var description: String
}

@available(iOS 26, *)
@Generable
struct SymptomAnalysis {
    @Guide(description: "2-3 possible conditions that match the described symptoms")
    var possibleConditions: [ConditionSuggestion]
    @Guide(description: "Medical department names that handle these conditions, e.g. Cardiology, Neurology")
    var suggestedDepartments: [String]
    @Guide(description: "A follow-up question to ask if the symptoms are too vague to analyze. Nil if analysis is sufficient.")
    var followUpQuestion: String?
    @Guide(description: "Urgency note if symptoms suggest emergency, e.g. 'Consider visiting ER immediately'. Nil if routine.")
    var urgencyNote: String?
}
```

- [ ] **Step 2: Add the `PatientContext` struct for medical history**

Below the generable types, add:

```swift
@available(iOS 26, *)
struct PatientContext {
    var conditions: [String]       // e.g. ["Diabetes Type 2", "Hypertension"]
    var currentMedications: [String]
    var recentLabTests: [String]
    var allergies: [String]
}
```

- [ ] **Step 3: Implement the `SymptomAssistantService` actor**

```swift
@available(iOS 26, *)
actor SymptomAssistantService {
    private var session: LanguageModelSession?

    private let systemPrompt = """
    You are a medical triage assistant in a hospital app. You are NOT a doctor.

    Your role:
    - Analyze the patient's described symptoms
    - Suggest 2-3 possible conditions that could explain the symptoms
    - Recommend relevant medical departments for consultation
    - If symptoms are vague, ask ONE follow-up question to clarify
    - If symptoms suggest an emergency (chest pain + shortness of breath, signs of stroke, severe bleeding, etc.), include an urgency note

    Rules:
    - NEVER provide medical advice or treatment recommendations
    - NEVER diagnose — only suggest possibilities
    - Keep descriptions brief and in plain language
    - Department names should match standard hospital departments (e.g., "Cardiology", "Neurology", "Orthopedics", "General Medicine", "Dermatology", "Gastroenterology", "Pulmonology", "ENT", "Ophthalmology", "Psychiatry")
    """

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
        }

        let response = try await session.respond(to: userMessage, generating: SymptomAnalysis.self)
        return response
    }

    func refineWithFollowUp(_ userReply: String) async throws -> SymptomAnalysis {
        guard let session = self.session else {
            throw SymptomAssistantError.noActiveSession
        }
        let response = try await session.respond(to: userReply, generating: SymptomAnalysis.self)
        return response
    }

    func resetSession() {
        session = nil
    }

    private func createSession() -> LanguageModelSession {
        LanguageModelSession(instructions: systemPrompt)
    }
}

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
```

- [ ] **Step 4: Verify it compiles**

Build the project targeting iOS 26+ simulator. Fix any compilation errors.

- [ ] **Step 5: Commit**

```bash
git add HMS_Team7/Core/Services/SymptomAssistantService.swift
git commit -m "feat: add SymptomAssistantService with Foundation Models integration"
```

---

### Task 2: Component Views — ConditionCard, DoctorRecommendationCard, SlotPicker

**Files:**
- Create: `HMS_Team7/Features/Patient/Search/Components/ConditionCardView.swift`
- Create: `HMS_Team7/Features/Patient/Search/Components/DoctorRecommendationCard.swift`
- Create: `HMS_Team7/Features/Patient/Search/Components/SlotPickerView.swift`

**Context:** These are reusable card components rendered inline in the conversation. They should match the app's existing visual style. Reference `SharedComponents.swift` for existing card patterns. Each card has a tap callback to communicate selections back to the parent view.

- [ ] **Step 1: Create the Components directory**

```bash
mkdir -p HMS_Team7/Features/Patient/Search/Components
```

- [ ] **Step 2: Create `ConditionCardView.swift`**

A tappable card showing a possible condition name, brief description, and optional urgency badge. Takes a `PossibleCondition` (defined in Task 3) and an `onTap` closure.

```swift
import SwiftUI

@available(iOS 26, *)
struct ConditionCardView: View {
    let condition: PossibleCondition
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(condition.name)
                        .font(.headline)
                        .foregroundColor(.primary)
                    Spacer()
                    if condition.urgencyNote != nil {
                        Label("Urgent", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundColor(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.red, in: Capsule())
                    }
                    Image(systemName: "chevron.right")
                        .foregroundColor(.secondary)
                }
                Text(condition.description)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.leading)
                if let urgency = condition.urgencyNote {
                    Text(urgency)
                        .font(.caption)
                        .foregroundColor(.red)
                }
            }
            .padding()
            .background(Color(.systemBackground))
            .cornerRadius(12)
            .shadow(color: .black.opacity(0.06), radius: 4, y: 2)
        }
        .buttonStyle(.plain)
    }
}
```

- [ ] **Step 3: Create `DoctorRecommendationCard.swift`**

A card showing doctor name, designation, department, and tags. Takes an `HMSDoctor`, department name string, and `onTap` closure. Reference the existing doctor display patterns in `PatientSearchView.swift`.

```swift
import SwiftUI

struct DoctorRecommendationCard: View {
    let doctor: HMSDoctor
    let departmentName: String
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                // Avatar circle with initials
                ZStack {
                    Circle()
                        .fill(Color.accentColor.opacity(0.15))
                        .frame(width: 50, height: 50)
                    Text(doctor.name.prefix(1).uppercased())
                        .font(.title2.bold())
                        .foregroundColor(.accentColor)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(doctor.name)
                        .font(.headline)
                        .foregroundColor(.primary)
                    Text(doctor.designation)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    Text(departmentName)
                        .font(.caption)
                        .foregroundColor(.accentColor)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .foregroundColor(.secondary)
            }
            .padding()
            .background(Color(.systemBackground))
            .cornerRadius(12)
            .shadow(color: .black.opacity(0.06), radius: 4, y: 2)
        }
        .buttonStyle(.plain)
    }
}
```

- [ ] **Step 4: Create `SlotPickerView.swift`**

An inline date picker + grid of available time slots. Takes a doctor, uses `SupabaseAppointmentService` to fetch slots for the selected date, and calls back with the selected slot string.

```swift
import SwiftUI

@available(iOS 26, *)
struct SlotPickerView: View {
    let doctor: HMSDoctor
    let onSlotSelected: (Date, String) -> Void  // (date, timeSlot string)

    @EnvironmentObject private var authService: AuthService
    @State private var selectedDate = Date()
    @State private var availableSlots: [String] = []
    @State private var isLoading = false
    @State private var errorMessage: String?

    private let appointmentService = SupabaseAppointmentService.shared

    // NOTE: AuthService exposes `currentAccessToken`, not `accessToken`

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Select a date & time")
                .font(.headline)

            DatePicker(
                "Date",
                selection: $selectedDate,
                in: Date()...,
                displayedComponents: .date
            )
            .datePickerStyle(.compact)
            .onChange(of: selectedDate) {
                Task { await loadSlots() }
            }

            if isLoading {
                ProgressView("Loading available slots...")
                    .frame(maxWidth: .infinity)
                    .padding()
            } else if let error = errorMessage {
                Text(error)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .padding()
            } else if availableSlots.isEmpty {
                Text("No slots available for this date. Try another date.")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .padding()
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 8) {
                    ForEach(availableSlots, id: \.self) { slot in
                        Button {
                            onSlotSelected(selectedDate, slot)
                        } label: {
                            Text(slot)
                                .font(.subheadline)
                                .padding(.vertical, 8)
                                .frame(maxWidth: .infinity)
                                .background(Color.accentColor.opacity(0.1))
                                .foregroundColor(.accentColor)
                                .cornerRadius(8)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding()
        .background(Color(.systemBackground))
        .cornerRadius(12)
        .shadow(color: .black.opacity(0.06), radius: 4, y: 2)
        .task { await loadSlots() }
    }

    private func loadSlots() async {
        guard let token = authService.currentAccessToken else { return }
        isLoading = true
        errorMessage = nil
        do {
            availableSlots = try await appointmentService.fetchAvailableTimeSlots(
                accessToken: token,
                doctorId: doctor.id,
                on: selectedDate
            )
        } catch {
            errorMessage = "Could not load slots. Please try again."
        }
        isLoading = false
    }
}
```

- [ ] **Step 5: Verify all three components compile**

Build the project. Fix any compilation errors (imports, type references, etc.).

- [ ] **Step 6: Commit**

```bash
git add HMS_Team7/Features/Patient/Search/Components/
git commit -m "feat: add ConditionCard, DoctorRecommendationCard, and SlotPicker components"
```

---

### Task 3: AISymptomAssistantView — Main Conversational View

**Files:**
- Create: `HMS_Team7/Features/Patient/Search/AISymptomAssistantView.swift`

**Context:** This is the main view. It manages the state machine, renders conversation blocks using the components from Task 2, and orchestrates the full flow from symptom input to booking handoff. Reference `PatientSearchView.swift` for existing search tab patterns and `HMSDataStore` for data access patterns (lines 27-44 for properties, lines 124-132 for lookup helpers).

- [ ] **Step 1: Create the file with types and state**

Create `HMS_Team7/Features/Patient/Search/AISymptomAssistantView.swift` with the conversation model types, phase enum, and view state:

```swift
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
```

- [ ] **Step 2: Implement the view body — greeting, suggestion chips, and text input**

```swift
@available(iOS 26, *)
struct AISymptomAssistantView: View {
    @EnvironmentObject private var dataStore: HMSDataStore
    @EnvironmentObject private var authService: AuthService

    @State private var blocks: [ConversationBlock] = []
    @State private var phase: AssistantPhase = .idle
    @State private var inputText = ""
    @State private var showBookingSheet = false

    // Handoff state for booking
    @State private var handoffDoctor: HMSDoctor?
    @State private var handoffDepartment: Department?
    @State private var handoffDate: Date?
    @State private var handoffSlot: String?

    // Medical history consent
    @State private var patientContext: PatientContext?

    private let service = SymptomAssistantService()
    private let suggestionChips = ["Headache", "Stomach pain", "Fever", "Back pain", "Chest pain", "Skin rash", "Sore throat", "Dizziness"]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            // Disclaimer
                            disclaimerBanner

                            // Greeting (shown when no conversation yet)
                            if blocks.isEmpty {
                                greetingSection
                            }

                            // Conversation blocks
                            ForEach(blocks) { block in
                                blockView(for: block)
                                    .id(block.id)
                            }
                        }
                        .padding()
                    }
                    .onChange(of: blocks.count) {
                        if let lastId = blocks.last?.id {
                            withAnimation {
                                proxy.scrollTo(lastId, anchor: .bottom)
                            }
                        }
                    }
                }

                // Input bar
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
            .sheet(isPresented: $showBookingSheet) {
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
```

- [ ] **Step 3: Implement the subviews — disclaimer, greeting, chips, input bar**

```swift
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

            // Suggestion chips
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

// MARK: - FlowLayout (for suggestion chips)

struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let result = layout(proposal: proposal, subviews: subviews)
        return result.size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = layout(proposal: proposal, subviews: subviews)
        for (index, position) in result.positions.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + position.x, y: bounds.minY + position.y), proposal: .unspecified)
        }
    }

    private func layout(proposal: ProposedViewSize, subviews: Subviews) -> (size: CGSize, positions: [CGPoint]) {
        let maxWidth = proposal.width ?? .infinity
        var positions: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > maxWidth, x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            positions.append(CGPoint(x: x, y: y))
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }

        return (CGSize(width: maxWidth, height: y + rowHeight), positions)
    }
}
```

- [ ] **Step 4: Implement the block renderer**

```swift
// MARK: - Block Rendering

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

    private var consentPromptView: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "cross.circle.fill")
                    .foregroundColor(.accentColor)
                    .font(.title3)
                Text("Would you like me to consider your medical history for better suggestions?")
                    .font(.body)
            }
            HStack(spacing: 12) {
                Button("Yes, use my history") {
                    handleConsent(accepted: true)
                }
                .buttonStyle(.borderedProminent)

                Button("No, skip") {
                    handleConsent(accepted: false)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding()
        .background(Color(.systemGray6))
        .cornerRadius(12)
    }
}
```

- [ ] **Step 5: Implement the action handlers — submit, consent, condition selection, doctor selection, slot selection, reset**

```swift
// MARK: - Actions

@available(iOS 26, *)
extension AISymptomAssistantView {
    private func submitSymptoms() {
        let text = inputText.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }

        blocks.append(.userMessage(text: text))
        inputText = ""

        if phase == .gatheringSymptoms || phase == .idle {
            // First submission or follow-up reply
            if phase == .idle {
                phase = .askingConsent
                blocks.append(.consentPrompt())
            } else {
                // Follow-up response — re-analyze
                phase = .analyzing
                blocks.append(.loading())
                Task { await analyzeFollowUp(text) }
            }
        }
    }

    private func handleConsent(accepted: Bool) {
        if accepted {
            patientContext = buildPatientContext()
            blocks.append(.userMessage(text: "Yes, use my medical history"))
        } else {
            patientContext = nil
            blocks.append(.userMessage(text: "No, skip medical history"))
        }

        phase = .analyzing
        blocks.append(.loading())

        // Find the original symptom text (first user message)
        let symptomText = blocks.compactMap { block -> String? in
            if case .userMessage(_, let text) = block,
               text != "Yes, use my medical history",
               text != "No, skip medical history" {
                return text
            }
            return nil
        }.first ?? ""

        Task { await analyzeSymptoms(symptomText) }
    }

    private func analyzeSymptoms(_ text: String) async {
        do {
            let analysis = try await service.analyzeSymptoms(text, medicalHistory: patientContext)
            // Remove loading block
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
        // Check if model needs more info
        if let followUp = analysis.followUpQuestion, analysis.possibleConditions.isEmpty {
            blocks.append(.aiMessage(text: followUp))
            phase = .gatheringSymptoms
            return
        }

        // Show urgency note if present
        if let urgency = analysis.urgencyNote {
            blocks.append(.aiMessage(text: "⚠️ \(urgency)"))
        }

        // Map department names to actual departments
        let matchedDepartments = analysis.suggestedDepartments.compactMap { name in
            dataStore.departments.first { dept in
                dept.name.localizedCaseInsensitiveContains(name) ||
                name.localizedCaseInsensitiveContains(dept.name)
            }
        }

        // Build conditions with department IDs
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
        // Find doctors in matching departments
        let departmentIds = condition.relevantDepartments
        let matchingDoctors = dataStore.doctors.filter { doctor in
            departmentIds.contains(doctor.departmentId) && doctor.isActive
        }

        if matchingDoctors.isEmpty {
            blocks.append(.aiMessage(text: "I couldn't find available specialists for \(condition.name) right now. You can try booking through the general department or contact the hospital directly."))
            return
        }

        // Group by first matching department for display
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
            currentMedications: dataStore.medicationOrders.filter { $0.orderStatus != .cancelled && $0.orderStatus != .dispensed }.map(\.medicationName),
            recentLabTests: dataStore.labTests.prefix(5).map(\.testName),
            allergies: []  // Add if allergy data is available in HMSDataStore
        )
    }
}
```

- [ ] **Step 6: Verify the full view compiles**

Build the project. Fix any compilation issues — particularly around `HMSDataStore` property names (check exact property names at `HMSDataStore.swift` lines 27-44), `MedicalHistoryEntry` field names, and `MedicationOrder` field names.

- [ ] **Step 7: Commit**

```bash
git add HMS_Team7/Features/Patient/Search/AISymptomAssistantView.swift
git commit -m "feat: add AISymptomAssistantView with conversational symptom flow"
```

---

### Task 4: Integration — Search Tab & Booking Path

**Files:**
- Modify: `HMS_Team7/Features/Patient/Dashboard/PatientContentView.swift` (lines 55-57)
- Modify: `HMS_Team7/Features/Patient/Appointments/AppointmentBookingView.swift` (lines 132-135, 440-479)

**Context:** Wire up the AI assistant to replace the search tab on iOS 26+ and redirect the symptom-based booking path. The `PatientContentView.swift` search tab is at lines 55-57. The `AppointmentBookingView.swift` symptom flow starts at lines 440-479.

- [ ] **Step 1: Modify `PatientContentView.swift` — conditional search tab**

At lines 55-57, replace the search tab content:

```swift
// Before:
Tab(value: .search, role: .search) {
    PatientSearchView()
}

// After:
Tab(value: .search, role: .search) {
    if #available(iOS 26, *) {
        AISymptomAssistantView()
    } else {
        PatientSearchView()
    }
}
```

- [ ] **Step 2: Modify `AppointmentBookingView.swift` — add pre-fill init**

Add a new convenience initializer that accepts pre-filled values for handoff from the AI assistant. Add these properties to the view struct:

```swift
// Add these optional properties for AI handoff pre-fill
var prefillDoctor: HMSDoctor?
var prefillDepartment: Department?
var prefillDate: Date?
var prefillTimeSlot: String?
```

Add an init that sets these and jumps to the appropriate step:

```swift
init(
    prefillDoctor: HMSDoctor? = nil,
    prefillDepartment: Department? = nil,
    prefillDate: Date? = nil,
    prefillTimeSlot: String? = nil
) {
    self.prefillDoctor = prefillDoctor
    self.prefillDepartment = prefillDepartment
    self.prefillDate = prefillDate
    self.prefillTimeSlot = prefillTimeSlot
}
```

In the view's `.onAppear` or `.task` modifier, check if pre-fill values exist and set the corresponding `@State` properties:

```swift
.onAppear {
    if let doctor = prefillDoctor {
        selectedDoctor = doctor
        selectedDepartment = prefillDepartment
        if let date = prefillDate { selectedDate = date }
        // Jump to consent/confirmation step
        currentStep = .consentPrompt
    }
}
```

- [ ] **Step 3: Modify `AppointmentBookingView.swift` — symptom path redirect**

In the symptom-based method section (around lines 440-479), add a navigation link to `AISymptomAssistantView` on iOS 26+. When the user picks "Describe Symptoms" as booking method on iOS 26+, navigate to the AI assistant instead of showing the hardcoded symptom chips:

```swift
// In the chooseMethodView, around the symptom method button:
if #available(iOS 26, *) {
    // Navigate to AI assistant instead
    NavigationLink("Describe Symptoms", destination: AISymptomAssistantView())
} else {
    // Existing symptom chips and text input (keep current code)
}
```

- [ ] **Step 4: Build and verify**

Build the project targeting iOS 26+ simulator. Verify:
- Search tab shows AI assistant on iOS 26+
- Booking flow symptom path opens AI assistant on iOS 26+
- No regressions on the existing booking flow

- [ ] **Step 5: Commit**

```bash
git add HMS_Team7/Features/Patient/Dashboard/PatientContentView.swift
git add HMS_Team7/Features/Patient/Appointments/AppointmentBookingView.swift
git commit -m "feat: integrate AI symptom assistant into search tab and booking flow"
```

---

### Task 5: Polish & Edge Cases

**Files:**
- Modify: `HMS_Team7/Features/Patient/Search/AISymptomAssistantView.swift`
- Modify: `HMS_Team7/Core/Services/SymptomAssistantService.swift`

**Context:** Handle remaining edge cases from the spec: model unavailability on iOS 26, empty states, and keyboard dismissal.

- [ ] **Step 1: Add model availability check to `AISymptomAssistantView`**

Wrap the view content with an availability check. If the Foundation Model is not available even on iOS 26 (old device, model not downloaded), fall back to `PatientSearchView`:

```swift
// At the top of the body computed property:
var body: some View {
    if SystemLanguageModel.default.availability == .available {
        // ... existing conversation UI ...
    } else {
        PatientSearchView()
    }
}
```

- [ ] **Step 2: Add keyboard dismissal**

Add `.scrollDismissesKeyboard(.interactively)` to the ScrollView so the keyboard dismisses when scrolling through conversation.

- [ ] **Step 3: Handle booking sheet dismissal**

When the booking sheet is dismissed (appointment confirmed or cancelled), reset the conversation or show a success message:

```swift
.sheet(isPresented: $showBookingSheet, onDismiss: {
    // Optionally reset or show confirmation
    if phase == .handoffToBooking {
        blocks.append(.aiMessage(text: "Your appointment has been set up! Is there anything else I can help with?"))
        phase = .idle
    }
}) {
    // ... existing sheet content ...
}
```

- [ ] **Step 4: Build and verify the complete flow**

Full flow test on iOS 26+ simulator:
1. Open Search tab → see AI greeting
2. Type a symptom or tap a chip
3. Answer consent prompt
4. See condition cards
5. Tap a condition → see doctor cards
6. Tap a doctor → see slot picker
7. Pick a slot → booking sheet appears
8. Test "New conversation" button resets everything

- [ ] **Step 5: Commit**

```bash
git add HMS_Team7/Features/Patient/Search/AISymptomAssistantView.swift
git add HMS_Team7/Core/Services/SymptomAssistantService.swift
git commit -m "feat: add model availability check, keyboard dismissal, and booking sheet handling"
```
