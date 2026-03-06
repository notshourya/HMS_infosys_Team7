//
//  PatientCalendarView.swift
//  HMS
//
//  Hospital Management System — Patient Calendar Tab
//

import SwiftUI

struct PatientCalendarView: View {
    @EnvironmentObject var dataStore: HMSDataStore

    @State private var selectedDate = Date()
    @State private var hasAppeared = false

    private let accentColor: Color = .blue

    private var eventsForSelectedDate: [HMSAppointment] {
        dataStore.appointments.filter {
            Calendar.current.isDate($0.scheduledAt, inSameDayAs: selectedDate)
        }
    }

    private var remindersForDate: [HMSReminder] {
        dataStore.activeReminders.filter {
            Calendar.current.isDate($0.scheduledAt, inSameDayAs: selectedDate)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // MARK: - Calendar Header
                    CalendarHeaderView(
                        selectedDate: $selectedDate,
                        accentColor: accentColor
                    )
                    .animateOnAppear(delay: 0)

                    // MARK: - Day's Schedule
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(
                            title: selectedDate.relativeDateString,
                            icon: "clock"
                        )
                        .padding(.horizontal, 20)

                        if eventsForSelectedDate.isEmpty && remindersForDate.isEmpty {
                            EmptyStateView(
                                icon: "calendar.badge.checkmark",
                                title: "Nothing Scheduled",
                                message: "You have no events on this day."
                            )
                            .padding(.top, 20)
                        } else {
                            // Appointments
                            ForEach(eventsForSelectedDate) { appointment in
                                timelineRow(
                                    time: appointment.scheduledAt.timeString,
                                    title: dataStore.doctor(for: appointment.doctorId)?.fullName ?? "Appointment",
                                    subtitle: appointment.status.displayName,
                                    icon: "stethoscope",
                                    color: .blue
                                )
                                .padding(.horizontal, 20)
                            }

                            // Reminders
                            ForEach(remindersForDate) { reminder in
                                timelineRow(
                                    time: reminder.scheduledAt.timeString,
                                    title: reminder.title,
                                    subtitle: reminder.body,
                                    icon: reminder.type == .medication ? "pill.fill" : "bell.fill",
                                    color: reminder.type == .medication ? .green : .orange
                                )
                                .padding(.horizontal, 20)
                            }
                        }
                    }
                    .animateOnAppear(delay: 0.15)

                    Spacer(minLength: 40)
                }
                .padding(.top, 10)
            }
            .background {
                RadialGradient(
                    colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                    center: .top,
                    startRadius: 10,
                    endRadius: 1000
                )
                .ignoresSafeArea()
            }
            .navigationTitle("Calendar")
        }
    }

    @ViewBuilder
    private func timelineRow(time: String, title: String, subtitle: String?, icon: String, color: Color) -> some View {
        HStack(spacing: 14) {
            // Time column
            Text(time)
                .font(.caption.bold().monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 50, alignment: .trailing)

            // Dot & line
            Circle()
                .fill(color.gradient)
                .frame(width: 10, height: 10)

            // Content
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Image(systemName: icon)
                .foregroundStyle(color.gradient)
        }
        .padding(14)
        .glassCard()
    }
}

#Preview {
    PatientCalendarView()
        .environmentObject(HMSDataStore())
}
