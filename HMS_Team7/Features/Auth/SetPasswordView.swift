//
//  SetPasswordView.swift
//  HMS_Team7
//
//  Shown when a newly invited staff member taps the invite link in their email.
//  Receives a Supabase access token via the hms-team7://auth/reset deep link,
//  decodes the employee code from the JWT, lets the user set their password,
//  then shows their login credentials.
//

import SwiftUI
import Combine

@MainActor
class SetPasswordViewModel: ObservableObject {
    enum State { case idle, loading, success, error(String) }

    @Published var password: String = ""
    @Published var confirmPassword: String = ""
    @Published var state: State = .idle

    var accessToken: String = ""
    private let supabaseAuth: SupabaseAuthService = .shared

    var isValid: Bool {
        password.count >= 8 && password == confirmPassword
    }

    func submit() async {
        guard isValid else { return }
        state = .loading
        do {
            try await supabaseAuth.updatePassword(accessToken: accessToken, newPassword: password)
            state = .success
        } catch {
            state = .error(error.localizedDescription)
        }
    }
}

struct SetPasswordView: View {
    let accessToken: String
    var onDone: () -> Void

    @StateObject private var vm = SetPasswordViewModel()
    @State private var showPassword = false
    @State private var showConfirm = false

    private let accentColor: Color = .teal

    // Decoded from the JWT so the staff member knows their credentials
    private var jwtInfo: (employeeCode: String, fullName: String) {
        let parts = accessToken.components(separatedBy: ".")
        guard parts.count >= 2 else { return ("", "") }
        var base64 = parts[1]
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let pad = base64.count % 4
        if pad > 0 { base64 += String(repeating: "=", count: 4 - pad) }
        guard let data = Data(base64Encoded: base64),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return ("", "")
        }
        let meta = json["user_metadata"] as? [String: Any]
        let code = meta?["employee_code"] as? String ?? ""
        let name = meta?["full_name"] as? String ?? (json["email"] as? String ?? "")
        return (code, name)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    switch vm.state {
                    case .success:
                        successView
                    default:
                        formView
                    }
                }
                .padding(.top, 16)
                .padding(.bottom, 40)
            }
            .background {
                RadialGradient(
                    colors: [accentColor.opacity(0.1), Color(.systemGroupedBackground)],
                    center: .top, startRadius: 10, endRadius: 800
                )
                .ignoresSafeArea()
            }
            .navigationTitle("Set Your Password")
            .navigationBarTitleDisplayMode(.inline)
        }
        .onAppear { vm.accessToken = accessToken }
    }

    // MARK: - Form

    @ViewBuilder
    private var formView: some View {
        // Header card — employee info
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(accentColor.opacity(0.12))
                    .frame(width: 56, height: 56)
                Image(systemName: "person.text.rectangle.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(accentColor.gradient)
            }
            VStack(alignment: .leading, spacing: 4) {
                if !jwtInfo.fullName.isEmpty {
                    Text(jwtInfo.fullName)
                        .font(.headline)
                }
                Text("Welcome to HMS")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(16)
        .glassCard()
        .padding(.horizontal, 20)

        // Employee ID card
        if !jwtInfo.employeeCode.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Your Employee ID")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    Image(systemName: "person.badge.key.fill")
                        .foregroundStyle(accentColor)
                    Text(jwtInfo.employeeCode)
                        .font(.system(.title2, design: .monospaced).bold())
                    Spacer()
                    Button {
                        UIPasteboard.general.string = jwtInfo.employeeCode
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .foregroundStyle(accentColor)
                    }
                }
            }
            .padding(16)
            .glassCard()
            .padding(.horizontal, 20)

            Text("Save this ID — you'll need it along with your password to sign in.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }

        // Password fields
        VStack(spacing: 14) {
            Text("Choose a password")
                .font(.caption.bold())
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)

            FloatingTextField(
                icon: "lock.fill",
                placeholder: "New password (min. 8 characters)",
                text: $vm.password,
                accentColor: accentColor,
                isSecure: true,
                showPasswordToggle: $showPassword
            )

            FloatingTextField(
                icon: "lock.fill",
                placeholder: "Confirm password",
                text: $vm.confirmPassword,
                accentColor: accentColor,
                isSecure: true,
                showPasswordToggle: $showConfirm
            )

            if !vm.password.isEmpty && !vm.confirmPassword.isEmpty && vm.password != vm.confirmPassword {
                Label("Passwords don't match", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
            }
        }
        .padding(.horizontal, 20)

        if case .error(let msg) = vm.state {
            Text(msg)
                .font(.caption)
                .foregroundStyle(.red)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }

        Button {
            Task { await vm.submit() }
        } label: {
            HStack(spacing: 10) {
                if case .loading = vm.state {
                    ProgressView().tint(.primary)
                } else {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(accentColor.gradient)
                }
                Text("Set Password")
                    .font(.headline.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
        }
        .controlSize(.large)
        .buttonStyle(.glassProminent)
        .tint(accentColor)
        .padding(.horizontal, 20)
        .disabled(!vm.isValid || { if case .loading = vm.state { return true }; return false }())
    }

    // MARK: - Success

    @ViewBuilder
    private var successView: some View {
        VStack(spacing: 24) {
            Spacer(minLength: 20)

            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 72))
                .foregroundStyle(.green.gradient)

            VStack(spacing: 8) {
                Text("Password Set!")
                    .font(.title2.bold())
                Text("Use these credentials to sign in to HMS")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            // Credentials summary
            VStack(spacing: 16) {
                credentialRow(label: "Employee ID", value: jwtInfo.employeeCode, icon: "person.badge.key.fill", copyable: true)
                Divider()
                credentialRow(label: "Password", value: "Your chosen password", icon: "lock.fill", copyable: false)
            }
            .padding(16)
            .glassCard()
            .padding(.horizontal, 20)

            Text("Go to the login screen, select Staff, and enter your Employee ID and password.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            Button("Go to Sign In") { onDone() }
                .controlSize(.large)
                .buttonStyle(.glassProminent)
                .tint(accentColor)
                .padding(.horizontal, 20)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func credentialRow(label: String, value: String, icon: String, copyable: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(accentColor)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.system(.body, design: value.allSatisfy({ $0.isNumber }) ? .monospaced : .default).bold())
            }
            Spacer()
            if copyable {
                Button {
                    UIPasteboard.general.string = value
                } label: {
                    Image(systemName: "doc.on.doc")
                        .foregroundStyle(accentColor)
                }
            }
        }
    }

}
