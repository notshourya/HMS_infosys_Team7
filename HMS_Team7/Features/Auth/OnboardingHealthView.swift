//
//  OnboardingHealthView.swift
//  HMS
//
//  Hospital Management System — Onboarding Step 4: HealthKit Permissions
//

import SwiftUI

struct OnboardingHealthView: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var healthKitService: HealthKitService
    @Binding var authSheetState: AuthState

    @State private var hasAppeared = false
    @State private var healthEnabled = false
    @State private var isRequesting = false
    @State private var authError: String?

    private let healthPermissions = [
        ("heart.fill", "Heart Rate", "Continuous monitoring from Apple Watch"),
        ("waveform.path.ecg", "ECG Data", "Share ECG readings with your doctor"),
        ("figure.walk", "Activity", "Steps, exercise, and movement data"),
        ("bed.double.fill", "Sleep", "Sleep patterns and quality analysis"),
        ("lungs.fill", "Blood Oxygen", "SpO2 readings from wrist sensors"),
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                // MARK: - Progress
                OnboardingProgressBar(currentStep: 3)
                    .padding(.top, 16)
                    .padding(.horizontal, 30)
                    .opacity(hasAppeared ? 1 : 0)
                    .animation(.easeOut(duration: 0.4), value: hasAppeared)

                // MARK: - Header
                VStack(spacing: 8) {
                    Image(systemName: "heart.text.clipboard")
                        .font(.system(size: 44))
                        .foregroundStyle(.pink.gradient)
                        .symbolEffect(.pulse, options: .repeating.speed(0.5))

                    Text("Health Data Access")
                        .font(.system(size: 26, weight: .bold, design: .rounded))

                    Text("Securely share health metrics\nwith your care team")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 8)
                .opacity(hasAppeared ? 1 : 0)
                .offset(y: hasAppeared ? 0 : 15)
                .animation(.easeOut(duration: 0.5).delay(0.05), value: hasAppeared)

                // MARK: - Permissions List
                VStack(spacing: 10) {
                    ForEach(Array(healthPermissions.enumerated()), id: \.offset) { index, perm in
                        HStack(spacing: 14) {
                            Image(systemName: perm.0)
                                .font(.title3)
                                .foregroundStyle(.pink.gradient)
                                .frame(width: 32)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(perm.1)
                                    .font(.subheadline.bold())
                                Text(perm.2)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green.gradient)
                                .font(.subheadline)
                        }
                        .padding(14)
                        .glassCard()
                        .opacity(hasAppeared ? 1 : 0)
                        .offset(y: hasAppeared ? 0 : 15)
                        .animation(.easeOut(duration: 0.4).delay(0.1 + Double(index) * 0.06), value: hasAppeared)
                    }
                }
                .padding(.horizontal, 30)

                // MARK: - Enable Button
                VStack(spacing: 12) {
                    Button {
                        isRequesting = true
                        authError = nil
                        Task {
                            await healthKitService.requestAuthorization()
                            await MainActor.run {
                                isRequesting = false
                                if let err = healthKitService.authorizationError {
                                    authError = err
                                } else {
                                    withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) {
                                        healthEnabled = true
                                    }
                                    Task { await healthKitService.fetchAllVitals() }
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                                        withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) {
                                            authSheetState = .onboardingWatch
                                        }
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack {
                            if isRequesting {
                                ProgressView()
                                    .tint(.white)
                            } else {
                                Image(systemName: healthEnabled ? "checkmark.circle.fill" : "heart.fill")
                            }
                            Text(healthEnabled ? "Enabled!" : "Enable Health Access")
                                .font(.headline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glassProminent)
                    .tint(healthEnabled ? Color.green.gradient : Color.pink.gradient)
                    .disabled(isRequesting || healthEnabled)

                    if let error = authError {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Text(error)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    Button {
                        withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) {
                            authSheetState = .onboardingWatch
                        }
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

                Spacer(minLength: 30)
            }
        }
        .onAppear {
            withAnimation { hasAppeared = true }
        }
    }
}

#Preview {
    OnboardingHealthView(authSheetState: .constant(.onboardingHealth))
        .environmentObject(AuthService())
        .environmentObject(HealthKitService())
}
