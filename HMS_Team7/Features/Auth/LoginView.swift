//
//  LoginView.swift
//  HMS
//
//  Hospital Management System — Login Screen
//  Role-based authentication
//  - Patient: Google/Apple social sign-in
//  - Staff/Lab/Admin/Doctor/Pharmacy: email + password login
//

import SwiftUI
import AuthenticationServices

struct LoginView: View {
    @EnvironmentObject var auth: AuthService
    @Binding var authSheetState: AuthState
    @Environment(\.colorScheme) private var colorScheme

    @State private var errorMessage: String?
    @State private var isLoading = false
    @State private var loadingProvider: AuthProvider?
    @State private var hasAppeared = false

    // Staff login
    @State private var isStaffMode = false
    @State private var selectedStaffRole: UserRole = .doctor
    @State private var staffEmail = ""
    @State private var staffPassword = ""

    enum AuthProvider { case google, apple }

    private static let staffRoles: [UserRole] = [.doctor, .nurse, .admin, .labStaff, .pharmacyStaff]

    /// The role to authenticate with — `.patient` normally, or the chosen staff role
    private var loginRole: UserRole {
        isStaffMode ? selectedStaffRole : .patient
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                Spacer(minLength: 40)

                // MARK: - Hospital Branding
                VStack(spacing: 16) {
                    ZStack {
                        Circle()
                            .fill(isStaffMode ? selectedStaffRole.color.opacity(0.12) : Color.blue.opacity(0.1))
                            .frame(width: 100, height: 100)

                        Image(systemName: isStaffMode ? selectedStaffRole.icon : "cross.case.fill")
                            .font(.system(size: 40))
                            .foregroundStyle(isStaffMode ? AnyShapeStyle(selectedStaffRole.color.gradient) : AnyShapeStyle(Color.blue.gradient))
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .opacity(hasAppeared ? 1 : 0)
                    .scaleEffect(hasAppeared ? 1 : 0.6)
                    .animation(.spring(response: 0.6, dampingFraction: 0.7), value: hasAppeared)

                    VStack(spacing: 6) {
                        Text(isStaffMode ? "Staff Sign In" : "Welcome Back")
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .contentTransition(.numericText())

                        Text(isStaffMode
                             ? "Sign in with your assigned credentials"
                             : "Sign in to your HMS account")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .contentTransition(.numericText())
                    }
                    .opacity(hasAppeared ? 1 : 0)
                    .offset(y: hasAppeared ? 0 : 15)
                    .animation(.easeOut(duration: 0.5).delay(0.1), value: hasAppeared)
                }

                // MARK: - Staff Role Picker (only in staff mode)
                if isStaffMode {
                    VStack(spacing: 12) {
                        Text("Select your role")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        HStack(spacing: 10) {
                            ForEach(Self.staffRoles) { role in
                                staffRoleButton(for: role)
                            }
                        }
                    }
                    .padding(.horizontal, 30)
                    .transition(.opacity.combined(with: .move(edge: .top)).combined(with: .scale(scale: 0.95)))
                }

                // MARK: - Sign-In Buttons
                VStack(spacing: 14) {
                    if isStaffMode {
                        FloatingTextField(
                            icon: "envelope.fill",
                            placeholder: "Work Email",
                            text: $staffEmail,
                            accentColor: selectedStaffRole.color
                        )

                        FloatingTextField(
                            icon: "lock.fill",
                            placeholder: "Password",
                            text: $staffPassword,
                            accentColor: selectedStaffRole.color,
                            isSecure: true
                        )

                        Button {
                            Task { await performStaffLogin() }
                        } label: {
                            HStack(spacing: 12) {
                                if isLoading {
                                    ProgressView()
                                        .tint(.primary)
                                } else {
                                    Image(systemName: "person.badge.key.fill")
                                        .font(.title3)
                                        .foregroundStyle(selectedStaffRole.color.gradient)
                                }
                                Text("Sign in as \(selectedStaffRole.displayName)")
                                    .font(.headline.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 22)
                        }
                        .controlSize(.large)
                        .buttonStyle(.glassProminent)
                        .tint(selectedStaffRole.color.gradient)
                        .disabled(isLoading || staffEmail.trimmingCharacters(in: .whitespaces).isEmpty || staffPassword.isEmpty)
                    } else {
                        // Google Sign-In
                        Button {
                            Task { await performSocialLogin(.google) }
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
                                Text("Continue with Google")
                                    .font(.headline.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 22)
                        }
                        .controlSize(.large)
                        .buttonStyle(.glass)
                        .disabled(isLoading)

                        // Apple Sign-In — Adaptive: black in light mode, white in dark mode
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
                    }

                    // Error
                    if let error = errorMessage {
                        ErrorTextView(message: error)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .padding(.horizontal, 30)
                .opacity(hasAppeared ? 1 : 0)
                .offset(y: hasAppeared ? 0 : 20)
                .animation(.easeOut(duration: 0.5).delay(0.2), value: hasAppeared)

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

                Spacer(minLength: 20)

                // MARK: - Staff / Patient Toggle + Sign Up
                VStack(spacing: 10) {
                    Rectangle()
                        .fill(.secondary.opacity(0.2))
                        .frame(height: 0.5)
                        .padding(.horizontal, 50)

                    // Toggle between patient and staff mode
                    Button {
                        withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) {
                            isStaffMode.toggle()
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: isStaffMode ? "person.fill" : "person.badge.key.fill")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(isStaffMode
                                 ? "Patient? **Sign in here**"
                                 : "Hospital staff? **Sign in here**")
                                .font(.footnote)
                                .foregroundColor(.primary)
                        }
                    }

                    // Only show sign-up option in patient mode
                    if !isStaffMode {
                        Button {
                            withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) {
                                authSheetState = .signUp
                            }
                        } label: {
                            Text("New patient? **Create Account**")
                                .font(.footnote)
                                .foregroundColor(.primary)
                        }
                        .transition(.opacity)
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

    // MARK: - Staff Role Button

    @ViewBuilder
    private func staffRoleButton(for role: UserRole) -> some View {
        let isSelected = selectedStaffRole == role
        Button {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                selectedStaffRole = role
            }
        } label: {
            VStack(spacing: 6) {
                Image(systemName: role.icon)
                    .font(.system(size: 20))
                    .frame(height: 24)
                Text(role.displayName)
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isSelected ? role.color.opacity(0.15) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(isSelected ? role.color : Color.secondary.opacity(0.2), lineWidth: isSelected ? 1.5 : 0.5)
            )
            .foregroundStyle(isSelected ? role.color : .secondary)
        }
        .buttonStyle(.plain)
    }

        // MARK: - Staff Login Handler

    @MainActor
    private func performStaffLogin() async {
        errorMessage = nil
        isLoading = true
        loadingProvider = nil

        do {
            try await auth.signIn(
                email: staffEmail.trimmingCharacters(in: .whitespacesAndNewlines),
                password: staffPassword,
                role: selectedStaffRole
            )
            HapticService.success()
        } catch let error as AuthError {
            HapticService.error()
            errorMessage = error.errorDescription
        } catch {
            HapticService.error()
            errorMessage = "An unexpected error occurred."
        }

        isLoading = false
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
                try await auth.signInWithGoogle(role: loginRole)
            case .apple:
                try await auth.signInWithApple(role: loginRole)
            }

            if auth.isNewRegistration {
                authSheetState = .onboardingPersonal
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
