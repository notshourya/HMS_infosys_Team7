//
//  SharedComponents.swift
//  HMS
//
//  Hospital Management System — Reusable UI Components
//  Design: Glassmorphism + Radial Gradients (HMS design language)
//

import SwiftUI
import SpriteKit

// MARK: - Wrapping HStack (Flow Layout)

/// A horizontal layout that wraps content onto multiple lines when it overflows.
struct WrappingHStack: Layout {
    var alignment: Alignment = .center
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let result = computeLayout(proposal: proposal, subviews: subviews)
        return result.size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = computeLayout(proposal: proposal, subviews: subviews)
        for (index, position) in result.positions.enumerated() {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + position.x, y: bounds.minY + position.y),
                proposal: .unspecified
            )
        }
    }

    private struct LayoutResult {
        var size: CGSize
        var positions: [CGPoint]
    }

    private func computeLayout(proposal: ProposedViewSize, subviews: Subviews) -> LayoutResult {
        let maxWidth = proposal.width ?? .infinity
        var positions: [CGPoint] = []
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var lineHeight: CGFloat = 0
        var totalWidth: CGFloat = 0
        var lineStartIndex = 0

        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)

            if currentX + size.width > maxWidth, currentX > 0 {
                // Center the completed line
                let lineWidth = currentX - spacing
                if alignment == .center {
                    let offset = (maxWidth - lineWidth) / 2
                    for i in lineStartIndex..<index {
                        positions[i].x += offset
                    }
                }
                currentX = 0
                currentY += lineHeight + spacing
                lineHeight = 0
                lineStartIndex = index
            }

            positions.append(CGPoint(x: currentX, y: currentY))
            currentX += size.width + spacing
            lineHeight = max(lineHeight, size.height)
            totalWidth = max(totalWidth, currentX - spacing)
        }

        // Center the last line
        if alignment == .center {
            let lineWidth = currentX - spacing
            let offset = max(0, (maxWidth - lineWidth) / 2)
            for i in lineStartIndex..<positions.count {
                positions[i].x += offset
            }
        }

        return LayoutResult(
            size: CGSize(width: totalWidth, height: currentY + lineHeight),
            positions: positions
        )
    }
}

// MARK: - App Icon View

struct AppIconView: View {
    let iconName: String
    let size: CGFloat
    let gradient: Gradient

    var body: some View {
        ZStack {
            Image(systemName: iconName)
                .resizable()
                .scaledToFit()
                .frame(width: size * 0.5, height: size * 0.5)
                .foregroundStyle(
                    LinearGradient(gradient: gradient, startPoint: .topLeading, endPoint: .bottomTrailing)
                )
                .shadow(color: .black.opacity(0.2), radius: 10, y: 5)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - Floating Text Field

struct FloatingTextField: View {
    let icon: String
    let placeholder: String
    @Binding var text: String
    var accentColor: Color
    var isSecure: Bool = false
    var showPasswordToggle: Binding<Bool>? = nil
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(accentColor.opacity(isFocused ? 0.15 : 0.08))
                    .frame(width: 44, height: 44)
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(isFocused ? accentColor : accentColor.opacity(0.7))
            }
            .animation(.easeOut(duration: 0.2), value: isFocused)
            .allowsHitTesting(false)

            Group {
                if isSecure, showPasswordToggle?.wrappedValue != true {
                    SecureField(placeholder, text: $text)
                        .focused($isFocused)
                } else {
                    TextField(placeholder, text: $text)
                        .focused($isFocused)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }
            }
            .font(.system(size: 17))
            .foregroundColor(.primary)

            if let toggle = showPasswordToggle {
                Button {
                    toggle.wrappedValue.toggle()
                } label: {
                    ZStack {
                        Circle()
                            .fill(Color.secondary.opacity(0.1))
                            .frame(width: 36, height: 36)
                        Image(systemName: toggle.wrappedValue ? "eye.slash.fill" : "eye.fill")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                }
            } else {
                Spacer().frame(width: 8)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .glassEffect(in: .capsule)
        .overlay(
            Capsule()
                .strokeBorder(isFocused ? accentColor.opacity(0.5) : Color.clear, lineWidth: 2)
                .allowsHitTesting(false)
                .animation(.easeOut(duration: 0.2), value: isFocused)
        )
        .shadow(
            color: isFocused ? accentColor.opacity(0.15) : .black.opacity(0.03),
            radius: isFocused ? 8 : 4,
            y: isFocused ? 4 : 2
        )
        .contentShape(Rectangle())
        .onTapGesture { isFocused = true }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(placeholder)
        .accessibilityValue(text.isEmpty ? "Empty" : text)
        .accessibilityAddTraits(.isSearchField)
    }
}

// MARK: - Error Text View

struct ErrorTextView: View {
    let message: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.footnote)
                .foregroundColor(.orange)
                .accessibilityHidden(true)
            Text(message)
                .font(.footnote)
                .foregroundColor(.primary)
            Spacer()
        }
        .padding(14)
        .glassEffect(in: .capsule)
        .overlay(Capsule().stroke(Color.orange.opacity(0.3), lineWidth: 1))
        .transition(.scale.combined(with: .opacity))
        .animation(.snappy(duration: 0.25), value: message)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Error: \(message)")
        .accessibilityAddTraits(.isStaticText)
    }
}

