//
//  WelcomeView.swift
//  HMS_Team7
//
//  Hospital Management System — Landing Screen
//

import SwiftUI
import SpriteKit

struct WelcomeView: View {
    @EnvironmentObject var auth: AuthService
    @Environment(\.colorScheme) private var colorScheme
    @Binding var selectedRole: UserRole

    @State private var iconScale: CGFloat = 0.4
    @State private var iconOpacity: Double = 0
    @State private var contentOffset: CGFloat = 30
    @State private var contentOpacity: Double = 0
    @State private var buttonsOffset: CGFloat = 40
    @State private var buttonsOpacity: Double = 0
    @State private var showParticles = false

    private let gradient = Gradient(colors: [.blue, .teal, .cyan])
    private let particleColors: [Color] = [.blue, .teal, .cyan]

    var body: some View {
        ZStack {
            // Background
            RadialGradient(
                gradient: Gradient(colors: [Color.blue.opacity(0.18), Color(.systemGroupedBackground)]),
                center: .top, startRadius: 0, endRadius: ((UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen.bounds.height ?? 800) * 0.8
            )
            .ignoresSafeArea()

            // Particles
            if showParticles {
                SpriteView(scene: ParticleScene(colors: particleColors), options: [.allowsTransparency])
                    .ignoresSafeArea()
                    .opacity(0.7)
                    .transition(.opacity)
            }

            VStack(spacing: 0) {
                Spacer()

                // MARK: - Logo
                ZStack {
                    // Outer glow ring
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [Color.blue.opacity(0.25), Color.cyan.opacity(0.1), .clear],
                                center: .center, startRadius: 40, endRadius: 110
                            )
                        )
                        .frame(width: 220, height: 220)
                        .blur(radius: 20)

                    let logoName = colorScheme == .dark ? "hms-iOS-Dark-1024x1024" : "hms-iOS-Default-1024x1024"
                    Image(logoName)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 110, height: 110)
                        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                        .shadow(color: .blue.opacity(0.3), radius: 20, y: 5)
                }
                .scaleEffect(iconScale)
                .opacity(iconOpacity)

                Spacer().frame(height: 36)

                // MARK: - Title & Tagline
                VStack(spacing: 10) {
                    Text("Hospital MS")
                        .font(.system(size: 36, weight: .bold, design: .rounded))
                        .foregroundStyle(
                            LinearGradient(colors: [.primary, .primary.opacity(0.8)], startPoint: .top, endPoint: .bottom)
                        )

                    Text("Your health, brilliantly managed.")
                        .font(.system(size: 17, weight: .regular))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .offset(y: contentOffset)
                .opacity(contentOpacity)

                Spacer().frame(height: 32)



                Spacer()
                Spacer()

                // MARK: - CTA
                VStack(spacing: 14) {
                    Button {
                        auth.requestedAuthState = .login
                    } label: {
                        Text("Get Started")
                            .font(.headline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glassProminent)
                    .tint(Color.blue.gradient)
                    .shadow(color: .blue.opacity(0.3), radius: 14, y: 6)

                    Text("By continuing, you agree to our Terms of Service and Privacy Policy")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                }
                .padding(.horizontal, 30)
                .padding(.bottom, 44)
                .offset(y: buttonsOffset)
                .opacity(buttonsOpacity)
            }
            .padding(.horizontal)
        }
        .task { await animateEntrance() }
    }



    @MainActor
    private func animateEntrance() async {
        withAnimation(.spring(response: 0.7, dampingFraction: 0.65)) {
            iconScale = 1.0
            iconOpacity = 1.0
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            withAnimation { showParticles = true }
        }
        try? await Task.sleep(nanoseconds: 200_000_000)
        withAnimation(.spring(response: 0.55, dampingFraction: 0.8)) {
            contentOffset = 0
            contentOpacity = 1.0
        }
        try? await Task.sleep(nanoseconds: 180_000_000)
        withAnimation(.spring(response: 0.55, dampingFraction: 0.8)) {
            buttonsOffset = 0
            buttonsOpacity = 1.0
        }
    }
}

#Preview {
    WelcomeView(selectedRole: .constant(.patient))
        .environmentObject(AuthService())
}
