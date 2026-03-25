//
//  LoginView.swift
//  HMS_Team7
//
//  Hospital Management System — Patient Auth (Sign In / Sign Up)
//  Google and Apple handle both new and returning patients.
//  Staff access is a separate flow via "Staff Portal".
//

import SwiftUI
import SpriteKit

struct LoginView: View {
    @EnvironmentObject var auth: AuthService
    @Binding var authSheetState: AuthState
    @Environment(\.colorScheme) private var colorScheme

    @State private var errorMessage: String?
    @State private var isLoading = false
    @State private var loadingProvider: AuthProvider?
    @State private var hasAppeared = false
    @State private var showParticles = false

    enum AuthProvider { case google, apple }

    private let particleColors: [Color] = [.blue, .teal, .cyan]
    private let gradient = Gradient(colors: [.blue, .teal, .cyan])

    var body: some View {
        ZStack {
            // ── Layer 1: Gradient background ────────────────────────────────
            RadialGradient(
                gradient: Gradient(colors: [Color.blue.opacity(0.18), Color(.systemGroupedBackground)]),
                center: .top,
                startRadius: 0,
                endRadius: ((UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen.bounds.height ?? 800) * 0.85
            )
            .ignoresSafeArea()

            // ── Layer 2: SpriteKit particles ────────────────────────────────
            if showParticles {
                SpriteView(scene: ParticleScene(colors: particleColors), options: [.allowsTransparency])
                    .ignoresSafeArea()
                    .opacity(0.65)
                    .transition(.opacity)
            }

            // ── Layer 3: Content ────────────────────────────────────────────
            VStack(spacing: 0) {
                Spacer()

                // MARK: - Branding
                VStack(spacing: 20) {
                    // Upgraded logo — glow ring + glass backdrop
                    ZStack {
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [Color.blue.opacity(0.28), Color.cyan.opacity(0.12), .clear],
                                    center: .center,
                                    startRadius: 30,
                                    endRadius: 90
                                )
                            )
                            .frame(width: 180, height: 180)
                            .blur(radius: 18)

                        RoundedRectangle(cornerRadius: 30)
                            .fill(.ultraThinMaterial)
                            .frame(width: 90, height: 90)
                            .overlay(
                                RoundedRectangle(cornerRadius: 30)
                                    .stroke(
                                        LinearGradient(
                                            colors: [.blue.opacity(0.55), .cyan.opacity(0.3)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        ),
                                        lineWidth: 1
                                    )
                            )
                            .shadow(color: .blue.opacity(0.22), radius: 18, y: 7)

                        Image(systemName: "cross.case.fill")
                            .font(.system(size: 36, weight: .medium))
                            .foregroundStyle(
                                LinearGradient(
                                    gradient: gradient,
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    }
                    .opacity(hasAppeared ? 1 : 0)
                    .scaleEffect(hasAppeared ? 1 : 0.6)
                    .animation(.spring(response: 0.6, dampingFraction: 0.7), value: hasAppeared)

                    VStack(spacing: 6) {
                        Text("Welcome to HMS")
                            .font(.system(size: 30, weight: .bold, design: .rounded))

                        Text("Sign in or create your patient account")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .opacity(hasAppeared ? 1 : 0)
                    .offset(y: hasAppeared ? 0 : 15)
                    .animation(.easeOut(duration: 0.5).delay(0.1), value: hasAppeared)
                }

                Spacer().frame(height: 48)

                // MARK: - Social Buttons
                VStack(spacing: 14) {
                    Button {
                        Task { await performSocialLogin(.google) }
                    } label: {
                        HStack(spacing: 12) {
                            if loadingProvider == .google {
                                ProgressView().tint(.primary)
                            } else {
                                Image(systemName: "g.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(.blue, .blue.opacity(0.15))
                            }
                            Text("Continue with Google")
                                .font(.headline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 22)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glass)
                    .disabled(isLoading)

                    Button {
                        Task { await performSocialLogin(.apple) }
                    } label: {
                        HStack(spacing: 12) {
                            if loadingProvider == .apple {
                                ProgressView()
                                    .tint(colorScheme == .dark ? .black : .white)
                            } else {
                                Image(systemName: "apple.logo")
                                    .font(.title2)
                            }
                            Text("Continue with Apple")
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
                .animation(.easeOut(duration: 0.5).delay(0.2), value: hasAppeared)

                Spacer().frame(height: 20)

                // MARK: - Security Badge
                HStack(spacing: 6) {
                    Image(systemName: "lock.shield.fill")
                        .foregroundStyle(.green.gradient)
                        .font(.caption2)
                    Text("256-bit encryption · HIPAA compliant")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .opacity(hasAppeared ? 1 : 0)
                .animation(.easeOut(duration: 0.5).delay(0.3), value: hasAppeared)

                Spacer()

                // MARK: - Terms & Staff Portal
                VStack(spacing: 16) {
                    Text("By continuing, you agree to our\n**Terms of Service** and **Privacy Policy**")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 50)

                    Rectangle()
                        .fill(.secondary.opacity(0.2))
                        .frame(height: 0.5)
                        .padding(.horizontal, 50)

                    Button {
                        withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) {
                            authSheetState = .staffLogin
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "person.badge.key.fill")
                                .font(.caption)
                            Text("Staff Portal")
                                .font(.footnote.weight(.medium))
                            Image(systemName: "arrow.right")
                                .font(.caption2)
                        }
                        .foregroundStyle(.teal)
                    }
                }
                .padding(.bottom, 30)
                .opacity(hasAppeared ? 1 : 0)
                .animation(.easeOut(duration: 0.5).delay(0.35), value: hasAppeared)
            }
        }
        .onAppear {
            withAnimation { hasAppeared = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                withAnimation(.easeIn(duration: 0.6)) { showParticles = true }
            }
        }
    }

    // MARK: - Social Login Handler

    @MainActor
    private func performSocialLogin(_ provider: AuthProvider) async {
        errorMessage = nil
        isLoading = true
        loadingProvider = provider

        do {
            switch provider {
            case .google:
                try await auth.signInWithGoogle(role: .patient)
            case .apple:
                try await auth.signInWithApple(role: .patient)
            }

            if auth.isNewRegistration {
                withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) {
                    authSheetState = .onboardingCarousel
                }
            } else {
                auth.requestedAuthState = nil
            }
            HapticService.success()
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
    LoginView(authSheetState: .constant(.login))
        .environmentObject(AuthService())
}