// MARK: - Success Overlay View

struct SuccessOverlayView: View {
    let message: String
    let accentColor: Color
    @State private var animateCheckmark = false

    init(message: String, accentColor: Color = .blue) {
        self.message = message
        self.accentColor = accentColor
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.4).ignoresSafeArea()

            VStack(spacing: 20) {
                ZStack {
                    Circle().fill(accentColor.opacity(0.2)).frame(width: 100, height: 100)
                    Image(systemName: "checkmark")
                        .font(.system(size: 40, weight: .bold))
                        .foregroundColor(accentColor)
                        .scaleEffect(animateCheckmark ? 1.0 : 0.5)
                        .opacity(animateCheckmark ? 1.0 : 0)
                        .accessibilityHidden(true)
                }
                Text("Success!").font(.title2.bold())
                Text(message)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(40)
            .glassEffect(in: .rect(cornerRadius: 30))
            .shadow(color: .black.opacity(0.2), radius: 20)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Success. \(message)")
            .accessibilityAddTraits(.isModal)
            .onAppear {
                HapticService.success()
                withAnimation(.spring(response: 0.4, dampingFraction: 0.6).delay(0.3)) {
                    animateCheckmark = true
                }
            }
        }
    }
}

// MARK: - Empty State View

struct EmptyStateView: View {
    let icon: String
    let title: String
    var subtitle: String = ""
    var message: String? = nil
    var color: Color = .secondary
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    private var displayText: String {
        message ?? subtitle
    }

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 48))
                .foregroundStyle(color.opacity(0.5))
                .accessibilityHidden(true)
            Text(title)
                .font(.headline.bold())
            if !displayText.isEmpty {
                Text(displayText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
                    .tint(color)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(40)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title). \(displayText)")
    }
}

// MARK: - Dashboard Stat Pill

struct DashboardStatPill: View {
    let icon: String
    let label: String
    let value: String
    var color: Color = .blue

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(color.opacity(0.14))
                    .frame(width: 34, height: 34)

                Image(systemName: icon)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(color.gradient)
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(value)
                    .font(.title3.bold().monospacedDigit())
                    .foregroundStyle(.primary)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                Text(label)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            Capsule(style: .continuous)
                .fill(Color.white.opacity(0.68))
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(Color.white.opacity(0.45), lineWidth: 1)
        )
        .shadow(color: color.opacity(0.08), radius: 12, y: 4)
        .accessibleStat(label: label, value: value)
    }
}

