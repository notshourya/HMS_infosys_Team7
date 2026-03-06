//
//  PostAuthLoadingView.swift
//  HMS
//
//  Hospital Management System — Post-Authentication Loading Transition
//

import SwiftUI
import SpriteKit

struct PostAuthLoadingView: View {
    @EnvironmentObject var auth: AuthService

    @State private var hasAppeared = false
    @State private var progress: CGFloat = 0

    private let scene: SKScene = {
        let s = ParticleScene(colors: [.blue, .teal, .cyan])
        s.scaleMode = .resizeFill
        s.backgroundColor = .clear
        return s
    }()

    var body: some View {
        ZStack {
            // Background
            RadialGradient(
                colors: [Color.accent(for: auth.userRole ?? .patient).opacity(0.15), Color(.systemGroupedBackground)],
                center: .center,
                startRadius: 10,
                endRadius: 600
            )
            .ignoresSafeArea()

            // Floating particles
            SpriteView(scene: scene, options: [.allowsTransparency])
                .ignoresSafeArea()
                .opacity(0.5)

            VStack(spacing: 24) {
                // Animated icon
                Image(systemName: (auth.userRole ?? .patient).icon)
                    .font(.system(size: 56))
                    .foregroundStyle(Color.accent(for: auth.userRole ?? .patient).gradient)
                    .symbolEffect(.pulse, options: .repeating)
                    .opacity(hasAppeared ? 1 : 0)
                    .scaleEffect(hasAppeared ? 1 : 0.5)
                    .animation(.spring(response: 0.6, dampingFraction: 0.7), value: hasAppeared)

                VStack(spacing: 6) {
                    Text("Setting Up Your Space")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .opacity(hasAppeared ? 1 : 0)
                        .animation(.easeOut(duration: 0.5).delay(0.2), value: hasAppeared)

                    Text("Loading your \(auth.userRole.displayName.lowercased()) dashboard...")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .opacity(hasAppeared ? 1 : 0)
                        .animation(.easeOut(duration: 0.5).delay(0.3), value: hasAppeared)
                }

                // Progress bar
                GeometryReader { geo in
                    Capsule()
                        .fill(.ultraThinMaterial)
                        .overlay(alignment: .leading) {
                            Capsule()
                                .fill(Color.accent(for: auth.userRole ?? .patient).gradient)
                                .frame(width: geo.size.width * progress)
                        }
                        .clipShape(Capsule())
                }
                .frame(width: 200, height: 6)
                .opacity(hasAppeared ? 1 : 0)
                .animation(.easeOut(duration: 0.5).delay(0.4), value: hasAppeared)
            }
        }
        .onAppear {
            withAnimation { hasAppeared = true }
            withAnimation(.easeInOut(duration: 1.5)) {
                progress = 1.0
            }
            // Complete after loading animation
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                auth.completeAuthentication()
            }
        }
    }
}

#Preview {
    PostAuthLoadingView()
        .environmentObject(AuthService())
}
