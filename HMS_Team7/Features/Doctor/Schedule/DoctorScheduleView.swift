//
//  DoctorScheduleView.swift
//  HMS
//
//  Hospital Management System — Doctor Schedule Tab
//

import SwiftUI

struct DoctorScheduleView: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var dataStore: HMSDataStore

    @State private var selectedDate = Date()
    @State private var showSlotManagement = false
    @State private var selectedAppointment: HMSAppointment?
    @State private var loadErrorMessage: String?

    private let accentColor: Color = .teal

    private var appointmentsForDate: [HMSAppointment] {
        guard let doctorId = auth.currentUserId else { return [] }
        return dataStore.appointmentsForDoctor(doctorId).filter {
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

                        if let loadErrorMessage {
                            Text(loadErrorMessage)
                                .font(.footnote)
                                .foregroundStyle(.red)
                                .padding(.horizontal, 20)
                        }

                        if dataStore.isSyncingAppointments && appointmentsForDate.isEmpty {
                            ProgressView("Loading schedule...")
                                .padding(.horizontal, 20)
                        } else if appointmentsForDate.isEmpty {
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
                    .environmentObject(auth)
                    .environmentObject(dataStore)
            }
            .task(id: auth.currentUserId) {
                await refreshLoop()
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
                Text("Consultation: \(consultationType(for: appointment) ?? "General")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let reason = appointment.reasonText,
                   consultationType(for: appointment) != reason {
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
        .accessibilityLabel("\(appointment.scheduledAt.timeString), \(patient?.fullName ?? "Patient"), consultation type: \(consultationType(for: appointment) ?? "General"), status: \(appointment.status.displayName)")
    }

    private func consultationType(for appointment: HMSAppointment) -> String? {
        let trimmed = appointment.reasonText?.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed?.isEmpty == false ? trimmed : nil
    }

    private func refreshLoop() async {
        while !Task.isCancelled {
            await refreshAppointments()
            try? await Task.sleep(for: .seconds(20))
        }
    }

    private func refreshAppointments() async {
        guard let accessToken = auth.currentAccessToken,
              let doctorId = auth.currentUserId else {
            loadErrorMessage = "Sign in again to load appointments."
            return
        }

        do {
            try await dataStore.refreshDoctorAppointmentsData(
                accessToken: accessToken,
                doctorId: doctorId
            )
            loadErrorMessage = nil
        } catch {
            loadErrorMessage = error.localizedDescription
        }
    }
}

#Preview {
    DoctorScheduleView()
        .environmentObject(HMSDataStore())
}
