import SwiftUI

@available(iOS 26, *)
struct SlotPickerView: View {
    let doctor: HMSDoctor
    let onSlotSelected: (Date, String) -> Void

    @EnvironmentObject private var authService: AuthService
    @State private var selectedDate = Date()
    @State private var selectedSlot: String?
    @State private var availableSlots: [String] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    private let appointmentService = SupabaseAppointmentService.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(Color.blue.opacity(0.15))
                        .frame(width: 36, height: 36)
                    Image(systemName: "calendar.badge.clock")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.blue.gradient)
                }
                Text("Select a date & time")
                    .font(.headline)
            }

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
                HStack(spacing: 14) {
                    ProgressView()
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Loading available slots...")
                            .font(.subheadline)
                        Text("Finding the best times for you")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(16)
            } else if let error = errorMessage {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.circle")
                        .foregroundStyle(.orange)
                    Text(error)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(16)
            } else if availableSlots.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "calendar.badge.exclamationmark")
                        .foregroundStyle(.secondary)
                    Text("No slots available for this date. Try another date.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(16)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                    ForEach(availableSlots, id: \.self) { slot in
                        let isSelected = selectedSlot == slot
                        Button {
                            selectedSlot = slot
                            onSlotSelected(selectedDate, slot)
                        } label: {
                            Text(slot)
                                .font(.subheadline.weight(.medium))
                                .padding(.vertical, 10)
                                .padding(.horizontal, 8)
                                .frame(maxWidth: .infinity)
                                .background(
                                    Group {
                                        if isSelected {
                                            Capsule()
                                                .fill(Color.green.gradient)
                                        } else {
                                            Capsule()
                                                .fill(Color.blue.opacity(0.12))
                                                .overlay(
                                                    Capsule()
                                                        .strokeBorder(Color.blue.opacity(0.28), lineWidth: 1)
                                                )
                                        }
                                    }
                                )
                                .foregroundColor(isSelected ? .white : .blue)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .glassCard(cornerRadius: 24)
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
        if let selectedSlot, !availableSlots.contains(selectedSlot) {
            self.selectedSlot = nil
        }
        isLoading = false
    }
}
