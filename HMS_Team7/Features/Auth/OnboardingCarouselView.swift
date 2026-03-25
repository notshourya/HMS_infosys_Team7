//
//  OnboardingCarouselView.swift
//  HMS_Team7
//
//  iOS 26-style onboarding carousel.
//  • Swipe left/right OR tap Continue/Back to navigate
//  • Back chevron top-left (glass), Skip top-right (glass)
//  • Adaptive light/dark: RadialGradient mesh + SpriteKit particles
//    that dynamically tint to match the current slide's accent color
//  • Variable-glass blur strip at the bottom (isZoomed slides only)
//

import SwiftUI
import SpriteKit

// MARK: - Slide Model

private struct Slide: Identifiable {
    let id:          Int
    let imageName:   String?
    let icon:        String
    let title:       String
    let subtitle:    String
    let accentColor: Color
    var zoomScale:   CGFloat   = 1.0
    var zoomAnchor:  UnitPoint = .center
}

// MARK: - iPhone Frame (Graphite)

private struct iPhoneFrameView<Content: View>: View {
    let content: () -> Content

    private let aspectRatio: CGFloat = 1 / 2.165
    private let outerRadius: CGFloat = 50
    private var innerRadius: CGFloat { outerRadius - 9 }
    private let bezel:       CGFloat = 8
    private let islandW:     CGFloat = 90
    private let islandH:     CGFloat = 26
    private let islandR:     CGFloat = 13

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height

            ZStack {
                // Body
                RoundedRectangle(cornerRadius: outerRadius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(white: 0.14), Color(white: 0.07),
                                     Color(white: 0.12), Color(white: 0.05)],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: outerRadius, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [.white.opacity(0.30), .white.opacity(0.06),
                                             .white.opacity(0.18)],
                                    startPoint: .topLeading, endPoint: .bottomTrailing
                                ),
                                lineWidth: 1.2
                            )
                    )
                    .shadow(color: .black.opacity(0.45), radius: 28, y: 14)

                // Screen
                RoundedRectangle(cornerRadius: innerRadius, style: .continuous)
                    .fill(Color.black)
                    .frame(width: w - bezel * 2, height: h - bezel * 2)
                    .overlay(
                        content()
                            .frame(width: w - bezel * 2, height: h - bezel * 2)
                            .clipShape(RoundedRectangle(cornerRadius: innerRadius,
                                                        style: .continuous))
                    )

                // Dynamic Island
                RoundedRectangle(cornerRadius: islandR, style: .continuous)
                    .fill(Color.black)
                    .frame(width: islandW, height: islandH)
                    .offset(y: -(h / 2 - bezel - islandH / 2 - 7))
            }
        }
        .aspectRatio(aspectRatio, contentMode: .fit)
    }
}

// MARK: - Placeholder Screen (always dark – simulates app UI inside the phone)

private struct PlaceholderScreen: View {
    let accentColor: Color
    let icon:        String

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [accentColor.opacity(0.45), accentColor.opacity(0.18), .black.opacity(0.70)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )

            VStack(spacing: 0) {
                Color.clear.frame(height: 52)

                HStack {
                    Capsule().fill(.white.opacity(0.22)).frame(width: 70, height: 9)
                    Spacer()
                    Circle().fill(.white.opacity(0.18)).frame(width: 26, height: 26)
                }
                .padding(.horizontal, 18).padding(.bottom, 18)

                ZStack {
                    Circle().fill(.white.opacity(0.15)).frame(width: 76, height: 76)
                    Image(systemName: icon)
                        .font(.system(size: 32, weight: .medium))
                        .foregroundStyle(.white)
                }
                .padding(.bottom, 18)

                VStack(spacing: 9) {
                    ForEach(0..<6) { i in
                        HStack(spacing: 11) {
                            RoundedRectangle(cornerRadius: 7)
                                .fill(.white.opacity(0.15)).frame(width: 36, height: 36)
                            VStack(alignment: .leading, spacing: 5) {
                                Capsule().fill(.white.opacity(0.26))
                                    .frame(width: i % 2 == 0 ? 100 : 80, height: 7)
                                Capsule().fill(.white.opacity(0.13))
                                    .frame(width: i % 2 == 0 ? 65 : 90, height: 5)
                            }
                            Spacer()
                            Capsule().fill(.white.opacity(0.16)).frame(width: 40, height: 20)
                        }
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 13).fill(.white.opacity(0.07)))
                        .padding(.horizontal, 12)
                        .opacity(1.0 - Double(i) * 0.08)
                    }
                }

                Spacer()

                HStack(spacing: 0) {
                    ForEach(0..<4) { i in
                        VStack(spacing: 3) {
                            RoundedRectangle(cornerRadius: 5)
                                .fill(i == 0 ? .white : .white.opacity(0.25))
                                .frame(width: 22, height: 22)
                            Capsule()
                                .fill(i == 0 ? .white.opacity(0.5) : .clear)
                                .frame(width: 18, height: 3)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.vertical, 12)
                .background(.white.opacity(0.07))
            }
        }
    }
}

