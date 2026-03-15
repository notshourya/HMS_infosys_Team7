//
//  PatientAppointmentsView.swift
//  HMS
//
//  Hospital Management System — Patient Appointments Tab
//

import SwiftUI

struct PatientAppointmentsView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService

    @State private var selectedFilter: AppointmentStatus? = nil
    @State private var showBooking = false
    @State private var selectedDate: Date = Date()
    @State private var calendarWeekIndex: Int? = 104
    @State private var selectedAppointment: HMSAppointment?
    @State private var loadErrorMessage: String?

    private let accentColor: Color = .blue
    private let calendar = Calendar.current

    private var appointmentDates: Set<String> {
        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"
        return Set(dataStore.appointments.map { df.string(from: $0.scheduledDate) })
    }

    private var filteredAppointments: [HMSAppointment] {
        var result = dataStore.appointments
            .filter { calendar.isDate($0.scheduledDate, inSameDayAs: selectedDate) }

        if let filter = selectedFilter {
            if filter == .cancelled {
                result = result.filter { $0.status == .cancelled || $0.status == .declined }
            } else {
                result = result.filter { $0.status == filter }
            }
        }

        return result.sorted { $0.scheduledAt < $1.scheduledAt }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let loadErrorMessage {
                        ErrorTextView(message: loadErrorMessage)
                            .padding(.horizontal, 20)
                    }

                    // Infinite week calendar
                    InfiniteWeekCalendar(
                        selectedDate: $selectedDate,
                        scrolledIndex: $calendarWeekIndex,
                        appointmentDates: appointmentDates,
                        accentColor: accentColor
                    )
                    .animateOnAppear(delay: 0)

                    // Appointment list
                    if filteredAppointments.isEmpty {
                        EmptyStateView(
                            icon: "calendar.badge.exclamationmark",
                            title: "No Appointments on \(selectedDate.formatted(.dateTime.month().day()))",
                            message: "You don't have any \(selectedFilter?.displayName.lowercased() ?? "") appointments for this date.",
                            actionTitle: "Book Appointment"
                        ) {
                            showBooking = true
                        }
                        .padding(.top, 30)
                    } else {
                        LazyVStack(spacing: 12) {
                            ForEach(Array(filteredAppointments.enumerated()), id: \.element.id) { index, appointment in
                                Button {
                                    selectedAppointment = appointment
                                } label: {
                                    appointmentRow(appointment)
                                }
                                .buttonStyle(.plain)
                                .animateOnAppear(delay: 0.1 + Double(index) * 0.05)
                            }
                        }
                        .padding(.horizontal, 20)
                    }

                    Spacer(minLength: 40)
                }
                .padding(.top, 10)
            }
            .background {
                RadialGradient(colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)], center: .top, startRadius: 10, endRadius: 1000)
                    .ignoresSafeArea()
            }
            .navigationTitle("Appointments")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showBooking = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            selectedFilter = nil
                        } label: {
                            Label("All", systemImage: "calendar")
                        }
                        Divider()
                        Button {
                            selectedFilter = .confirmed
                        } label: {
                            Label("Upcoming", systemImage: "calendar.badge.checkmark")
                        }
                        .tint(.green)
                        Button {
                            selectedFilter = .pending
                        } label: {
                            Label("Pending", systemImage: "clock.fill")
                        }
                        .tint(.blue)
                        Button {
                            selectedFilter = .completed
                        } label: {
                            Label("Completed", systemImage: "checkmark.seal.fill")
                        }
                        .tint(.teal)
                        Button {
                            selectedFilter = .followUpPending
                        } label: {
                            Label("Follow-Up", systemImage: "arrow.uturn.right.circle.fill")
                        }
                        .tint(.purple)
                        Button {
                            selectedFilter = .cancelled
                        } label: {
                            Label("Cancelled", systemImage: "xmark.circle.fill")
                        }
                        .tint(.red)
                    } label: {
                        Image(systemName: selectedFilter == nil
                              ? "line.3.horizontal.decrease.circle"
                              : "line.3.horizontal.decrease.circle.fill")
                    }
                }
            }
            .sheet(isPresented: $showBooking) {
                AppointmentBookingView()
            }
            .sheet(item: $selectedAppointment) { appointment in
                AppointmentDetailSheet(appointment: appointment)
            }
            .task {
                await loadAppointmentsFromSupabase()
            }
            .onChange(of: showBooking) {
                if !showBooking {
                    Task { await loadAppointmentsFromSupabase() }
                }
            }
        }
    }

    // MARK: - Appointment Row

    @ViewBuilder
    private func appointmentRow(_ appointment: HMSAppointment) -> some View {
        let doctor = dataStore.doctor(for: appointment.doctorId)

        HStack(spacing: 14) {
            ProfileAvatarView(
                initials: doctor?.initials ?? "?",
                size: 48,
                color: .teal
            )

            VStack(alignment: .leading, spacing: 4) {
                Text(doctor?.fullName ?? "Doctor")
                    .font(.headline)
                    .foregroundStyle(.primary)

                if let dept = doctor.flatMap({ d in dataStore.departments.first(where: { $0.id == d.departmentId }) }) {
                    Text(dept.name)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 4) {
                    Image(systemName: "clock")
                        .font(.caption2)
                        .accessibilityHidden(true)
                    Text(appointment.scheduledAt.mediumDateString)
                        .font(.caption)
                }
                .foregroundStyle(.secondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 4) {
                Image(systemName: appointment.status.icon)
                    .foregroundStyle(statusColor(appointment.status).gradient)
                    .accessibilityHidden(true)

                Text(appointment.status.displayName)
                    .font(.caption2.bold())
                    .foregroundStyle(statusColor(appointment.status))
            }

            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(16)
        .glassCard()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(doctor?.fullName ?? "Doctor") appointment, \(appointment.scheduledAt.mediumDateString), status: \(appointment.status.displayName)")
    }

    private func statusColor(_ status: AppointmentStatus) -> Color {
        switch status {
        case .pending: .blue
        case .confirmed: .green
        case .inProgress: .orange
        case .completed: .teal
        case .cancelled, .declined: .red
        case .followUpPending: .purple
        case .rescheduled: .orange
        }
    }

    @MainActor
    private func loadAppointmentsFromSupabase() async {
        guard let accessToken = auth.currentAccessToken,
              let patientId = auth.currentUserId else { return }

        do {
            try await dataStore.refreshPatientBookingData(accessToken: accessToken, patientId: patientId)
            loadErrorMessage = nil
        } catch {
            loadErrorMessage = "Could not refresh appointments right now."
        }
    }
}

#Preview {
    PatientAppointmentsView()
        .environmentObject(HMSDataStore())
}
