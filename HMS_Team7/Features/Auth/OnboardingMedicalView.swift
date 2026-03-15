//
//  OnboardingMedicalView.swift
//  HMS
//
//  Hospital Management System — Onboarding Step 2: Medical Profile
//  Collects: Blood Type, Height (slider), Weight (slider), Allergies, Conditions, Medications
//

import SwiftUI

struct OnboardingMedicalView: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var healthKitService: HealthKitService
    @Binding var authSheetState: AuthState

    @State private var hasAppeared = false
    @State private var selectedBloodType: String = "Not sure"
    @State private var heightCm: Double = 170
    @State private var weightKg: Double = 70
    @State private var allergyInput: String = ""
    @State private var allergies: [String] = []
    @State private var conditionInput: String = ""
    @State private var conditions: [String] = []
    @State private var medicationInput: String = ""
    @State private var medications: [String] = []

    // HealthKit pre-fill tracking
    @State private var bloodTypeFromHK = false
    @State private var heightFromHK = false
    @State private var weightFromHK = false
    private var hkPrefilled: Bool { bloodTypeFromHK || heightFromHK || weightFromHK }

    private let bloodTypes = ["A+", "A-", "B+", "B-", "AB+", "AB-", "O+", "O-", "Not sure"]

    // Slider ranges
    private let heightRange: ClosedRange<Double> = 100...220
    private let weightRange: ClosedRange<Double> = 30...200

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                // MARK: - Progress
                OnboardingProgressBar(currentStep: 2)
                    .padding(.top, 16)
                    .padding(.horizontal, 30)
                    .opacity(hasAppeared ? 1 : 0)
                    .animation(.easeOut(duration: 0.4), value: hasAppeared)

                // MARK: - Header
                VStack(spacing: 8) {
                    Image(systemName: "heart.text.square")
                        .font(.system(size: 44))
                        .foregroundStyle(.pink.gradient)
                        .symbolEffect(.pulse, options: .repeating.speed(0.5))

                    Text("Medical Profile")
                        .font(.system(size: 26, weight: .bold, design: .rounded))

                    Text("Help your doctors understand your health better")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                }
                .padding(.top, 8)
                .opacity(hasAppeared ? 1 : 0)
                .offset(y: hasAppeared ? 0 : 15)
                .animation(.easeOut(duration: 0.5).delay(0.05), value: hasAppeared)

                // MARK: - HK Pre-fill Banner
                if hkPrefilled {
                    HStack(spacing: 10) {
                        Image(systemName: "heart.fill")
                            .foregroundStyle(.pink.gradient)
                            .font(.subheadline)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Pre-filled from Apple Health")
                                .font(.caption.bold())
                            Text("Review and adjust if needed")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green.gradient)
                            .font(.subheadline)
                    }
                    .padding(14)
                    .glassCard()
                    .padding(.horizontal, 30)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                // MARK: - Form
                VStack(spacing: 18) {
                    // Blood Type
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Label("Blood Type", systemImage: "drop.fill")
                                .font(.caption.bold())
                                .foregroundStyle(.red)
                            if bloodTypeFromHK {
                                hkBadge
                            }
                        }

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(bloodTypes, id: \.self) { type in
                                    Button {
                                        withAnimation(.spring(response: 0.3)) {
                                            selectedBloodType = type
                                        }
                                    } label: {
                                        Text(type)
                                            .font(.caption.bold())
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 8)
                                            .foregroundStyle(selectedBloodType == type ? .white : .primary)
                                            .background {
                                                if selectedBloodType == type {
                                                    Capsule()
                                                        .fill(Color.red.gradient)
                                                } else {
                                                    Capsule()
                                                        .fill(.ultraThinMaterial)
                                                }
                                            }
                                    }
                                    .buttonStyle(.plain)
                                    .sensoryFeedback(.selection, trigger: selectedBloodType)
                                }
                            }
                        }
                    }
                    .opacity(hasAppeared ? 1 : 0)
                    .offset(y: hasAppeared ? 0 : 15)
                    .animation(.easeOut(duration: 0.4).delay(0.1), value: hasAppeared)

                    // Height Slider
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            HStack(spacing: 6) {
                                Label("Height", systemImage: "ruler")
                                    .font(.caption.bold())
                                    .foregroundStyle(.secondary)
                                if heightFromHK { hkBadge }
                            }
                            Spacer()
                            Text(heightDisplayString)
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                                .foregroundStyle(.blue)
                                .contentTransition(.numericText(value: heightCm))
                        }

                        Slider(value: $heightCm, in: heightRange, step: 1) {
                            Text("Height")
                        } minimumValueLabel: {
                            Text("\(Int(heightRange.lowerBound))")
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                        } maximumValueLabel: {
                            Text("\(Int(heightRange.upperBound))")
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                        }
                        .tint(.blue)
                    }
                    .padding(14)
                    .glassCard()
                    .opacity(hasAppeared ? 1 : 0)
                    .offset(y: hasAppeared ? 0 : 15)
                    .animation(.easeOut(duration: 0.4).delay(0.15), value: hasAppeared)

                    // Weight Slider
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            HStack(spacing: 6) {
                                Label("Weight", systemImage: "scalemass")
                                    .font(.caption.bold())
                                    .foregroundStyle(.secondary)
                                if weightFromHK { hkBadge }
                            }
                            Spacer()
                            Text(weightDisplayString)
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                                .foregroundStyle(.orange)
                                .contentTransition(.numericText(value: weightKg))
                        }

                        Slider(value: $weightKg, in: weightRange, step: 0.5) {
                            Text("Weight")
                        } minimumValueLabel: {
                            Text("\(Int(weightRange.lowerBound))")
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                        } maximumValueLabel: {
                            Text("\(Int(weightRange.upperBound))")
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                        }
                        .tint(.orange)
                    }
                    .padding(14)
                    .glassCard()
                    .opacity(hasAppeared ? 1 : 0)
                    .offset(y: hasAppeared ? 0 : 15)
                    .animation(.easeOut(duration: 0.4).delay(0.2), value: hasAppeared)

                    // BMI indicator
                    let bmi = weightKg / pow(heightCm / 100, 2)
                    HStack(spacing: 8) {
                        Image(systemName: "chart.bar.fill")
                            .font(.caption)
                            .foregroundStyle(bmiColor(bmi).gradient)
                        Text("BMI: \(bmi, specifier: "%.1f")")
                            .font(.caption.bold())
                            .foregroundStyle(bmiColor(bmi))
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Text(bmiCategory(bmi))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                    .opacity(hasAppeared ? 1 : 0)
                    .animation(.easeOut(duration: 0.4).delay(0.22), value: hasAppeared)

                    // Allergies
                    tagInputSection(
                        title: "Allergies",
                        icon: "exclamationmark.triangle.fill",
                        iconColor: .orange,
                        placeholder: "e.g. Penicillin, Peanuts",
                        tagColor: .orange,
                        input: $allergyInput,
                        tags: $allergies
                    )
                    .opacity(hasAppeared ? 1 : 0)
                    .offset(y: hasAppeared ? 0 : 15)
                    .animation(.easeOut(duration: 0.4).delay(0.25), value: hasAppeared)

                    // Existing Conditions
                    tagInputSection(
                        title: "Existing Conditions",
                        icon: "stethoscope",
                        iconColor: .purple,
                        placeholder: "e.g. Diabetes, Asthma",
                        tagColor: .purple,
                        input: $conditionInput,
                        tags: $conditions
                    )
                    .opacity(hasAppeared ? 1 : 0)
                    .offset(y: hasAppeared ? 0 : 15)
                    .animation(.easeOut(duration: 0.4).delay(0.3), value: hasAppeared)

                    // Current Medications
                    tagInputSection(
                        title: "Current Medications",
                        icon: "pills.fill",
                        iconColor: .teal,
                        placeholder: "e.g. Metformin 500mg",
                        tagColor: .teal,
                        input: $medicationInput,
                        tags: $medications
                    )
                    .opacity(hasAppeared ? 1 : 0)
                    .offset(y: hasAppeared ? 0 : 15)
                    .animation(.easeOut(duration: 0.4).delay(0.35), value: hasAppeared)
                }
                .padding(.horizontal, 30)

                // MARK: - Buttons
                VStack(spacing: 12) {
                    Button {
                        saveAndContinue()
                    } label: {
                        HStack {
                            Text("Continue")
                                .font(.headline.weight(.semibold))
                            Image(systemName: "arrow.right")
                                .font(.headline)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glassProminent)
                    .tint(Color.pink.gradient)

                    Button {
                        skipAndContinue()
                    } label: {
                        Text("Skip for Now")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.horizontal, 30)
                .padding(.top, 4)
                .opacity(hasAppeared ? 1 : 0)
                .offset(y: hasAppeared ? 0 : 15)
                .animation(.easeOut(duration: 0.5).delay(0.4), value: hasAppeared)

                Text("All data is encrypted and only visible to your care team.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 50)
                    .padding(.bottom, 30)
                    .opacity(hasAppeared ? 1 : 0)
                    .animation(.easeOut(duration: 0.5).delay(0.45), value: hasAppeared)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            withAnimation { hasAppeared = true }
            prefillFromHealthKit()
        }
    }

    // MARK: - HK Badge

    private var hkBadge: some View {
        HStack(spacing: 3) {
            Image(systemName: "heart.fill")
                .font(.system(size: 8))
            Text("HK")
                .font(.system(size: 8, weight: .bold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(.pink.gradient, in: Capsule())
    }

    // MARK: - HealthKit Pre-fill

    private func prefillFromHealthKit() {
        let chars = healthKitService.hkCharacteristics
        guard chars.hasAnyData else { return }

        withAnimation(.spring(response: 0.5)) {
            if let bt = chars.bloodType, bloodTypes.contains(bt) {
                selectedBloodType = bt
                bloodTypeFromHK = true
            }
            if let ht = chars.heightCm, ht > 0 {
                heightCm = max(Double(heightRange.lowerBound), min(Double(heightRange.upperBound), ht))
                heightFromHK = true
            }
            if let wt = chars.weightKg, wt > 0 {
                weightKg = max(Double(weightRange.lowerBound), min(Double(weightRange.upperBound), wt))
                weightFromHK = true
            }
        }
    }

    // MARK: - Display Helpers

    private var heightDisplayString: String {
        let feet = Int(heightCm / 30.48)
        let inches = Int((heightCm.truncatingRemainder(dividingBy: 30.48)) / 2.54)
        return "\(Int(heightCm)) cm (\(feet)′\(inches)″)"
    }

    private var weightDisplayString: String {
        let lbs = weightKg * 2.20462
        return "\(String(format: "%.1f", weightKg)) kg (\(Int(lbs)) lbs)"
    }

    private func bmiColor(_ bmi: Double) -> Color {
        switch bmi {
        case ..<18.5: return .blue
        case 18.5..<25: return .green
        case 25..<30: return .orange
        default: return .red
        }
    }

    private func bmiCategory(_ bmi: Double) -> String {
        switch bmi {
        case ..<18.5: return "Underweight"
        case 18.5..<25: return "Normal"
        case 25..<30: return "Overweight"
        default: return "Obese"
        }
    }

    // MARK: - Tag Input Section

    @ViewBuilder
    private func tagInputSection(
        title: String,
        icon: String,
        iconColor: Color,
        placeholder: String,
        tagColor: Color,
        input: Binding<String>,
        tags: Binding<[String]>
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon)
                .font(.caption.bold())
                .foregroundStyle(iconColor)

            HStack(spacing: 8) {
                TextField(placeholder, text: input)
                    .font(.body)
                    .onSubmit {
                        addTag(input: input, tags: tags)
                    }

                Button {
                    addTag(input: input, tags: tags)
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3)
                        .foregroundStyle(tagColor.gradient)
                }
                .disabled(input.wrappedValue.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(12)
            .glassCard()

            if !tags.wrappedValue.isEmpty {
                WrappingHStack(alignment: .leading, spacing: 6) {
                    ForEach(tags.wrappedValue, id: \.self) { tag in
                        HStack(spacing: 4) {
                            Text(tag)
                                .font(.caption.bold())
                            Button {
                                withAnimation(.spring(response: 0.3)) {
                                    tags.wrappedValue.removeAll { $0 == tag }
                                }
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.caption2)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .foregroundStyle(tagColor)
                        .background(tagColor.opacity(0.12), in: Capsule())
                        .transition(.scale.combined(with: .opacity))
                    }
                }
            }
        }
    }

    private func addTag(input: Binding<String>, tags: Binding<[String]>) {
        let trimmed = input.wrappedValue.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !tags.wrappedValue.contains(trimmed) else { return }
        withAnimation(.spring(response: 0.3)) {
            tags.wrappedValue.append(trimmed)
        }
        input.wrappedValue = ""
        HapticService.selection()
    }

    private func saveAndContinue() {
        auth.onboardingData.bloodType = selectedBloodType == "Not sure" ? nil : selectedBloodType
        auth.onboardingData.height = "\(Int(heightCm))"
        auth.onboardingData.weight = String(format: "%.1f", weightKg)
        auth.onboardingData.allergies = allergies
        auth.onboardingData.existingConditions = conditions
        auth.onboardingData.currentMedications = medications

        HapticService.success()
        withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) {
            authSheetState = .onboardingRecords
        }
    }

    private func skipAndContinue() {
        withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) {
            authSheetState = .onboardingRecords
        }
    }
}

#Preview {
    OnboardingMedicalView(authSheetState: .constant(.onboardingMedical))
        .environmentObject(AuthService())
        .environmentObject(HealthKitService())
}
