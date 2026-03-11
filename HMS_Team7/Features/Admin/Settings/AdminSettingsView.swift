//
//  AdminSettingsView.swift
//  HMS
//
//  Hospital Management System — Admin Settings
//

import SwiftUI

struct AdminSettingsView: View {
    @EnvironmentObject var auth: AuthService

    @State private var showSignOutConfirmation = false

    private let accentColor: Color = .red

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    VStack(spacing: 14) {
                        ProfileAvatarView(
                            initials: String(auth.currentUserName.prefix(2)).uppercased(),
                            size: 80,
                            color: accentColor
                        )
                        Text(auth.currentUserName)
                            .font(.title2.bold())
                        Text("System Administrator")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                    .glassCard()
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0)

                    VStack(alignment: .leading, spacing: 4) {
                        SectionHeader(title: "System", icon: "server.rack")
                            .padding(.horizontal, 20)
                        VStack(spacing: 0) {
                            SettingsRow(icon: "shield.checkered", title: "Security Policies", color: .red)
                            Divider().padding(.leading, 52)
                            SettingsRow(icon: "doc.text.magnifyingglass", title: "Audit Logs", color: .orange)
                            Divider().padding(.leading, 52)
                            SettingsRow(icon: "externaldrive.fill", title: "Data Management", color: .blue)
                        }
                        .glassCard()
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.1)

                    Button(role: .destructive) {
                        showSignOutConfirmation = true
                    } label: {
                        HStack {
                            Image(systemName: "rectangle.portrait.and.arrow.right")
                            Text("Sign Out")
                                .font(.headline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glassProminent)
                    .tint(Color.red.gradient)
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0.2)

                    Text("HMS v1.0.0 • Admin Portal")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .padding(.bottom, 40)
                }
                .padding(.top, 10)
            }
            .background {
                RadialGradient(
                    colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                    center: .top,
                    startRadius: 10,
                    endRadius: 1000
                )
                .ignoresSafeArea()
            }
            .navigationTitle("Settings")
            .confirmationDialog("Sign out?", isPresented: $showSignOutConfirmation, titleVisibility: .visible) {
                Button("Sign Out", role: .destructive) { auth.triggerSignOut() }
            }
        }
    }
}

#Preview {
    AdminSettingsView()
        .environmentObject(AuthService())
}
