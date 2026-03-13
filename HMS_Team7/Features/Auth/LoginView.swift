//
//  LoginView.swift
//  HMS
//
//  Hospital Management System — Login Screen
//  Role-resolved authentication
//  - Patient: Google/Apple social sign-in
//  - Staff/Lab/Admin/Doctor/Pharmacy: employee ID + password login
//

import SwiftUI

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
    @State private var staffEmployeeCode = ""
    @State private var staffPassword = ""
    @State private var showStaffPassword = false
    @State private var infoMessage: String?

    enum AuthProvider { case google, apple }

    private let staffTint: Color = .teal

    var body: some View {
        VStack(spacing: 0) {
            modeSwitch
                .padding(.horizontal, 30)
                .padding(.top, 16)
                .padding(.bottom, 24)
                .opacity(hasAppeared ? 1 : 0)
                .animation(.easeOut(duration: 0.35), value: hasAppeared)
                .animation(.spring(response: 0.35, dampingFraction: 0.86), value: isStaffMode)

            VStack(spacing: 28) {
                // MARK: - Hospital Branding
                VStack(spacing: 16) {
                    ZStack {
                        Circle()
                            .fill(isStaffMode ? staffTint.opacity(0.12) : Color.blue.opacity(0.1))
                            .frame(width: isStaffMode ? 84 : 100, height: isStaffMode ? 84 : 100)

                        Image(systemName: isStaffMode ? "person.text.rectangle.fill" : "cross.case.fill")
                            .font(.system(size: isStaffMode ? 34 : 40))
                            .foregroundStyle(isStaffMode ? AnyShapeStyle(staffTint.gradient) : AnyShapeStyle(Color.blue.gradient))
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .opacity(hasAppeared ? 1 : 0)
                    .scaleEffect(hasAppeared ? 1 : 0.6)
                    .animation(.spring(response: 0.6, dampingFraction: 0.7), value: hasAppeared)

                    VStack(spacing: 6) {
                        Text(isStaffMode ? "Clinical Staff Portal" : "Welcome Back")
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .contentTransition(.numericText())

                        Text(isStaffMode
                             ? "Secure sign in with your hospital credentials"
                             : "Sign in to your HMS account")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .contentTransition(.numericText())
                    }
                    .opacity(hasAppeared ? 1 : 0)
                    .offset(y: hasAppeared ? 0 : 15)
                    .animation(.easeOut(duration: 0.5).delay(0.1), value: hasAppeared)
                }

                // MARK: - Sign-In Buttons
                VStack(spacing: 14) {
                    if isStaffMode {
                        VStack(spacing: 12) {
                            FloatingTextField(
                                icon: "person.text.rectangle.fill",
                                placeholder: "Employee ID",
                                text: $staffEmployeeCode,
                                accentColor: staffTint
                            )

                            FloatingTextField(
                                icon: "lock.fill",
                                placeholder: "Password",
                                text: $staffPassword,
                                accentColor: staffTint,
                                isSecure: true,
                                showPasswordToggle: $showStaffPassword
                            )

                            HStack(alignment: .center, spacing: 8) {
                                Text("Use credentials issued by hospital administration.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                Button("Forgot password?") {
                                    Task { await performStaffPasswordReset() }
                                }
                                .font(.caption.weight(.semibold))
                                .buttonStyle(.plain)
                                .foregroundStyle(staffTint)
                                .disabled(isLoading || staffEmployeeCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }
                        }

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
                                        .foregroundStyle(staffTint.gradient)
                                }
                                Text("Sign in to Staff Portal")
                                    .font(.headline.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 22)
                        }
                        .controlSize(.large)
                        .buttonStyle(.glassProminent)
                        .tint(staffTint)
                        .disabled(isLoading || staffEmployeeCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || staffPassword.isEmpty)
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

                    if let infoMessage {
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.footnote)
                                .foregroundStyle(.green)
                            Text(infoMessage)
                                .font(.footnote)
                                .foregroundStyle(.primary)
                            Spacer(minLength: 0)
                        }
                        .padding(14)
                        .glassEffect(in: .capsule)
                        .overlay(Capsule().stroke(Color.green.opacity(0.35), lineWidth: 1))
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

                // MARK: - Footer
                VStack(spacing: 10) {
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
        .onAppear {
            withAnimation { hasAppeared = true }
        }
    }

    private var modeSwitch: some View {
        Picker("Login Mode", selection: $isStaffMode) {
            Label("Patient", systemImage: "person.fill").tag(false)
            Label("Staff", systemImage: "person.badge.key.fill").tag(true)
        }
        .pickerStyle(.segmented)
        .onChange(of: isStaffMode) {
            errorMessage = nil
            infoMessage = nil
        }
    }

    // MARK: - Staff Login Handler

    @MainActor
    private func performStaffLogin() async {
        errorMessage = nil
        infoMessage = nil
        isLoading = true
        loadingProvider = nil

        do {
            try await auth.signIn(employeeCode: staffEmployeeCode, password: staffPassword)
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

    @MainActor
    private func performStaffPasswordReset() async {
        errorMessage = nil
        infoMessage = nil
        isLoading = true
        loadingProvider = nil

        do {
            try await auth.requestStaffPasswordReset(employeeCode: staffEmployeeCode)
            HapticService.success()
            infoMessage = "If the employee ID exists, a reset link has been sent to the registered email."
        } catch let error as AuthError {
            HapticService.error()
            errorMessage = error.errorDescription
        } catch {
            HapticService.error()
            errorMessage = "Failed to request password reset."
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
                try await auth.signInWithGoogle(role: .patient)
            case .apple:
                try await auth.signInWithApple(role: .patient)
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
