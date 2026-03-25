//
//  OnboardingHealthView.swift
//  HMS
//
//  Hospital Management System — Onboarding Step 2: HealthKit Permissions
//

import SwiftUI

struct OnboardingHealthView: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var healthKitService: HealthKitService
    @Binding var authSheetState: AuthState

    @State private var hasAppeared = false
    @State private var healthEnabled = false
    @State private var isRequesting = false
    @State private var isSyncing = false
    @State private var authError: String?

    // Preview cards — show the user exactly what they'll see after granting access
    private let previewMetrics: [(icon: String, label: String, value: String, unit: String, color: Color)] = [
        ("heart.fill",      "Heart Rate",   "72",    "BPM",   .red),
        ("lungs.fill",      "SpO2",         "98",    "%",     .cyan),
        ("figure.walk",     "Steps",        "6,842", "today", .green),
        ("bed.double.fill", "Sleep",        "7.4",   "hrs",   .indigo),
        ("drop.fill",       "Blood Press.", "118/76","mmHg",  .orange),
        ("waveform.ecg",    "HRV",          "48",    "ms",    .pink),
    ]

    private let healthPermissions = [
        ("heart.fill",     "Heart Rate & HRV",  "Beat-by-beat data from iPhone & Watch"),
        ("figure.walk",    "Activity & Steps",  "Daily movement, exercise, energy burned"),
        ("bed.double.fill","Sleep Analysis",    "Sleep duration and quality patterns"),
        ("lungs.fill",     "Blood Oxygen",      "SpO2 readings from Apple Watch"),
        ("drop.fill",      "Blood Pressure",    "Readings from connected health devices"),
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                // MARK: - Progress
                OnboardingProgressBar(currentStep: 1)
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

                    Text("Your Live Health Data")
                        .font(.system(size: 26, weight: .bold, design: .rounded))

                    Text("See real-time vitals on your dashboard\nand share insights with your care team")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 8)
                .opacity(hasAppeared ? 1 : 0)
                .offset(y: hasAppeared ? 0 : 15)
                .animation(.easeOut(duration: 0.5).delay(0.05), value: hasAppeared)

                // MARK: - Dashboard Preview Cards
                VStack(alignment: .leading, spacing: 8) {
                    Text("What you'll see on your dashboard")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 30)
                        .opacity(hasAppeared ? 1 : 0)
                        .animation(.easeOut(duration: 0.4).delay(0.1), value: hasAppeared)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(Array(previewMetrics.enumerated()), id: \.offset) { index, m in
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Image(systemName: m.icon)
                                            .font(.subheadline)
                                            .foregroundStyle(m.color.gradient)
                                        Spacer()
                                        Circle().fill(.green).frame(width: 7, height: 7)
                                    }
                                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                                        Text(m.value)
                                            .font(.title3.bold().monospacedDigit())
                                        Text(m.unit)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Text(m.label)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                .frame(width: 100)
                                .padding(12)
                                .glassCard()
                                .opacity(hasAppeared ? 1 : 0)
                                .offset(x: hasAppeared ? 0 : 20)
                                .animation(.easeOut(duration: 0.4).delay(0.12 + Double(index) * 0.05), value: hasAppeared)
                            }
                        }
                        .padding(.horizontal, 30)
                    }
                }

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
                        .animation(.easeOut(duration: 0.4).delay(0.25 + Double(index) * 0.06), value: hasAppeared)
                    }
                }
                .padding(.horizontal, 30)

                // MARK: - Connect Button
                VStack(spacing: 12) {
                    Button {
                        isRequesting = true
                        authError = nil
                        Task {
                            _ = await healthKitService.requestAuthorization()
                            await MainActor.run {
                                isRequesting = false
                                if let err = healthKitService.authorizationError {
                                    authError = err
                                } else {
                                    withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) {
                                        healthEnabled = true
                                        isSyncing = true
                                    }
                                    Task {
                                        // Fetch characteristics for Medical pre-fill + vitals in parallel
                                        async let chars: Void = healthKitService.fetchCharacteristics()
                                        async let vitals: Void = healthKitService.fetchAllVitals()
                                        _ = await (chars, vitals)
                                        await MainActor.run {
                                            withAnimation { isSyncing = false }
                                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                                                withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) {
                                                    authSheetState = .onboardingMedical
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack {
                            if isRequesting {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: healthEnabled ? "checkmark.circle.fill" : "heart.fill")
                            }
                            Text(healthEnabled ? "Connected!" : "Connect HealthKit")
                                .font(.headline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glassProminent)
                    .tint(healthEnabled ? Color.green.gradient : Color.pink.gradient)
                    .disabled(isRequesting || healthEnabled)

                    // Syncing indicator
                    if isSyncing {
                        HStack(spacing: 8) {
                            ProgressView()
                                .scaleEffect(0.8)
                            Text("Syncing your health profile…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }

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
                            authSheetState = .onboardingMedical
                        }
                    } label: {
                        Text("Set Up Later")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }

                    Text("You can connect anytime from your profile")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 30)
                .padding(.top, 4)
                .opacity(hasAppeared ? 1 : 0)
                .offset(y: hasAppeared ? 0 : 15)
                .animation(.easeOut(duration: 0.5).delay(0.5), value: hasAppeared)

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