// MARK: - Main View

struct OnboardingCarouselView: View {
    @EnvironmentObject var auth: AuthService
    @Binding var authSheetState: AuthState
    @Environment(\.colorScheme) private var colorScheme

    @State private var currentPage: Int = 0

    private let slides: [Slide] = [
        Slide(id: 0, imageName: nil, icon: "waveform.path.ecg",
              title: "Health at a Glance",
              subtitle: "Real-time vitals, trend charts, and AI insights from Apple Health.",
              accentColor: .blue),

        Slide(id: 1, imageName: nil, icon: "calendar.badge.clock",
              title: "Book in Seconds",
              subtitle: "Find doctors, check availability, and confirm appointments instantly.",
              accentColor: .purple,
              zoomScale: 1.72, zoomAnchor: UnitPoint(x: 0.78, y: 0.22)),

        Slide(id: 2, imageName: nil, icon: "pills.fill",
              title: "Prescriptions & Meds",
              subtitle: "View active prescriptions, schedules, and refill status in one place.",
              accentColor: .teal,
              zoomScale: 1.42, zoomAnchor: .bottom),

        Slide(id: 3, imageName: nil, icon: "flask.fill",
              title: "Lab Results Delivered",
              subtitle: "Track sample status and get notified the moment results are ready.",
              accentColor: .orange,
              zoomScale: 1.35, zoomAnchor: UnitPoint(x: 0.5, y: 0.0)),

        Slide(id: 4, imageName: nil, icon: "doc.text.fill",
              title: "Your Medical History",
              subtitle: "Organised records, diagnoses, and past consultations — always at hand.",
              accentColor: .indigo,
              zoomScale: 1.68, zoomAnchor: UnitPoint(x: 0.15, y: 0.42)),

        Slide(id: 5, imageName: nil, icon: "lock.shield.fill",
              title: "Private by Design",
              subtitle: "End-to-end encrypted. You control who sees your data, and for how long.",
              accentColor: .green),
    ]

    private var active: Slide { slides[currentPage] }
    private var isZoomed: Bool { active.zoomScale != 1.0 }
    // Zoomed slides bleed into the text strip in light mode — force white text there
    private var forceLightText: Bool { [1, 3, 4].contains(active.id) && colorScheme == .light }
    private let animation: Animation = .spring(response: 0.6, dampingFraction: 0.82)

    // Particle colors derived from the current slide's accent — adaptive opacity via SpriteView
    private var particleColors: [Color] {
        [active.accentColor,
         active.accentColor.opacity(0.65),
         active.accentColor.opacity(0.35)]
    }

