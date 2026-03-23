import SwiftUI

@available(iOS 26, *)
struct ConditionCardView: View {
    let condition: PossibleCondition
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(condition.name)
                        .font(.headline)
                        .foregroundColor(.primary)
                    Spacer()
                    if condition.urgencyNote != nil {
                        Label("Urgent", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundColor(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.red, in: Capsule())
                    }
                    Image(systemName: "chevron.right")
                        .foregroundColor(.secondary)
                }
                Text(condition.description)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.leading)
                if let urgency = condition.urgencyNote {
                    Text(urgency)
                        .font(.caption)
                        .foregroundColor(.red)
                }
            }
            .padding()
            .background(Color(.systemBackground))
            .cornerRadius(12)
            .shadow(color: .black.opacity(0.06), radius: 4, y: 2)
        }
        .buttonStyle(.plain)
    }
}
