//
//  StaffLoginView.swift
//  HMS_Team7
//
//  Hospital Management System — Staff / Clinical Portal Login
//  Employee ID + Password, issued by hospital administration.
//

import SwiftUI

struct StaffLoginView: View {
    @EnvironmentObject var auth: AuthService
    @Binding var authSheetState: AuthState

    @State private var employeeCode = ""
    @State private var password = ""
    @State private var showPassword = false
    @State private var errorMessage: String?
    @State private var infoMessage: String?
    @State private var isLoading = false
    @State private var hasAppeared = false

    private let tint: Color = .teal

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                Spacer(minLength: 20)

                // MARK: - Header
                VStack(spacing: 16) {
                    ZStack {
                        Circle()
                            .fill(tint.opacity(0.12))
                            .frame(width: 100, height: 100)

                        Image(systemName: "person.text.rectangle.fill")
                            .font(.system(size: 40))
                            .foregroundStyle(tint.gradient)
                    }
                    .opacity(hasAppeared ? 1 : 0)
                    .scaleEffect(hasAppeared ? 1 : 0.6)
                    .animation(.spring(response: 0.6, dampingFraction: 0.7), value: hasAppeared)

                    VStack(spacing: 6) {
                        Text("Clinical Staff Portal")
                            .font(.system(size: 30, weight: .bold, design: .rounded))

                        Text("Secure sign in with your hospital credentials")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .opacity(hasAppeared ? 1 : 0)
                    .offset(y: hasAppeared ? 0 : 15)
                    .animation(.easeOut(duration: 0.5).delay(0.1), value: hasAppeared)
                }

                // MARK: - Form
                VStack(spacing: 12) {
                    FloatingTextField(
                        icon: "person.text.rectangle.fill",
                        placeholder: "Employee ID",
                        text: $employeeCode,
                        accentColor: tint
                    )

                    FloatingTextField(
                        icon: "lock.fill",
                        placeholder: "Password",
                        text: $password,
                        accentColor: tint,
                        isSecure: true,
                        showPasswordToggle: $showPassword
                    )

                    HStack(alignment: .center, spacing: 8) {
                        Text("Use credentials issued by hospital administration.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        Button("Forgot password?") {
                            Task { await requestPasswordReset() }
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.plain)
                        .foregroundStyle(tint)
                        .disabled(isLoading || employeeCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(.horizontal, 30)
                .opacity(hasAppeared ? 1 : 0)
                .offset(y: hasAppeared ? 0 : 15)
                .animation(.easeOut(duration: 0.4).delay(0.2), value: hasAppeared)

                // MARK: - Sign In Button
                VStack(spacing: 12) {
                    Button {
                        Task { await performStaffLogin() }
                    } label: {
                        HStack(spacing: 12) {
                            if isLoading {
                                ProgressView().tint(.primary)
                            } else {
                                Image(systemName: "person.badge.key.fill")
                                    .font(.title3)
                                    .foregroundStyle(tint.gradient)
                            }
                            Text("Sign in to Staff Portal")
                                .font(.headline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 22)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glassProminent)
                    .tint(tint)
                    .disabled(isLoading || employeeCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty)

                    if let error = errorMessage {
                        ErrorTextView(message: error)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    if let info = infoMessage {
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.footnote)
                                .foregroundStyle(.green)
                            Text(info)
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
                .animation(.easeOut(duration: 0.5).delay(0.25), value: hasAppeared)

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

                Spacer(minLength: 30)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            withAnimation { hasAppeared = true }
        }
    }

    // MARK: - Actions

    @MainActor
    private func performStaffLogin() async {
        errorMessage = nil
        infoMessage = nil
        isLoading = true

        do {
            try await auth.signIn(employeeCode: employeeCode, password: password)
            if auth.pendingOTPSessionToken != nil {
                authSheetState = .staffOTPChallenge
            } else {
                HapticService.success()
            }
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
    private func requestPasswordReset() async {
        errorMessage = nil
        infoMessage = nil
        isLoading = true

        do {
            try await auth.requestStaffPasswordReset(employeeCode: employeeCode)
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
}

#Preview {
    StaffLoginView(authSheetState: .constant(.staffLogin))
        .environmentObject(AuthService())
}
