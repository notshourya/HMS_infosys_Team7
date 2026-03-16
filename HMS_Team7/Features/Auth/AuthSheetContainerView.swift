//
//  AuthSheetContainerView.swift
//  HMS_Team7
//
//  Hospital Management System — Auth State Machine Container
//

import SwiftUI

struct AuthSheetContainerView: View {
    @EnvironmentObject var auth: AuthService
    @Binding var selectedRole: UserRole

    @State private var authState: AuthState = .login

    private var accentColor: Color { Color.accent(for: selectedRole) }

    var body: some View {
        NavigationStack {
            ZStack {
                // Dynamic gradient background
                RadialGradient(
                    colors: [accentColor.opacity(0.15), Color(.systemGroupedBackground)],
                    center: .top,
                    startRadius: 10,
                    endRadius: 1000
                )
                .ignoresSafeArea()

                Group {
                    switch authState {
                    case .login, .welcome, .signUp:
                        LoginView(authSheetState: $authState)
                            .transition(.asymmetric(
                                insertion: .move(edge: .leading).combined(with: .opacity),
                                removal: .move(edge: .trailing).combined(with: .opacity)
                            ))

                    case .staffLogin:
                        StaffLoginView(authSheetState: $authState)
                            .transition(.asymmetric(
                                insertion: .move(edge: .trailing).combined(with: .opacity),
                                removal: .move(edge: .leading).combined(with: .opacity)
                            ))

                    case .staffOTPChallenge:
                        StaffOTPChallengeView(authSheetState: $authState)
                            .transition(.asymmetric(
                                insertion: .move(edge: .trailing).combined(with: .opacity),
                                removal: .move(edge: .leading).combined(with: .opacity)
                            ))

                    case .onboardingCarousel:
                        OnboardingCarouselView(authSheetState: $authState)
                            .transition(.asymmetric(
                                insertion: .move(edge: .trailing).combined(with: .opacity),
                                removal: .move(edge: .leading).combined(with: .opacity)
                            ))

                    case .onboardingPersonal:
                        OnboardingPersonalView(authSheetState: $authState)
                            .transition(.asymmetric(
                                insertion: .move(edge: .trailing).combined(with: .opacity),
                                removal: .move(edge: .leading).combined(with: .opacity)
                            ))

                    case .onboardingHealth:
                        OnboardingHealthView(authSheetState: $authState)
                            .transition(.asymmetric(
                                insertion: .move(edge: .trailing).combined(with: .opacity),
                                removal: .move(edge: .leading).combined(with: .opacity)
                            ))

                    case .onboardingMedical:
                        OnboardingMedicalView(authSheetState: $authState)
                            .transition(.asymmetric(
                                insertion: .move(edge: .trailing).combined(with: .opacity),
                                removal: .move(edge: .leading).combined(with: .opacity)
                            ))

                    case .onboardingRecords:
                        OnboardingRecordsView(authSheetState: $authState)
                            .transition(.asymmetric(
                                insertion: .move(edge: .trailing).combined(with: .opacity),
                                removal: .move(edge: .leading).combined(with: .opacity)
                            ))

                    case .onboardingWatch:
                        OnboardingWatchView(authSheetState: $authState)
                            .transition(.asymmetric(
                                insertion: .move(edge: .trailing).combined(with: .opacity),
                                removal: .move(edge: .leading).combined(with: .opacity)
                            ))
                    }
                }
                .animation(.spring(response: 0.5, dampingFraction: 0.85), value: authState)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if let backState = backState(for: authState) {
                        Button {
                            withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) {
                                if authState == .staffOTPChallenge {
                                    auth.pendingOTPSessionToken = nil
                                }
                                authState = backState
                            }
                        } label: {
                            Image(systemName: "chevron.left")
                                .foregroundStyle(.secondary)
                                .font(.body.bold())
                        }
                    }
                }

                // X button only on login/staff screens — never during onboarding
                ToolbarItem(placement: .topBarTrailing) {
                    if canDismiss(authState) {
                        Button {
                            auth.requestedAuthState = nil
                        } label: {
                            Image(systemName: "xmark.circle")
                                .foregroundStyle(.secondary)
                                .font(.title3)
                        }
                    }
                }
            }
            .onAppear {
                if let requested = auth.requestedAuthState {
                    authState = requested
                }
            }
        }
    }

    /// Only show dismiss button when user is on auth screens, not mid-onboarding
    private func canDismiss(_ state: AuthState) -> Bool {
        switch state {
        case .login, .welcome, .signUp, .staffLogin: return true
        default: return false
        }
    }

    /// Returns the previous state for back navigation, nil if no back button should show
    private func backState(for state: AuthState) -> AuthState? {
        switch state {
        case .staffLogin: return .login
        case .staffOTPChallenge: return .staffLogin
        case .onboardingPersonal: return nil           // No back from first onboarding step
        case .onboardingHealth: return .onboardingPersonal
        case .onboardingMedical: return .onboardingHealth
        case .onboardingRecords: return .onboardingMedical
        case .onboardingWatch: return .onboardingRecords
        default: return nil
        }
    }
}

#Preview {
    AuthSheetContainerView(selectedRole: .constant(.patient))
        .environmentObject(AuthService())
}
