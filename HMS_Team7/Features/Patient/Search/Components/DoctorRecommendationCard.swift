import SwiftUI

@available(iOS 26, *)
struct DoctorRecommendationCard: View {
    let doctor: HMSDoctor
    let departmentName: String
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 14) {
                ProfileAvatarView(
                    initials: String(doctor.name.prefix(2)).uppercased(),
                    size: 48
                )

                VStack(alignment: .leading, spacing: 4) {
                    Text(doctor.name)
                        .font(.headline)
                        .foregroundColor(.primary)
                    Text(doctor.designation)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    Text(departmentName)
                        .font(.caption.bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .foregroundStyle(.blue)
                        .background(Capsule().fill(Color.blue.opacity(0.15)))
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(.tertiary)
            }
            .glassCard(cornerRadius: 20)
        }
        .buttonStyle(.plain)
    }
}
