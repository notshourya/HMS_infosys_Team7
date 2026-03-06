//
//  OnboardingPersonalView.swift
//  HMS
//
//  Hospital Management System — Onboarding Step 1: Personal Details
//  Collects: Full Name, Date of Birth, Gender, Phone, Emergency Contact
//  Validation: Full name & phone required
//

import SwiftUI

struct OnboardingPersonalView: View {
    @EnvironmentObject var auth: AuthService
    @Binding var authSheetState: AuthState

    @State private var hasAppeared = false
    @State private var fullName: String = ""
    @State private var dateOfBirth = Calendar.current.date(byAdding: .year, value: -25, to: Date())!
    @State private var selectedGender: Gender = .male
    @State private var phoneNumber: String = ""
    @State private var emergencyName: String = ""
    @State private var emergencyPhone: String = ""
    @State private var showDatePicker = false

    // Validation
    @State private var showValidation = false

    enum Gender: String, CaseIterable, Identifiable {
        case male = "Male"
        case female = "Female"
        case other = "Other"
        var id: String { rawValue }
    }

    private var nameValid: Bool { !fullName.trimmingCharacters(in: .whitespaces).isEmpty }
    private var phoneValid: Bool { phoneNumber.trimmingCharacters(in: .whitespaces).count >= 10 }
    private var isFormValid: Bool { nameValid && phoneValid }

    private var formattedDOB: String {
        dateOfBirth.formatted(date: .abbreviated, time: .omitted)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                // MARK: - Progress
                OnboardingProgressBar(currentStep: 0)
                    .padding(.top, 16)
                    .padding(.horizontal, 30)
                    .opacity(hasAppeared ? 1 : 0)
                    .animation(.easeOut(duration: 0.4), value: hasAppeared)

                // MARK: - Header
                VStack(spacing: 8) {
                    Image(systemName: "person.text.rectangle")
                        .font(.system(size: 44))
                        .foregroundStyle(.blue.gradient)
                        .symbolEffect(.pulse, options: .repeating.speed(0.5))

                    Text("Personal Details")
                        .font(.system(size: 26, weight: .bold, design: .rounded))

                    Text("Tell us a bit about yourself")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 8)
                .opacity(hasAppeared ? 1 : 0)
                .offset(y: hasAppeared ? 0 : 15)
                .animation(.easeOut(duration: 0.5).delay(0.05), value: hasAppeared)

                // MARK: - Form Fields
                VStack(spacing: 16) {
                    // Full Name — Required
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 4) {
                            Label("Full Name", systemImage: "person.fill")
                                .font(.caption.bold())
                                .foregroundStyle(.secondary)
                            Text("*")
                                .font(.caption.bold())
                                .foregroundStyle(.red)
                        }

                        TextField("Enter your full name", text: $fullName)
                            .font(.body)
                            .padding(14)
                            .glassCard()
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .strokeBorder(showValidation && !nameValid ? Color.red.opacity(0.6) : Color.clear, lineWidth: 1)
                            )

                        if showValidation && !nameValid {
                            Text("Full name is required")
                                .font(.caption2)
                                .foregroundStyle(.red)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                    .opacity(hasAppeared ? 1 : 0)
                    .offset(y: hasAppeared ? 0 : 15)
                    .animation(.easeOut(duration: 0.4).delay(0.1), value: hasAppeared)

                    // Date of Birth
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Date of Birth", systemImage: "calendar")
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)