// MARK: - Profile Avatar View

struct ProfileAvatarView: View {
    let initials: String
    var size: CGFloat = 50
    var gradient: [Color] = [.blue, .cyan]
    var color: Color? = nil

    private var resolvedGradient: [Color] {
        if let color {
            return [color, color.opacity(0.7)]
        }
        return gradient
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    LinearGradient(colors: resolvedGradient, startPoint: .topLeading, endPoint: .bottomTrailing)
                )
            Text(initials)
                .font(.system(size: size * 0.35, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - Settings Row

struct SettingsRow: View {
    let icon: String
    let title: String
    var color: Color = .blue
    var action: (() -> Void)? = nil

    var body: some View {
        Button {
            HapticService.selection()
            action?()
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(color.opacity(0.15))
                        .frame(width: 34, height: 34)
                    Image(systemName: icon)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(color)
                }
                .accessibilityHidden(true)
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Section Header

struct SectionHeader: View {
    let title: String
    var icon: String? = nil

    var body: some View {
        HStack(spacing: 8) {
            if let icon {
                Image(systemName: icon)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            Text(title)
                .font(.title2.bold())
        }
        .padding(.horizontal)
        .accessibilityAddTraits(.isHeader)
        .accessibilityLabel(title)
    }
}

// MARK: - Staggered Fade In Modifier

struct StaggeredFadeInModifier: ViewModifier {
    let delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.patientReduceMotionEnabled) private var patientReduceMotion
    @State private var hasAppeared = false

    func body(content: Content) -> some View {
        if reduceMotion || patientReduceMotion {
            content
        } else {
            content
                .opacity(hasAppeared ? 1 : 0)
                .offset(y: hasAppeared ? 0 : 20)
                .animation(.easeOut(duration: 0.5).delay(delay), value: hasAppeared)
                .onAppear {
                    withAnimation { hasAppeared = true }
                }
        }
    }
}

extension View {
    func animateOnAppear(delay: Double = 0) -> some View {
        modifier(StaggeredFadeInModifier(delay: delay))
    }
}

// MARK: - Glass Card Modifier

private struct GlassCardModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.patientReduceTransparencyEnabled) private var patientReduceTransparency

    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        if reduceTransparency || patientReduceTransparency {
            content
                .padding(20)
                .background(
                    shape.fill(Color(uiColor: .secondarySystemGroupedBackground))
                )
                .overlay(
                    shape.stroke(Color.primary.opacity(0.08), lineWidth: 1)
                )
        } else {
            content
                .padding(20)
                .glassEffect(in: .rect(cornerRadius: cornerRadius))
        }
    }
}

private struct GlassFieldModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.patientReduceTransparencyEnabled) private var patientReduceTransparency

    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        if reduceTransparency || patientReduceTransparency {
            content
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                )
        } else {
            content
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
                )
        }
    }
}

extension View {
    func glassCard(cornerRadius: CGFloat = 30) -> some View {
        modifier(GlassCardModifier(cornerRadius: cornerRadius))
    }

    /// Lightweight glass style for inline form text fields.
    /// Replaces `.textFieldStyle(.roundedBorder)` with the app's glassmorphism look.
    func glassField(cornerRadius: CGFloat = 12) -> some View {
        modifier(GlassFieldModifier(cornerRadius: cornerRadius))
    }
}

// MARK: - Calendar Header View

struct CalendarHeaderView: View {
    @Binding var selectedDate: Date
    var themeColor: Color = .blue
    var accentColor: Color? = nil
    /// Number of weeks before today to include (default 1)
    var pastWeeks: Int = 1
    /// Number of weeks after today to include (default 1)
    var futureWeeks: Int = 1
    /// Dates that should show an activity dot (pass scheduledDate / updatedAt values)
    var activityDates: Set<Date> = []

    private var resolvedColor: Color { accentColor ?? themeColor }

