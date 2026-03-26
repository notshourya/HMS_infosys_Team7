//
//  PatientSettingsView.swift
//  HMS
//
//  Hospital Management System — Patient Settings Tab
//

import SwiftUI

struct PatientSettingsView: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var healthKitService: HealthKitService
    @EnvironmentObject var a11y: PatientAccessibilitySettings
    @Environment(\.openURL) private var openURL

    @State private var hasAppeared = false
    @State private var showSignOutConfirmation = false
    @State private var showEmergencyShare = false

    private let accentColor: Color = .blue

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

                        Text(auth.currentUserName)
                            .font(.title2.bold())
                        Text(auth.currentUserEmail)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        HStack(spacing: 4) {
                            Image(systemName: "checkmark.shield.fill")
                                .foregroundStyle(.green.gradient)
                            Text("E2E Encrypted")
                                .font(.caption.bold())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 20)
                    .padding(.bottom, 8)
                    .animateOnAppear(delay: 0)

                    // MARK: - Account Section
                    VStack(alignment: .leading, spacing: 4) {
                        SectionHeader(title: "Account", icon: "person.fill")
                            .padding(.horizontal, 20)

                        VStack(spacing: 0) {
                            SettingsRow(icon: "person.text.rectangle", title: "Personal Information", color: .blue)
                            Divider().padding(.leading, 52)
                            SettingsRow(icon: "bell.badge.fill", title: "Notifications", color: .orange)
                            Divider().padding(.leading, 52)
                            SettingsRow(icon: "lock.shield.fill", title: "Privacy & Security", color: .green)
                            Divider().padding(.leading, 52)
                            NavigationLink {
                                ConsentManagementView()
                            } label: {
                                SettingsRow(icon: "hand.raised.fill", title: "Data Access & Consent", color: .purple)
                            }
                        }
                        .glassCard()
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.1)

                    // MARK: - Health Section
                    VStack(alignment: .leading, spacing: 4) {
                        SectionHeader(title: "Health", icon: "heart.fill")
                            .padding(.horizontal, 20)

                        VStack(spacing: 0) {
                            SettingsRow(icon: "heart.text.clipboard", title: "Medical Records", color: .pink)
                            Divider().padding(.leading, 52)
                            Button {
                                Task {
                                    let granted = await healthKitService.requestAuthorization()
                                    if granted {
                                        await healthKitService.fetchAllVitals()
                                    } else if let url = URL(string: UIApplication.openSettingsURLString) {
                                        openURL(url)
                                    }
                                }
                            } label: {
                                SettingsRow(icon: "waveform.path.ecg", title: "HealthKit Data", color: .red)
                            }
                            .buttonStyle(.plain)
                            Divider().padding(.leading, 52)
                            SettingsRow(icon: "applewatch.watchface", title: "Apple Watch", color: .cyan)
                        }
                        .glassCard()
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.2)

                    // MARK: - Emergency Share
                    VStack(alignment: .leading, spacing: 4) {
                        SectionHeader(title: "Emergency", icon: "cross.circle.fill")
                            .padding(.horizontal, 20)

                        Button {
                            showEmergencyShare = true
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: "cross.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(.red.gradient)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Emergency Medical Share")
                                        .font(.headline)
                                    Text("Grant temporary access to your full medical history")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(14)
                        }
                        .buttonStyle(.plain)
                        .glassCard()
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.25)

                    // MARK: - Accessibility Section
                    VStack(alignment: .leading, spacing: 4) {
                        SectionHeader(title: "Accessibility", icon: "accessibility")
                            .padding(.horizontal, 20)

                        VStack(spacing: 0) {
                            // Large Text Toggle
                            HStack(spacing: 14) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(Color.indigo.opacity(0.15))
                                        .frame(width: 32, height: 32)
                                    Image(systemName: "textformat.size.larger")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(Color.indigo.gradient)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Large Text")
                                        .font(.subheadline)
                                    Text("Increases font size across all patient views")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Toggle("", isOn: $a11y.largeTextEnabled)
                                    .labelsHidden()
                                    .tint(Color.indigo)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)

                            Divider().padding(.leading, 52)

                            // Colorblind Mode Toggle
                            HStack(spacing: 14) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(Color.orange.opacity(0.15))
                                        .frame(width: 32, height: 32)
                                    Image(systemName: "eye.fill")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(Color.orange.gradient)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Colorblind Mode")
                                        .font(.subheadline)
                                    Text("Replaces red/green with amber/blue + text labels")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Toggle("", isOn: $a11y.colorblindModeEnabled)
                                    .labelsHidden()
                                    .tint(Color.orange)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                        }
                        .glassCard()
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.3)

                    // MARK: - Support Section
                    VStack(alignment: .leading, spacing: 4) {
                        SectionHeader(title: "Support", icon: "questionmark.circle")
                            .padding(.horizontal, 20)

                        VStack(spacing: 0) {
                            SettingsRow(icon: "doc.text.fill", title: "Terms of Service", color: .gray)
                            Divider().padding(.leading, 52)
                            SettingsRow(icon: "hand.raised.fill", title: "Privacy Policy", color: .indigo)
                            Divider().padding(.leading, 52)
                            SettingsRow(icon: "envelope.fill", title: "Contact Support", color: .teal)
                        }
                        .glassCard()
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.3)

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
                    .padding(.top, 10)
                    .animateOnAppear(delay: 0.4)

                    // Version
                    Text("HMS v1.0.0 • iOS 26")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .padding(.bottom, 40)
                        .animateOnAppear(delay: 0.45)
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
            .confirmationDialog("Sign out of HMS?", isPresented: $showSignOutConfirmation, titleVisibility: .visible) {
                Button("Sign Out", role: .destructive) {
                    auth.triggerSignOut()
                }
            } message: {
                Text("Your local vault data will be preserved for next login.")
            }
            .sheet(isPresented: $showEmergencyShare) {
                EmergencyShareView()
            }
        }
    }
}

#Preview {
    PatientSettingsView()
        .environmentObject(AuthService())
        .environmentObject(HealthKitService())
}
