//
//  FeatureCarouselView.swift
//  HMS
//
//  Hospital Management System — Feature Showcase Carousel
//

import SwiftUI

struct FeatureCarouselView: View {
    @EnvironmentObject var auth: AuthService
    @State private var currentPage = 0
    @State private var hasAppeared = false

    private let features: [(icon: String, title: String, subtitle: String, color: Color)] = [
        ("lock.shield.fill", "Zero-Knowledge Privacy", "Your medical data is end-to-end encrypted. Even the server can't read it.", .blue),
        ("calendar.badge.clock", "Smart Appointments", "Book appointments by department or let symptoms guide you to the right doctor.", .teal),
        ("pill.fill", "Medication Management", "Controlled prescriptions, automated reminders, and purchase tracking.", .green),
        ("waveform.path.ecg", "Health Insights", "On-device AI analyzes your health trends — data never leaves your device.", .cyan),
        ("flask.fill", "Lab Integration", "Book lab tests, get results delivered securely, and track progress.", .purple),
    ]

    var body: some View {
        ZStack {
            RadialGradient(
                gradient: Gradient(colors: [features[currentPage].color.opacity(0.15), Color(.systemGroupedBackground)]),
                center: .top, startRadius: 10, endRadius: 1000
            )
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.4), value: currentPage)

            VStack(spacing: 0) {
                Spacer()

                TabView(selection: $currentPage) {
                    ForEach(0..<features.count, id: \.self) { index in
                        VStack(spacing: 24) {
                            Image(systemName: features[index].icon)
                                .font(.system(size: 70))
                                .foregroundStyle(features[index].color.gradient)
                                .shadow(color: features[index].color.opacity(0.3), radius: 20)

                            VStack(spacing: 12) {
                                Text(features[index].title)
                                    .font(.system(size: 26, weight: .bold, design: .rounded))
                                    .multilineTextAlignment(.center)

                                Text(features[index].subtitle)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                                    .frame(maxWidth: 300)
                            }
                        }
                        .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
                .frame(height: 350)

                Spacer()

                VStack(spacing: 16) {
                    Button {
                        auth.requestedAuthState = .signUp
                    } label: {
                        Text("Create Account")
                            .font(.headline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glassProminent)
                    .tint(features[currentPage].color.gradient)
                    .shadow(color: features[currentPage].color.opacity(0.3), radius: 12, y: 6)
                    .animation(.easeInOut(duration: 0.3), value: currentPage)
                }
                .padding(.horizontal, 30)
                .padding(.bottom, 40)
                .opacity(hasAppeared ? 1 : 0)
                .offset(y: hasAppeared ? 0 : 20)
                .animation(.easeOut(duration: 0.5).delay(0.3), value: hasAppeared)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            withAnimation { hasAppeared = true }
        }
    }
}

#Preview {
    NavigationStack {
        FeatureCarouselView()
            .environmentObject(AuthService())
    }
}
