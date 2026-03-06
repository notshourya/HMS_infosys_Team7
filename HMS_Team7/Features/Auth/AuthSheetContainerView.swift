//
//  AuthSheetContainerView.swift
//  HMS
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
                    case .login:
                        LoginView(authSheetState: $authState)
                            .transition(.asymmetric(
                                insertion: .move(edge: .leading).combined(with: .opacity),
                                removal: .move(edge: .trailing).combined(with: .opacity)
                            ))

                    case .signUp:
                        SignUpView(authSheetState: $authState)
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

                    case .onboardingHealth:
                        OnboardingHealthView(authSheetState: $authState)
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

                    default:
                        LoginView(authSheetState: $authState)
                    }
                }
                .animation(.spring(response: 0.5, dampingFraction: 0.85), value: authState)
            }
            .toolbar {
                // Back button for onboarding steps
                ToolbarItem(placement: .topBarLeading) {
                    if let backState = backState(for: authState) {
                        Button {
                            withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) {
                                authState = backState
                            }
                        } label: {
                            Image(systemName: "chevron.left")
                                .foregroundStyle(.secondary)
                                .font(.body.bold())
                        }
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        auth.requestedAuthState = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                            .font(.title3)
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

    /// Returns the previous state for back navigation, nil if no back button should show
    private func backState(for state: AuthState) -> AuthState? {
        switch state {
        case .signUp: return .login
        case .onboardingPersonal: return .signUp
        case .onboardingMedical: return .onboardingPersonal
        case .onboardingRecords: return .onboardingMedical
        case .onboardingHealth: return .onboardingRecords
        case .onboardingWatch: return .onboardingHealth
        default: return nil
        }
    }
}

#Preview {
    AuthSheetContainerView(selectedRole: .constant(.patient))
        .environmentObject(AuthService())
}
