//
//  SignUpView.swift
//  HMS
//
//  Hospital Management System — Patient Account Creation
//  Clean, modern sign-up with animated value propositions
//

import SwiftUI
import AuthenticationServices
import Combine

struct SignUpView: View {
    @EnvironmentObject var auth: AuthService
    @Binding var authSheetState: AuthState
    @Environment(\.colorScheme) private var colorScheme

    @State private var errorMessage: String?
    @State private var isLoading = false
    @State private var loadingProvider: AuthProvider?
    @State private var hasAppeared = false
    @State private var activeFeature = 0

    enum AuthProvider { case google, apple }

    private let features: [(icon: String, title: String, subtitle: String, gradient: [Color])] = [
        ("waveform.path.ecg.rectangle", "Track Your Health", "Real-time vitals, lab results & prescriptions—all in one place", [.blue, .cyan]),
        ("calendar.badge.clock", "Book Appointments", "Schedule visits with doctors instantly, no phone calls needed", [.purple, .indigo]),
        ("doc.text.magnifyingglass", "Digital Records", "Access your complete medical history anytime, anywhere", [.orange, .pink]),
        ("lock.shield.fill", "Bank-Grade Security", "End-to-end encrypted with HIPAA-compliant infrastructure", [.green, .mint]),
    ]

    private let timer = Timer.publish(every: 3.5, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Spacer(minLength: 30)

                // MARK: - Animated Feature Showcase
                VStack(spacing: 20) {
                    // Animated icon
                    ZStack {
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: features[activeFeature].gradient.map { $0.opacity(0.2) } + [.clear],
                                    center: .center,
                                    startRadius: 10,
                                    endRadius: 60
                                )
                            )
                            .frame(width: 120, height: 120)

                        Circle()
                            .fill(.ultraThinMaterial)
                            .frame(width: 88, height: 88)

                        Image(systemName: features[activeFeature].icon)
                            .font(.system(size: 36, weight: .medium))
                            .foregroundStyle(
                                LinearGradient(
                                    colors: features[activeFeature].gradient,
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .contentTransition(.symbolEffect(.replace.downUp.byLayer))
                    }

                    VStack(spacing: 6) {
                        Text(features[activeFeature].title)
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .contentTransition(.numericText())

                        Text(features[activeFeature].subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(height: 44)
                            .contentTransition(.numericText())
                    }
                    .padding(.horizontal, 40)

                    // Carousel dots
                    HStack(spacing: 6) {
                        ForEach(0..<features.count, id: \.self) { i in
                            Capsule()
                                .fill(i == activeFeature ? features[activeFeature].gradient.first! : Color.secondary.opacity(0.25))
                                .frame(width: i == activeFeature ? 18 : 6, height: 6)
                                .animation(.spring(response: 0.4), value: activeFeature)
                        }
                    }
                }
                .opacity(hasAppeared ? 1 : 0)
                .offset(y: hasAppeared ? 0 : 20)
                .animation(.easeOut(duration: 0.6).delay(0.05), value: hasAppeared)
                .onReceive(timer) { _ in
                    withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) {
                        activeFeature = (activeFeature + 1) % features.count
                    }
                }

                Spacer().frame(height: 36)

                // MARK: - Header
                VStack(spacing: 6) {
                    Text("Join neuroQuest")
                        .font(.system(size: 28, weight: .bold, design: .rounded))

                    Text("Create your patient account to get started")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .opacity(hasAppeared ? 1 : 0)
                .offset(y: hasAppeared ? 0 : 15)
                .animation(.easeOut(duration: 0.5).delay(0.15), value: hasAppeared)

                Spacer().frame(height: 24)

                // MARK: - Sign-Up Buttons
                VStack(spacing: 14) {
                    Button {
                        Task { await performSocialSignUp(.google) }
                    } label: {
                        HStack(spacing: 12) {
                            if loadingProvider == .google {
                                ProgressView()
                                    .tint(.primary)
                            } else {
                                Image(systemName: "g.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(.blue, .blue.opacity(0.15))
                            }
                            Text("Sign up with Google")
                                .font(.headline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 22)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glass)
                    .disabled(isLoading)

                    Button {
                        Task { await performSocialSignUp(.apple) }
                    } label: {
                        HStack(spacing: 12) {
                            if loadingProvider == .apple {
                                ProgressView()
                                    .tint(colorScheme == .dark ? .black : .white)
                            } else {
                                Image(systemName: "apple.logo")
                                    .font(.title2)
                            }
                            Text("Sign up with Apple")
                                .font(.headline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 22)
                    }
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
                    .tint(colorScheme == .dark ? .white : .black)
                    .foregroundStyle(colorScheme == .dark ? .black : .white)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .disabled(isLoading)

                    if let error = errorMessage {
                        ErrorTextView(message: error)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .padding(.horizontal, 30)
                .opacity(hasAppeared ? 1 : 0)
                .offset(y: hasAppeared ? 0 : 20)
                .animation(.easeOut(duration: 0.5).delay(0.25), value: hasAppeared)

                Spacer().frame(height: 20)

                // MARK: - Terms
                Text("By continuing, you agree to our\n**Terms of Service** and **Privacy Policy**")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 50)
                    .opacity(hasAppeared ? 1 : 0)
                    .animation(.easeOut(duration: 0.5).delay(0.3), value: hasAppeared)

                Spacer().frame(height: 20)

                // MARK: - Switch to Login
                VStack(spacing: 8) {
                    Rectangle()
                        .fill(.secondary.opacity(0.2))
                        .frame(height: 0.5)
                        .padding(.horizontal, 50)

                    Button {
                        withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) {
                            authSheetState = .login
                        }
                    } label: {
                        Text("Already have an account? **Sign In**")
                            .font(.footnote)
                            .foregroundColor(.primary)
                    }
                }
                .padding(.bottom, 30)
                .opacity(hasAppeared ? 1 : 0)
                .animation(.easeOut(duration: 0.5).delay(0.35), value: hasAppeared)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            withAnimation { hasAppeared = true }
        }
    }

    // MARK: - Social Sign-Up Handler

    @MainActor
    private func performSocialSignUp(_ provider: AuthProvider) async {
        errorMessage = nil
        isLoading = true
        loadingProvider = provider

        do {
            switch provider {
            case .google:
                try await auth.signUpWithGoogle()
            case .apple:
                try await auth.signUpWithApple()
            }
            HapticService.success()

            withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) {
                if auth.isNewRegistration {
                    authSheetState = .onboardingPersonal
                } else {
                    auth.requestedAuthState = nil
                }
            }
        } catch let error as AuthError {
            HapticService.error()
            errorMessage = error.errorDescription
        } catch {
            HapticService.error()
            errorMessage = "An unexpected error occurred."
        }

        isLoading = false
        loadingProvider = nil
    }
}

#Preview {
    SignUpView(authSheetState: .constant(.signUp))
        .environmentObject(AuthService())
}
