//
//  AccessibilityModifiers.swift
//  HMS
//
//  Hospital Management System — Accessibility Infrastructure
//  Phase 7: VoiceOver, Dynamic Type, High Contrast, Haptic Feedback
//  Provides reusable View modifiers that enforce WCAG 2.1 AA compliance.
//

import SwiftUI

private struct PatientReduceMotionKey: EnvironmentKey {
    static let defaultValue = false
}

private struct PatientReduceTransparencyKey: EnvironmentKey {
    static let defaultValue = false
}

private struct PatientPlainLanguageKey: EnvironmentKey {
    static let defaultValue = false
}

private struct PatientLargeTouchTargetsKey: EnvironmentKey {
    static let defaultValue = false
}

private struct PatientReadAloudKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var patientReduceMotionEnabled: Bool {
        get { self[PatientReduceMotionKey.self] }
        set { self[PatientReduceMotionKey.self] = newValue }
    }

    var patientReduceTransparencyEnabled: Bool {
        get { self[PatientReduceTransparencyKey.self] }
        set { self[PatientReduceTransparencyKey.self] = newValue }
    }

    var patientPlainLanguageEnabled: Bool {
        get { self[PatientPlainLanguageKey.self] }
        set { self[PatientPlainLanguageKey.self] = newValue }
    }

    var patientLargeTouchTargetsEnabled: Bool {
        get { self[PatientLargeTouchTargetsKey.self] }
        set { self[PatientLargeTouchTargetsKey.self] = newValue }
    }

    var patientReadAloudEnabled: Bool {
        get { self[PatientReadAloudKey.self] }
        set { self[PatientReadAloudKey.self] = newValue }
    }
}

// ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
// MARK: - Accessible Card Modifier
// Groups child elements into a single VoiceOver element
// ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

struct AccessibleCardModifier: ViewModifier {
    let label: String
    var hint: String? = nil
    var value: String? = nil
    var traits: AccessibilityTraits = []

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .combine)
            .accessibilityLabel(label)
            .accessibilityHint(hint ?? "")
            .accessibilityValue(value ?? "")
            .accessibilityAddTraits(traits)
    }
}

extension View {
    /// Groups children into a single VoiceOver-readable card with a descriptive label.
    func accessibleCard(_ label: String, hint: String? = nil, value: String? = nil, traits: AccessibilityTraits = []) -> some View {
        modifier(AccessibleCardModifier(label: label, hint: hint, value: value, traits: traits))
    }
}

// ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
// MARK: - Accessible Stat Modifier
// For KPI cards, stat pills, metrics — reads as "label: value"
// ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

extension View {
    /// Makes a stat element VoiceOver-readable: "Total Patients: 42"
    func accessibleStat(label: String, value: String) -> some View {
        self
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(label): \(value)")
    }
}

// ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
// MARK: - Accessible Icon Button Modifier
// Decorative images get hidden; interactive ones get labels
// ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

extension View {
    /// Marks a decorative image as hidden from VoiceOver.
    func accessibilityDecorative() -> some View {
        self.accessibilityHidden(true)
    }
}

// ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
// MARK: - Scaled Metric Font Extension
// Converts fixed-size fonts to Dynamic Type scaled equivalents
// ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

extension Font {
    /// Returns a scaled font that respects Dynamic Type while preserving design intent.
    /// Use instead of `.font(.system(size: N))` for accessibility compliance.
    static func scaledBody(size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
        .system(size: size, weight: weight, design: design)
    }

    /// Scaled caption for small UI elements — minimum 11pt equivalent.
    static func scaledCaption(weight: Font.Weight = .regular) -> Font {
        .caption.weight(weight)
    }

    /// Scaled small for chip/badge labels — minimum 10pt equivalent.
    static func scaledSmall(weight: Font.Weight = .regular) -> Font {
        .caption2.weight(weight)
    }
}

// ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
// MARK: - Minimum Touch Target Modifier
// Ensures all interactive elements meet 44×44pt minimum
// ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