                        Button {
                            withAnimation(.spring(response: 0.3)) {
                                showDatePicker.toggle()
                            }
                        } label: {
                            HStack {
                                Text(formattedDOB)
                                    .font(.body)
                                    .foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: "chevron.down")
                                    .font(.caption.bold())
                                    .foregroundStyle(.secondary)
                                    .rotationEffect(.degrees(showDatePicker ? 180 : 0))
                            }
                            .padding(14)
                            .glassCard()
                        }

                        if showDatePicker {
                            DatePicker(
                                "Date of Birth",
                                selection: $dateOfBirth,
                                in: ...Date(),
                                displayedComponents: .date
                            )
                            .datePickerStyle(.wheel)
                            .labelsHidden()
                            .frame(maxHeight: 160)
                            .clipped()
                            .transition(.opacity.combined(with: .scale(scale: 0.95, anchor: .top)))
                        }
                    }
                    .opacity(hasAppeared ? 1 : 0)
                    .offset(y: hasAppeared ? 0 : 15)
                    .animation(.easeOut(duration: 0.4).delay(0.15), value: hasAppeared)

                    // Gender
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Gender", systemImage: "figure.stand")
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)

                        Picker("Gender", selection: $selectedGender) {
                            ForEach(Gender.allCases) { gender in
                                Text(gender.rawValue).tag(gender)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                    .opacity(hasAppeared ? 1 : 0)
                    .offset(y: hasAppeared ? 0 : 15)
                    .animation(.easeOut(duration: 0.4).delay(0.2), value: hasAppeared)

                    // Phone Number — Required
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 4) {
                            Label("Phone Number", systemImage: "phone.fill")
                                .font(.caption.bold())
                                .foregroundStyle(.secondary)
                            Text("*")
                                .font(.caption.bold())
                                .foregroundStyle(.red)
                        }

                        TextField("Your phone number", text: $phoneNumber)
                            .font(.body)
                            .keyboardType(.phonePad)
                            .padding(14)
                            .glassCard()
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .strokeBorder(showValidation && !phoneValid ? Color.red.opacity(0.6) : Color.clear, lineWidth: 1)
                            )

                        if showValidation && !phoneValid {
                            Text("Valid phone number is required (10+ digits)")
                                .font(.caption2)
                                .foregroundStyle(.red)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                    .opacity(hasAppeared ? 1 : 0)
                    .offset(y: hasAppeared ? 0 : 15)
                    .animation(.easeOut(duration: 0.4).delay(0.25), value: hasAppeared)

                    // Emergency Contact
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Emergency Contact", systemImage: "staroflife.fill")
                            .font(.caption.bold())
                            .foregroundStyle(.orange)

                        HStack(spacing: 10) {
                            TextField("Contact name", text: $emergencyName)
                                .font(.body)
                                .padding(14)
                                .glassCard()

                            TextField("Phone", text: $emergencyPhone)
                                .font(.body)
                                .keyboardType(.phonePad)
                                .padding(14)
                                .glassCard()
                                .frame(maxWidth: 140)
                        }
                    }
                    .opacity(hasAppeared ? 1 : 0)
                    .offset(y: hasAppeared ? 0 : 15)
                    .animation(.easeOut(duration: 0.4).delay(0.3), value: hasAppeared)
                }
                .padding(.horizontal, 30)

                // MARK: - Continue Button
                Button {
                    attemptContinue()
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
                .tint(Color.blue.gradient)
                .padding(.horizontal, 30)
                .padding(.top, 4)
                .opacity(hasAppeared ? 1 : 0)
                .offset(y: hasAppeared ? 0 : 15)
                .animation(.easeOut(duration: 0.5).delay(0.35), value: hasAppeared)

                // Note
                Text("Fields marked * are required. You can update others later in Settings.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 50)
                    .padding(.bottom, 30)
                    .opacity(hasAppeared ? 1 : 0)
                    .animation(.easeOut(duration: 0.5).delay(0.4), value: hasAppeared)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            if fullName.isEmpty {
                fullName = auth.onboardingData.fullName
            }
            withAnimation { hasAppeared = true }
        }
    }

    private func attemptContinue() {
        withAnimation(.spring(response: 0.3)) {
            showValidation = true
        }

        guard isFormValid else {
            HapticService.error()
            return
        }

        auth.onboardingData.fullName = fullName.trimmingCharacters(in: .whitespaces)
        auth.onboardingData.dateOfBirth = dateOfBirth
        auth.onboardingData.gender = selectedGender.rawValue
        auth.onboardingData.phoneNumber = phoneNumber
        auth.onboardingData.emergencyContactName = emergencyName
        auth.onboardingData.emergencyContactPhone = emergencyPhone

        HapticService.success()
        withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) {
            authSheetState = .onboardingMedical
        }
    }
}

// MARK: - Minimal Onboarding Progress Bar

struct OnboardingProgressBar: View {
    let currentStep: Int
    private let totalSteps = 5
    private let stepIcons: [String] = ["person.fill", "heart.fill", "doc.fill", "bolt.heart.fill", "applewatch"]

    var body: some View {
        VStack(spacing: 8) {
            // Thin segmented progress track
            HStack(spacing: 4) {
                ForEach(0..<totalSteps, id: \.self) { step in
                    Capsule()
                        .fill(step <= currentStep ? Color.blue : Color.secondary.opacity(0.15))
                        .frame(height: 3)
                        .animation(.easeInOut(duration: 0.35), value: currentStep)
                }
            }

            // Small step label
            HStack {
                Image(systemName: stepIcons[currentStep])
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.blue)
                Text("Step \(currentStep + 1) of \(totalSteps)")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

#Preview {
    OnboardingPersonalView(authSheetState: .constant(.onboardingPersonal))
        .environmentObject(AuthService())
}
