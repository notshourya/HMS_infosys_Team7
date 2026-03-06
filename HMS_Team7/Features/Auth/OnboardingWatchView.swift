//
//  OnboardingWatchView.swift
//  HMS
//
//  Hospital Management System — Onboarding Step 5: Apple Watch Pairing
//

import SwiftUI

struct OnboardingWatchView: View {
    @EnvironmentObject var auth: AuthService
    @Binding var authSheetState: AuthState

    @State private var hasAppeared = false
    @State private var isPairing = false
    @State private var isCompleting = false

    private let watchFeatures = [
        ("applewatch.radiowaves.left.and.right", "Real-time Vitals", "Heart rate, SpO2, and activity monitoring"),
        ("bell.badge.fill", "Smart Reminders", "Medication and appointment alerts"),
        ("exclamationmark.triangle.fill", "Emergency SOS", "Quick access to your care team"),
        ("chart.line.uptrend.xyaxis", "Health Trends", "Glanceable insights throughout the day"),
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                // MARK: - Progress
                OnboardingProgressBar(currentStep: 4)
                    .padding(.top, 16)
                    .padding(.horizontal, 30)
                    .opacity(hasAppeared ? 1 : 0)
                    .animation(.easeOut(duration: 0.4), value: hasAppeared)

                // MARK: - Header
                VStack(spacing: 8) {
                    Image(systemName: "applewatch.watchface")
                        .font(.system(size: 44))
                        .foregroundStyle(.cyan.gradient)
                        .symbolEffect(.bounce, options: .repeating.speed(0.3))

                    Text("Apple Watch")
                        .font(.system(size: 26, weight: .bold, design: .rounded))

                    Text("Pair your Apple Watch for continuous\nhealth monitoring")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 8)
                .opacity(hasAppeared ? 1 : 0)
                .offset(y: hasAppeared ? 0 : 15)
                .animation(.easeOut(duration: 0.5).delay(0.05), value: hasAppeared)

                // MARK: - Watch Features
                VStack(spacing: 10) {
                    ForEach(Array(watchFeatures.enumerated()), id: \.offset) { index, feature in
                        HStack(spacing: 14) {
                            Image(systemName: feature.0)
                                .font(.title3)
                                .foregroundStyle(.cyan.gradient)
                                .frame(width: 32)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(feature.1)
                                    .font(.subheadline.bold())
                                Text(feature.2)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()
                        }
                        .padding(14)
                        .glassCard()
                        .opacity(hasAppeared ? 1 : 0)
                        .offset(y: hasAppeared ? 0 : 15)
                        .animation(.easeOut(duration: 0.4).delay(0.1 + Double(index) * 0.06), value: hasAppeared)
                    }
                }
                .padding(.horizontal, 30)

                // MARK: - Buttons
                VStack(spacing: 12) {
                    // Pair Watch
                    Button {
                        withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) {
                            isPairing = true
                        }
                        // In production: initiate WatchConnectivity session
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                            withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) {
                                isPairing = false
                            }
                            finishOnboarding()
                        }
                    } label: {
                        HStack {
                            if isPairing {
                                ProgressView()
                                    .tint(.white)
                            } else {
                                Image(systemName: "applewatch.and.arrow.forward")
                                Text("Pair Apple Watch")
                                    .font(.headline.weight(.semibold))
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glassProminent)
                    .tint(Color.cyan.gradient)
                    .disabled(isPairing || isCompleting)

                    // Complete without Watch
                    Button {
                        finishOnboarding()
                    } label: {
                        HStack {
                            if isCompleting {
                                ProgressView()
                                    .tint(.primary)
                                    .scaleEffect(0.8)
                            }
                            Text(isCompleting ? "Setting up..." : "Complete Setup")
                                .font(.footnote.bold())
                                .foregroundColor(isCompleting ? .secondary : .primary)
                        }
                    }
                    .disabled(isPairing || isCompleting)
                }
                .padding(.horizontal, 30)
                .padding(.top, 4)
                .opacity(hasAppeared ? 1 : 0)
                .offset(y: hasAppeared ? 0 : 15)
                .animation(.easeOut(duration: 0.5).delay(0.35), value: hasAppeared)

                // Celebration text
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .foregroundStyle(.yellow.gradient)
                    Text("You're almost done!")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 8)
                .opacity(hasAppeared ? 1 : 0)
                .animation(.easeOut(duration: 0.5).delay(0.4), value: hasAppeared)

                Spacer(minLength: 30)
            }
        }
        .onAppear {
            withAnimation { hasAppeared = true }
        }
    }

    private func finishOnboarding() {
        isCompleting = true
        HapticService.success()

        Task {
            await auth.completeOnboarding()
        }
    }
}

#Preview {
    OnboardingWatchView(authSheetState: .constant(.onboardingWatch))
        .environmentObject(AuthService())
}
