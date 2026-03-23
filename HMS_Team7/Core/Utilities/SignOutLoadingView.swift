//
//  SignOutLoadingView.swift
//  HMS
//
//  Hospital Management System — Sign Out Transition
//

import SwiftUI
import SpriteKit

struct SignOutLoadingView: View {
    @EnvironmentObject var auth: AuthService

    @State private var hasAppeared = false

    private var roleColor: Color {
        Color.accent(for: auth.userRole ?? .patient)
    }

    private let scene: SKScene = {
        let s = ParticleScene(colors: [.teal, .cyan, .gray])
        s.scaleMode = .resizeFill
        s.backgroundColor = .clear
        return s
    }()

    var body: some View {
        ZStack {
            // Background
            RadialGradient(
                colors: [roleColor.opacity(0.10), Color(.systemGroupedBackground)],
                center: .center,
                startRadius: 10,
                endRadius: 600
            )
            .ignoresSafeArea()

            // Floating particles
            SpriteView(scene: scene, options: [.allowsTransparency])
                .ignoresSafeArea()
                .opacity(0.3)

            VStack(spacing: 24) {
                Image(systemName: "door.left.hand.open")
                    .font(.system(size: 56))
                    .foregroundStyle(roleColor.gradient)
                    .symbolEffect(.pulse, options: .repeating)
                    .opacity(hasAppeared ? 1 : 0)
                    .scaleEffect(hasAppeared ? 1 : 0.5)
                    .animation(.spring(response: 0.6, dampingFraction: 0.7), value: hasAppeared)

                VStack(spacing: 6) {
                    Text("Signing Out")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                    Text("Securing your data...")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .opacity(hasAppeared ? 1 : 0)
                .animation(.easeOut(duration: 0.5).delay(0.2), value: hasAppeared)

                ProgressView()
                    .controlSize(.large)
                    .tint(roleColor)
                    .opacity(hasAppeared ? 1 : 0)
                    .animation(.easeOut(duration: 0.5).delay(0.3), value: hasAppeared)
            }
        }
        .onAppear {
            withAnimation { hasAppeared = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                Task { await auth.completeSignOut() }
            }
        }
    }
}

#Preview {
    SignOutLoadingView()
        .environmentObject(AuthService())
}
