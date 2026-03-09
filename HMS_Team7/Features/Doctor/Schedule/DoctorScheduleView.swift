//
//  DoctorScheduleView.swift
//  HMS
//
//  Hospital Management System — Doctor Schedule Tab
//

import SwiftUI

struct DoctorScheduleView: View {
    @EnvironmentObject var dataStore: HMSDataStore

    @State private var selectedDate = Date()
    @State private var showSlotManagement = false
    @State private var selectedAppointment: HMSAppointment?

    private let accentColor: Color = .teal

    private var appointmentsForDate: [HMSAppointment] {
        dataStore.appointments.filter {
            Calendar.current.isDate($0.scheduledAt, inSameDayAs: selectedDate)
        }.sorted { $0.scheduledAt < $1.scheduledAt }
    }

    var embedded: Bool = false

    var body: some View {
        if embedded { innerContent } else { NavigationStack { innerContent } }
    }

    @ViewBuilder
    private var innerContent: some View {
            ScrollView {
                VStack(spacing: 20) {
                    CalendarHeaderView(selectedDate: $selectedDate, accentColor: accentColor)
                        .animateOnAppear(delay: 0)

                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: "\(appointmentsForDate.count) Appointments", icon: "calendar.badge.clock")
                            .padding(.horizontal, 20)

                        if appointmentsForDate.isEmpty {
                            EmptyStateView(
                                icon: "calendar.badge.checkmark",
                                title: "No Appointments",
                                message: "Your schedule is clear for this day."
                            )
                            .padding(.top, 20)
                        } else {
                            ForEach(Array(appointmentsForDate.enumerated()), id: \.element.id) { index, appt in
                                Button {
                                    selectedAppointment = appt
                                } label: {
                                    scheduleRow(appt)
                                }
                                .buttonStyle(.plain)
                                .padding(.horizontal, 20)
                                .animateOnAppear(delay: 0.1 + Double(index) * 0.05)
                            }
                        }
                    }
                    .animateOnAppear(delay: 0.1)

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
            .navigationTitle("Schedule")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSlotManagement = true
                    } label: {
                        Image(systemName: "clock.badge.fill")
                            .font(.title3)
                            .foregroundStyle(accentColor.gradient)
                    }
                    .accessibilityLabel("Manage time slots")
                }
            }
            .sheet(isPresented: $showSlotManagement) {
                DoctorSlotManagementView()
            }
            .sheet(item: $selectedAppointment) { appt in
                DoctorAppointmentDetailSheet(appointment: appt)
            }
    }

    @ViewBuilder
    private func scheduleRow(_ appointment: HMSAppointment) -> some View {
        let patient = dataStore.patient(for: appointment.patientId)

        HStack(spacing: 14) {
            VStack(spacing: 2) {
                Text(appointment.scheduledAt.timeString)
                    .font(.caption.bold().monospacedDigit())
                Text(appointment.durationMinutes != nil ? "\(appointment.durationMinutes!)m" : "30m")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 50)

            Rectangle()
                .fill(accentColor.gradient)
                .frame(width: 3)
                .clipShape(Capsule())

            VStack(alignment: .leading, spacing: 4) {
                Text(patient?.fullName ?? "Patient")
                    .font(.headline)
                if let reason = appointment.reasonText {
                    Text(reason)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(14)
        .glassCard()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(appointment.scheduledAt.timeString), \(patient?.fullName ?? "Patient")\(appointment.reasonText.map { ", \($0)" } ?? ""), status: \(appointment.status.displayName)")
    }
}

#Preview {
    DoctorScheduleView()
        .environmentObject(HMSDataStore())
}