    private let calendar = Calendar.current
    @State private var scrollPosition: Date?

    private var normalizedActivity: Set<Date> {
        Set(activityDates.map { calendar.startOfDay(for: $0) })
    }

    private var weeks: [[Date]] {
        let today = Date()
        var allWeeks: [[Date]] = []
        for weekOffset in (-pastWeeks)...futureWeeks {
            if let weekStart = getMonday(for: today, weekOffset: weekOffset) {
                let week = (0..<7).compactMap {
                    calendar.date(byAdding: .day, value: $0, to: weekStart)
                }
                allWeeks.append(week)
            }
        }
        return allWeeks
    }

    private var currentWeekFirstDay: Date? {
        weeks[safe: pastWeeks]?.first
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(weeks, id: \.self) { week in
                    if let firstDay = week.first {
                        WeekRowView(
                            dates: week,
                            selectedDate: $selectedDate,
                            themeColor: resolvedColor,
                            activityDates: normalizedActivity
                        )
                        .containerRelativeFrame(.horizontal)
                        .id(firstDay)
                    }
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $scrollPosition)
        .sensoryFeedback(.selection, trigger: scrollPosition)
        .defaultScrollAnchor(.center)
        .onAppear {
            if scrollPosition == nil {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                    scrollPosition = currentWeekFirstDay
                }
            }
        }
    }

    private func getMonday(for date: Date, weekOffset: Int) -> Date? {
        guard let targetWeek = calendar.date(byAdding: .weekOfYear, value: weekOffset, to: date) else { return nil }
        let weekday = calendar.component(.weekday, from: targetWeek)
        let daysFromMonday = (weekday == 1) ? -6 : -(weekday - 2)
        return calendar.date(byAdding: .day, value: daysFromMonday, to: targetWeek)
    }
}

struct WeekRowView: View {
    let dates: [Date]
    @Binding var selectedDate: Date
    var themeColor: Color
    var activityDates: Set<Date> = []

    private let calendar = Calendar.current

    var body: some View {
        HStack(spacing: 8) {
            ForEach(dates, id: \.self) { date in
                let isSelected = calendar.isDate(date, inSameDayAs: selectedDate)
                let isToday    = calendar.isDateInToday(date)
                let hasActivity = activityDates.contains(calendar.startOfDay(for: date))

                VStack(spacing: 2) {
                    Text(date.formatted(.dateTime.weekday(.abbreviated)))
                        .font(.caption)
                        .fontWeight(.medium)
                        .foregroundStyle(.secondary)
                    Text(date.formatted(.dateTime.day()))
                        .font(.title3)
                        .fontWeight(isToday ? .bold : .regular)
                        .foregroundStyle(
                            isSelected ? .white
                            : isToday ? themeColor : .primary
                        )
                        .frame(width: 45, height: 45)
                        .background {
                            if isSelected {
                                Circle()
                                    .glassEffect(.clear.tint(themeColor), in: .circle)
                                    .opacity(0.8)
                            } else if isToday {
                                Circle()
                                    .stroke(themeColor, lineWidth: 2)
                                    .glassEffect(in: .circle)
                            }
                        }
                    // Activity dot
                    Circle()
                        .fill(isSelected ? Color.white.opacity(0.8) : themeColor)
                        .frame(width: 5, height: 5)
                        .opacity(hasActivity ? 1 : 0)
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                        selectedDate = date
                    }
                }
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
    }
}

// MARK: - Press Actions Modifier

struct PressActions: ViewModifier {
    var onPress: () -> Void
    var onRelease: () -> Void

    func body(content: Content) -> some View {
        content
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in onPress() }
                    .onEnded { _ in onRelease() }
            )
    }
}

extension View {
    func pressEvents(onPress: @escaping () -> Void, onRelease: @escaping () -> Void) -> some View {
        modifier(PressActions(onPress: onPress, onRelease: onRelease))
    }
}