    var body: some View {
        ZStack(alignment: .bottom) {

            // ── Adaptive base ──────────────────────────────────────────────
            Color(.systemGroupedBackground).ignoresSafeArea()

            // ── Radial mesh gradient (like rest of app, tinted to accent) ──
            RadialGradient(
                colors: [
                    active.accentColor.opacity(colorScheme == .dark ? 0.28 : 0.13),
                    Color(.systemGroupedBackground)
                ],
                center: .top, startRadius: 0,
                endRadius: ((UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen.bounds.height ?? 800) * 0.85
            )
            .ignoresSafeArea()
            .animation(animation, value: currentPage)

            // ── SpriteKit particles (accent-matched, recreated per slide) ──
            SpriteView(
                scene: ParticleScene(colors: particleColors),
                options: [.allowsTransparency]
            )
            .ignoresSafeArea()
            .opacity(colorScheme == .dark ? 0.55 : 0.30)
            .id(currentPage)
            .transition(.opacity)
            .animation(.easeInOut(duration: 0.45), value: currentPage)

            // ── iPhone (swipeable, scales per slide) ───────────────────────
            iPhoneFrameView {
                slideContent(active)
            }
            .compositingGroup()
            .scaleEffect(active.zoomScale, anchor: active.zoomAnchor)
            .animation(animation, value: currentPage)
            .padding(.top, 50)
            .padding(.horizontal, 28)
            .padding(.bottom, 215)
            .gesture(
                DragGesture(minimumDistance: 40, coordinateSpace: .local)
                    .onEnded { value in
                        let horizontal = value.translation.width
                        let vertical   = abs(value.translation.height)
                        guard abs(horizontal) > vertical else { return }
                        if horizontal < 0 {
                            guard currentPage < slides.count - 1 else { return }
                            advance()
                        } else {
                            goBack()
                        }
                    }
            )

            // ── Top navigation bar (back + skip) ───────────────────────────
            VStack {
                HStack(alignment: .center) {
                    // Back chevron — hidden on first slide, native circular glass
                    if currentPage > 0 {
                        Button { goBack() } label: {
                            Image(systemName: "chevron.left")
                                .font(.body.weight(.bold))
                                .foregroundStyle(active.accentColor)
                                .frame(width: 44, height: 44)
                        }
                        .background(
                            Circle()
                                .fill(.clear)
                                .glassEffect(.regular, in: .circle)
                        )
                        .tint(active.accentColor)
                        .transition(.scale(scale: 0.7).combined(with: .opacity))
                    } else {
                        Color.clear.frame(width: 44, height: 44)
                    }

                    Spacer()

                    // Skip — hidden on last slide, glass capsule
                    if currentPage < slides.count - 1 {
                        Button {
                            withAnimation(animation) { authSheetState = .onboardingPersonal }
                        } label: {
                            Text("Skip")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(active.accentColor)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                        }
                        .background(
                            Capsule()
                                .fill(.clear)
                                .glassEffect(.regular, in: .capsule)
                        )
                        .tint(active.accentColor)
                        .transition(.opacity)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .animation(animation, value: currentPage)

                Spacer()
            }

            // ── Bottom text + controls strip ───────────────────────────────
            VStack(spacing: 10) {

                Text(active.title)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(forceLightText ? .white : .primary)
                    .multilineTextAlignment(.center)
                    .id("title-\(currentPage)")
                    .transition(.asymmetric(
                        insertion: .move(edge: .trailing).combined(with: .opacity),
                        removal:   .move(edge: .leading).combined(with: .opacity)
                    ))
                    .animation(animation, value: currentPage)

                Text(active.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(forceLightText ? .white.opacity(0.75) : .secondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 8)
                    .id("sub-\(currentPage)")
                    .transition(.asymmetric(
                        insertion: .move(edge: .trailing).combined(with: .opacity),
                        removal:   .move(edge: .leading).combined(with: .opacity)
                    ))
                    .animation(animation.delay(0.04), value: currentPage)

                // Page dots
                HStack(spacing: 7) {
                    ForEach(slides) { slide in
                        Capsule()
                            .fill(slide.id == currentPage
                                  ? active.accentColor
                                  : Color(.tertiaryLabel))
                            .frame(width: slide.id == currentPage ? 22 : 7, height: 7)
                            .animation(.spring(response: 0.35, dampingFraction: 0.72),
                                       value: currentPage)
                    }
                }
                .padding(.top, 2)

                // Continue / Get Started
                Button { advance() } label: {
                    Text(currentPage < slides.count - 1 ? "Continue" : "Get Started")
                        .fontWeight(.bold)
                        .foregroundStyle(.white)
                        .contentTransition(.numericText())
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity)
                }
                .tint(active.accentColor)
                .buttonStyle(.glassProminent)
                .buttonSizing(.flexible)
                .padding(.horizontal, 30)
                .animation(.easeInOut(duration: 0.25), value: currentPage)
            }
            .padding(.top, 18)
            .padding(.horizontal, 16)
            .frame(height: 215)
            .background {
                variableGlassBlur(radius: 15)
            }
        }
        // No preferredColorScheme — fully adaptive
    }

    // MARK: - Slide Content

    @ViewBuilder
    private func slideContent(_ slide: Slide) -> some View {
        if let name = slide.imageName, !name.isEmpty {
            Image(name).resizable().scaledToFill()
        } else {
            PlaceholderScreen(accentColor: slide.accentColor, icon: slide.icon)
        }
    }

    // MARK: - Variable Glass Blur

    @ViewBuilder
    private func variableGlassBlur(radius: CGFloat) -> some View {
        let tint: Color = colorScheme == .dark ? .black.opacity(0.5) : .clear
        Rectangle()
            .fill(.clear)
            .glassEffect(.clear.tint(tint), in: .rect)
            .blur(radius: radius)
            .padding([.horizontal, .bottom], -radius * 2)
            .ignoresSafeArea()
    }

    // MARK: - Navigation

    private func advance() {
        if currentPage < slides.count - 1 {
            HapticService.impact(.heavy)
            withAnimation(animation) { currentPage += 1 }
        } else {
            HapticService.success()
            withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) {
                authSheetState = .onboardingPersonal
            }
        }
    }

    private func goBack() {
        guard currentPage > 0 else { return }
        HapticService.impact(.heavy)
        withAnimation(animation) { currentPage -= 1 }
    }
}

#Preview {
    OnboardingCarouselView(authSheetState: .constant(.onboardingCarousel))
        .environmentObject(AuthService())
}
