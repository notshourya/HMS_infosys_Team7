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
    @EnvironmentObject var a11y: PatientAccessibilitySettings
    @EnvironmentObject var readAloudService: PatientReadAloudService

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

    private var screenTitle: String {
        a11y.copy("Appointments", plain: "Visits")
    }

    private var appointmentsReadAloudSummary: String {
        let intro = "Here is your \(screenTitle.lowercased()) summary for \(selectedDate.formatted(date: .complete, time: .omitted))."
        guard !filteredAppointments.isEmpty else {
            return "\(intro) You do not have any \(selectedFilter == nil ? "" : selectedFilter!.displayName.lowercased() + " ")\(screenTitle.lowercased()) on this date."
        }

        let details = filteredAppointments.prefix(3).map { appointment in
            let doctor = dataStore.doctor(for: appointment.doctorId)?.fullName ?? "Doctor"
            return "\(doctor) at \(appointment.timeSlot), \(appointment.status.displayName)."
        }.joined(separator: " ")

        return "\(intro) You have \(filteredAppointments.count) \(screenTitle.lowercased()) scheduled. \(details)"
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
                            title: a11y.copy("No Appointments on \(selectedDate.formatted(.dateTime.month().day()))", plain: "No Visits on \(selectedDate.formatted(.dateTime.month().day()))"),
                            message: a11y.copy("You don't have any \(selectedFilter?.displayName.lowercased() ?? "") appointments for this date.", plain: "You do not have any \(selectedFilter?.displayName.lowercased() ?? "") visits for this date."),
                            actionTitle: a11y.copy("Book Appointment", plain: "Book Visit")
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
            .navigationTitle(screenTitle)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showBooking = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .patientTouchTarget()
                    .accessibilityLabel(a11y.copy("Book appointment", plain: "Book visit"))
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
                    .patientTouchTarget()
                    .accessibilityLabel("Filter \(screenTitle.lowercased())")
                }

                if a11y.readAloudEnabled {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            readAloudService.toggle(appointmentsReadAloudSummary)
                        } label: {
                            Image(systemName: readAloudService.isSpeaking ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        }
                        .patientTouchTarget()
                        .accessibilityLabel(readAloudService.isSpeaking ? "Stop reading \(screenTitle.lowercased()) summary" : "Read \(screenTitle.lowercased()) summary aloud")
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
                    Text(appointment.timeSlot)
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
        .accessibilityLabel("\(doctor?.fullName ?? "Doctor") appointment, \(appointment.scheduledAt.mediumDateString) at \(appointment.timeSlot), status: \(appointment.status.displayName)")
        .accessibilityHint("Opens appointment details.")
    }

    private func statusColor(_ status: AppointmentStatus) -> Color {
        a11y.appointmentStatusColor(status)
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
