import SwiftUI

struct DoctorRecommendationCard: View {
    let doctor: HMSDoctor
    let departmentName: String
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(Color.accentColor.opacity(0.15))
                        .frame(width: 50, height: 50)
                    Text(doctor.name.prefix(1).uppercased())
                        .font(.title2.bold())
                        .foregroundColor(.accentColor)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(doctor.name)
                        .font(.headline)
                        .foregroundColor(.primary)
                    Text(doctor.designation)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    Text(departmentName)
                        .font(.caption)
                        .foregroundColor(.accentColor)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .foregroundColor(.secondary)
            }
            .padding()
            .background(Color(.systemBackground))
            .cornerRadius(12)
            .shadow(color: .black.opacity(0.06), radius: 4, y: 2)
        }
        .buttonStyle(.plain)
    }
}
