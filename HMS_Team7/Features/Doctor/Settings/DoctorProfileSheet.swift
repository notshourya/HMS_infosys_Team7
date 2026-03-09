//
//  DoctorProfileSheet.swift
//  HMS
//
//  Hospital Management System — Doctor Profile Sheet
//  Triggered from Dashboard toolbar avatar, replaces Settings tab
//

import SwiftUI

struct DoctorProfileSheet: View {
    @EnvironmentObject var auth: AuthService
    @Environment(\.dismiss) private var dismiss

    @State private var showSignOutConfirmation = false
    @State private var showSlotManagement = false

    private let accentColor: Color = .teal

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {

                    // MARK: - Profile Card
                    VStack(spacing: 14) {
                        ProfileAvatarView(
                            initials: String(auth.currentUserName.prefix(2)).uppercased(),
                            size: 80,
                            color: accentColor
                        )
                        Text("Dr. \(auth.currentUserName)")
                            .font(.title2.bold())
                        Text(auth.currentUserEmail)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                    .glassCard()
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0)

                    // MARK: - Account
                    VStack(alignment: .leading, spacing: 4) {
                        SectionHeader(title: "Account", icon: "person.fill")
                            .padding(.horizontal, 20)
                        VStack(spacing: 0) {
                            SettingsRow(icon: "person.text.rectangle", title: "Profile", color: .teal)
                            Divider().padding(.leading, 52)
                            SettingsRow(icon: "bell.badge.fill", title: "Notifications", color: .orange)
                            Divider().padding(.leading, 52)
                            SettingsRow(icon: "clock.fill", title: "Availability Schedule", color: .blue) {
                                showSlotManagement = true
                            }
                        }
                        .glassCard()
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.1)

                    // MARK: - Clinical
                    VStack(alignment: .leading, spacing: 4) {
                        SectionHeader(title: "Clinical", icon: "stethoscope")
                            .padding(.horizontal, 20)
                        VStack(spacing: 0) {
                            SettingsRow(icon: "doc.text.fill", title: "Prescription Templates", color: .green)
                            Divider().padding(.leading, 52)
                            SettingsRow(icon: "list.bullet.clipboard.fill", title: "Consent Forms", color: .purple)
                        }
                        .glassCard()
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.2)

                    // MARK: - Sign Out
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
                    .animateOnAppear(delay: 0.3)

                    Text("HMS v1.0.0 • Doctor Portal")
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
            .navigationTitle("Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(accentColor)
                }
            }
            .confirmationDialog("Sign out?", isPresented: $showSignOutConfirmation, titleVisibility: .visible) {
                Button("Sign Out", role: .destructive) { auth.triggerSignOut() }
            }
            .sheet(isPresented: $showSlotManagement) {
                DoctorSlotManagementView()
            }
        }
    }
}

#Preview {
    DoctorProfileSheet()
        .environmentObject(AuthService())
}
