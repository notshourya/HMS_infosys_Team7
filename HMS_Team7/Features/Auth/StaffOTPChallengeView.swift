//
//  StaffOTPChallengeView.swift
//  HMS_Team7
//
//  2FA email OTP verification screen shown after staff enters correct credentials.
//

import SwiftUI

struct StaffOTPChallengeView: View {
    @EnvironmentObject var auth: AuthService
    @Binding var authSheetState: AuthState

    @State private var code: String = ""
    @State private var isLoading: Bool = false
    @State private var errorMessage: String? = nil
    @FocusState private var isFieldFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            // Icon + heading
            VStack(spacing: 16) {
                ZStack {
                    Circle()
                        .fill(Color.teal.opacity(0.1))
                        .frame(width: 80, height: 80)
                    Image(systemName: "envelope.badge.shield.half.filled.fill")
                        .font(.system(size: 34))
                        .foregroundStyle(Color.teal.gradient)
                }

                Text("Check Your Email")
                    .font(.title2.bold())

                Text("A 6-digit verification code was sent to your work email. Enter it below to continue.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }

            Spacer().frame(height: 40)

            // OTP input
            TextField("000000", text: $code)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .multilineTextAlignment(.center)
                .font(.system(size: 38, weight: .bold, design: .monospaced))
                .tracking(10)
                .frame(maxWidth: 220)
                .padding(.vertical, 18)
                .padding(.horizontal, 24)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(errorMessage != nil ? Color.red.opacity(0.6) : Color.teal.opacity(code.count == 6 ? 0.5 : 0), lineWidth: 1.5)
                )
                .focused($isFieldFocused)
                .onChange(of: code) { _, new in
                    code = String(new.filter(\.isNumber).prefix(6))
                    if errorMessage != nil { errorMessage = nil }
                }

            // Error message
            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.circle.fill")
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .padding(.top, 14)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            Spacer().frame(height: 8)

            // Expiry note
            Text("Code expires in 5 minutes")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .padding(.top, 8)

            Spacer()

            // Verify button
            Button {
                Task { await verify() }
            } label: {
                Group {
                    if isLoading {
                        ProgressView().tint(.white)
                    } else {
                        Text("Verify Code")
                            .fontWeight(.semibold)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 52)
            }
            .buttonStyle(.borderedProminent)
            .tint(.teal)
            .disabled(code.count != 6 || isLoading)
            .padding(.horizontal, 32)
            .padding(.bottom, 16)
        }
        .onAppear { isFieldFocused = true }
        .animation(.easeInOut(duration: 0.2), value: errorMessage)
    }

    @MainActor
    private func verify() async {
        isLoading = true
        errorMessage = nil
        do {
            try await auth.verifyStaffOTP(code: code)
            // auth.isAuthenticated will flip to true — RootView handles routing
        } catch AuthError.invalidCredentials {
            errorMessage = "Incorrect code. Please try again."
            code = ""
            isFieldFocused = true
        } catch {
            errorMessage = "Something went wrong. Please try again."
            code = ""
        }
        isLoading = false
    }
}

#Preview {
    AuthSheetContainerView(selectedRole: .constant(.doctor))
        .environmentObject(AuthService())
}
