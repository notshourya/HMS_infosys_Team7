import SwiftUI

@available(iOS 26, *)
struct ConditionCardView: View {
    let condition: PossibleCondition
    let onTap: () -> Void

    private var iconName: String {
        let lower = condition.name.lowercased()
        if lower.contains("heart") || lower.contains("circulat") || lower.contains("chest") {
            return "heart.fill"
        } else if lower.contains("stomach") || lower.contains("digest") || lower.contains("gut") {
            return "leaf.fill"
        } else if lower.contains("lung") || lower.contains("breath") || lower.contains("respiratory") {
            return "lungs.fill"
        } else if lower.contains("muscle") || lower.contains("joint") || lower.contains("bone") {
            return "figure.walk"
        } else if lower.contains("skin") || lower.contains("rash") {
            return "hand.raised.fill"
        } else if lower.contains("head") || lower.contains("brain") || lower.contains("neuro") {
            return "brain.head.profile"
        } else if lower.contains("eye") || lower.contains("vision") {
            return "eye.fill"
        } else if lower.contains("ear") || lower.contains("throat") || lower.contains("nose") {
            return "ear.fill"
        } else {
            return "stethoscope"
        }
    }

    private var iconColor: Color {
        let lower = condition.name.lowercased()
        if lower.contains("heart") || lower.contains("circulat") || lower.contains("chest") {
            return .red
        } else if lower.contains("stomach") || lower.contains("digest") {
            return .green
        } else if lower.contains("lung") || lower.contains("breath") {
            return .cyan
        } else if lower.contains("muscle") || lower.contains("joint") || lower.contains("bone") {
            return .orange
        } else if lower.contains("skin") || lower.contains("rash") {
            return .pink
        } else if lower.contains("head") || lower.contains("brain") || lower.contains("neuro") {
            return .purple
        } else {
            return .blue
        }
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 14) {
                // Icon circle
                ZStack {
                    Circle()
                        .fill(iconColor.opacity(0.15))
                        .frame(width: 48, height: 48)
                    Image(systemName: iconName)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(iconColor.gradient)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(condition.name)
                            .font(.headline)
                            .foregroundColor(.primary)

                        if condition.urgencyNote != nil {
                            Text("Sooner Care")
                                .font(.caption2.bold())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .foregroundStyle(.red)
                                .background(Capsule().fill(Color.red.opacity(0.15)))
                        }
                    }

                    Text(condition.description)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(.tertiary)
            }
            .glassCard(cornerRadius: 20)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Care area: \(condition.name). \(condition.description)")
        .accessibilityHint("Shows matching doctors for this care area.")
    }
}