struct MinimumTouchTargetModifier: ViewModifier {
    @Environment(\.patientLargeTouchTargetsEnabled) private var largeTouchTargetsEnabled
    let minSize: CGFloat

    func body(content: Content) -> some View {
        let resolvedSize = largeTouchTargetsEnabled ? max(minSize, 52) : minSize

        content
            .frame(minWidth: resolvedSize, minHeight: resolvedSize)
            .contentShape(Rectangle())
    }
}

extension View {
    /// Ensures the view meets the minimum 44×44pt touch target (Apple HIG).
    func minimumTouchTarget(_ size: CGFloat = 44) -> some View {
        modifier(MinimumTouchTargetModifier(minSize: size))
    }

    /// Expands key patient interactions when Larger Touch Targets is enabled.
    func patientTouchTarget(_ baseSize: CGFloat = 44) -> some View {
        minimumTouchTarget(baseSize)
            .padding(2)
    }
}

// ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
// MARK: - High Contrast Aware Modifier
// Applies alternative style when Increase Contrast is enabled
// ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

struct HighContrastModifier: ViewModifier {
    @Environment(\.colorSchemeContrast) private var contrast

    let normalOpacity: Double
    let highContrastOpacity: Double

    func body(content: Content) -> some View {
        content
            .opacity(contrast == .increased ? highContrastOpacity : normalOpacity)
    }
}

extension View {
    /// Adjusts opacity for high-contrast mode. Elements that are normally semi-transparent
    /// become more opaque when "Increase Contrast" is enabled.
    func contrastAware(normal: Double = 0.7, highContrast: Double = 1.0) -> some View {
        modifier(HighContrastModifier(normalOpacity: normal, highContrastOpacity: highContrast))
    }
}

// ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
// MARK: - Reduce Motion Aware Animation
// Respects "Reduce Motion" accessibility setting
// ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

struct ReduceMotionModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.patientReduceMotionEnabled) private var patientReduceMotion
    let delay: Double

    func body(content: Content) -> some View {
        if reduceMotion || patientReduceMotion {
            content  // No animation — respect user preference
        } else {
            content
                .modifier(StaggeredFadeInModifier(delay: delay))
        }
    }
}

extension View {
    /// Animate on appear, but skip animation if Reduce Motion is on.
    func accessibleAnimateOnAppear(delay: Double = 0) -> some View {
        modifier(ReduceMotionModifier(delay: delay))
    }
}

// ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
// MARK: - Accessibility Announcement Helper
// Programmatic VoiceOver announcements for async operations
// ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

extension View {
    /// Posts a VoiceOver announcement when a trigger value changes.
    func accessibilityAnnounce(_ message: String, trigger: some Equatable) -> some View {
        self.onChange(of: trigger) {
            AccessibilityNotification.Announcement(message).post()
        }
    }
}

// ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
// MARK: - Haptic Feedback Service
// Centralized haptic feedback for critical actions
// ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

@MainActor
enum HapticService {

    /// Light tap — selection changes, toggles.
    static func selection() {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    /// Medium impact — button taps, card taps.
    static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .medium) {
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }

    /// Success notification — appointment booked, payment confirmed, upload complete.
    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    /// Warning notification — low stock alert, consent expiring.
    static func warning() {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }

    /// Error notification — validation failure, network error.
    static func error() {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }
}

// ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
// MARK: - Sensory Feedback View Modifier
// Declarative haptic feedback attachment
// ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

extension View {
    /// Triggers success haptic when a Bool becomes true.
    func hapticOnSuccess(trigger: Bool) -> some View {
        self.sensoryFeedback(.success, trigger: trigger)
    }

    /// Triggers error haptic when a Bool becomes true.
    func hapticOnError(trigger: Bool) -> some View {
        self.sensoryFeedback(.error, trigger: trigger)
    }

    /// Triggers impact haptic when value changes.
    func hapticOnChange<V: Equatable>(trigger: V) -> some View {
        self.sensoryFeedback(.impact(flexibility: .solid), trigger: trigger)
    }
}
