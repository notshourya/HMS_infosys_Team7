# AI Symptom Assistant — Design Spec

## Overview

Replace the patient Search tab with an AI-powered conversational symptom assistant that suggests possible conditions, recommends doctors from the backend, and enables inline appointment booking — all powered by Apple's on-device Foundation Models (iOS 26+). Older devices gracefully fall back to the existing keyword-based `PatientSearchView`.

The symptom-based booking path in `AppointmentBookingView` also routes into this assistant.

## Goals

- Patient types symptoms in natural language
- AI suggests 2-3 possible conditions (light triage, no medical advice)
- AI recommends relevant doctors fetched from the backend
- Patient selects a doctor, picks a slot inline, then hands off to existing booking confirmation
- All AI processing happens on-device (privacy, no API costs, offline capable)
- Consent-gated access to patient medical history for better suggestions

## Non-Goals

- Deep medical diagnosis or advice
- Replacing the full appointment booking flow
- Supporting cloud-based AI models (no Gemini fallback)
- Chat history persistence across sessions

---

## Architecture

### Approach: Single-View Conversational Controller

One `AISymptomAssistantView` manages the entire flow as a state machine. The view renders a scrollable list of "conversation blocks." A `SymptomAssistantService` actor wraps Apple Foundation Models for multi-turn conversation.

---

## State Machine

```
idle → gatheringSymptoms → askingConsent → analyzing → showingConditions → recommendingDoctors → selectingSlot → handoffToBooking
```

## Conversation Model

```swift
enum ConversationBlock: Identifiable {
    case aiMessage(String)
    case userMessage(String)
    case consentPrompt
    case conditionCards([PossibleCondition])
    case doctorCards([HMSDoctor], Department)
    case slotPicker(HMSDoctor, [DoctorSlot])
    case loading
}

struct PossibleCondition: Identifiable {
    let name: String
    let description: String
    let relevantDepartments: [UUID]
    let urgencyNote: String?
}
```

The view holds `@State private var blocks: [ConversationBlock]` and `@State private var phase: AssistantPhase`. Each user action appends new blocks and advances the phase.

---

## Foundation Models Integration

### SymptomAssistantService

```swift
@available(iOS 26, *)
actor SymptomAssistantService {
    private var session: LanguageModelSession

    func analyzeSymptoms(_ description: String, medicalHistory: PatientContext?) async throws -> SymptomAnalysis
    func refineWithFollowUp(_ userReply: String) async throws -> SymptomAnalysis
}
```

### Prompt Strategy

The system prompt instructs the model to:
- Act as a medical triage assistant (not a doctor)
- Return structured output via `@Generable` with possible conditions, department names, and urgency flags
- Include a disclaimer that this is not medical advice
- Factor in medical history if provided

### Output

```swift
@Generable
struct ConditionSuggestion {
    var name: String
    var description: String
}

@Generable
struct SymptomAnalysis {
    var possibleConditions: [ConditionSuggestion]
    var suggestedDepartments: [String]
    var followUpQuestion: String?
    var urgencyNote: String?
}
```

Department names from the model are matched against `HMSDataStore.departments` using case-insensitive contains matching (e.g., model returns "Cardiology", matched against department names). This is simple and sufficient since department names are well-defined in the database.

### Availability Check

```swift
if SystemLanguageModel.default.availability == .available {
    // show AI assistant
} else {
    // fall back to PatientSearchView
}
```

---

## View Architecture & UI Flow

### AISymptomAssistantView

A `ScrollViewReader` wrapping a `LazyVStack` of `ConversationBlock` items, with a text input bar pinned to the bottom.

### Flow

1. **Idle** — Greeting ("Hi [name], what are you experiencing?"), suggestion chips (Headache, Stomach pain, etc.), text field
2. **User types symptoms** → appended as `userMessage` → phase moves to `askingConsent`
3. **Consent prompt** → "Would you like me to consider your medical history?" Yes/No buttons. Yes assembles patient context from `HMSDataStore`. No passes `nil`.
4. **Analyzing** → loading block → `SymptomAssistantService.analyzeSymptoms()` called
5. **Results** →
   - If `followUpQuestion` returned → show as `aiMessage`, stay in `gatheringSymptoms`, allow multi-turn
   - If conditions returned → show `aiMessage` with explanation + `conditionCards`
6. **User taps condition** → fetch doctors from matching departments → show `doctorCards`
7. **User taps doctor** → fetch available slots → show `slotPicker` with date picker + slot grid
8. **User selects slot** → hand off to `AppointmentBookingView` in confirmation mode, pre-filled

Auto-scroll to latest block on each append. Text input disabled during `analyzing` and `handoffToBooking` phases.

---

## Integration Points

### Search Tab (PatientContentView)

```swift
if #available(iOS 26, *) {
    AISymptomAssistantView()
} else {
    PatientSearchView()
}
```

### Symptom-Based Booking Path (AppointmentBookingView)

When user selects the symptom-based method, navigate to `AISymptomAssistantView` instead of showing hardcoded symptom chips.

### Handoff to Confirmation

`AISymptomAssistantView` presents `AppointmentBookingView` as a sheet with a new convenience init accepting:
- `selectedDoctor: HMSDoctor`
- `selectedDepartment: Department`
- `selectedSlot: DoctorSlot`
- `selectedDate: Date`
- Starting step: `.consentPrompt` (skips to consent + confirmation)

### Data Dependencies

- `HMSDataStore` (`@EnvironmentObject`) — doctors, departments, patient data
- `AuthService` (`@EnvironmentObject`) — access token for slot fetching
- `SupabaseAppointmentService` — fetch available slots

No new backend/Supabase work needed.

---

## Edge Cases & Guardrails

| Scenario | Handling |
|----------|----------|
| Medical disclaimer | Non-dismissible note at top of conversation: "This is not medical advice." |
| No matching doctors | AI message: "No specialists available. Try the general department or contact the hospital." |
| No available slots | Message + re-display doctor cards to pick another doctor |
| Model unavailable (even on iOS 26) | Check `SystemLanguageModel.default.availability`; fall back to `PatientSearchView` |
| Vague input | Model's `followUpQuestion` mechanism asks for more detail |
| Non-medical input | System prompt redirects: "I can help with health-related symptoms." |
| Session reset | "New conversation" nav bar button clears blocks, resets session |

---

## File Structure

### New Files

```
HMS_Team7/
├── Core/
│   └── Services/
│       └── SymptomAssistantService.swift
│
└── Features/
    └── Patient/
        └── Search/
            ├── AISymptomAssistantView.swift
            └── Components/
                ├── ConditionCardView.swift
                ├── DoctorRecommendationCard.swift
                └── SlotPickerView.swift
```

### Modified Files

- `PatientContentView.swift` — conditional search tab rendering
- `AppointmentBookingView.swift` — symptom path redirect + pre-filled convenience init

### Type Locations

- `PossibleCondition`, `ConversationBlock`, `AssistantPhase` — inside `AISymptomAssistantView.swift`
- `SymptomAnalysis`, `ConditionSuggestion` — inside `SymptomAssistantService.swift` as `@Generable`
