import SwiftUI

@available(iOS 26, *)
struct SlotPickerView: View {
    let doctor: HMSDoctor
    let onSlotSelected: (Date, String) -> Void

    @EnvironmentObject private var authService: AuthService
    @State private var selectedDate = Date()
    @State private var availableSlots: [String] = []
    @State private var isLoading = false
    @State private var errorMessage: String?

    private let appointmentService = SupabaseAppointmentService.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Select a date & time")
                .font(.headline)

            DatePicker(
                "Date",
                selection: $selectedDate,
                in: Date()...,
                displayedComponents: .date
            )
            .datePickerStyle(.compact)
            .onChange(of: selectedDate) {
                Task { await loadSlots() }
            }

            if isLoading {
                ProgressView("Loading available slots...")
                    .frame(maxWidth: .infinity)
                    .padding()
            } else if let error = errorMessage {
                Text(error)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .padding()
            } else if availableSlots.isEmpty {
                Text("No slots available for this date. Try another date.")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .padding()
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 8) {
                    ForEach(availableSlots, id: \.self) { slot in
                        Button {
                            onSlotSelected(selectedDate, slot)
                        } label: {
                            Text(slot)
                                .font(.subheadline)
                                .padding(.vertical, 8)
                                .frame(maxWidth: .infinity)
                                .background(Color.accentColor.opacity(0.1))
                                .foregroundColor(.accentColor)
                                .cornerRadius(8)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding()
        .background(Color(.systemBackground))
        .cornerRadius(12)
        .shadow(color: .black.opacity(0.06), radius: 4, y: 2)
        .task { await loadSlots() }
    }

    private func loadSlots() async {
        guard let token = authService.currentAccessToken else { return }
        isLoading = true
        errorMessage = nil
        do {
            availableSlots = try await appointmentService.fetchAvailableTimeSlots(
                accessToken: token,
                doctorId: doctor.id,
                on: selectedDate
            )
        } catch {
            errorMessage = "Could not load slots. Please try again."
        }
        isLoading = false
    }
}
