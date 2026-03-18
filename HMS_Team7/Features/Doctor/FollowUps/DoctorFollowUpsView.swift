//
//  DoctorFollowUpsView.swift
//  HMS
//
//  Hospital Management System — Doctor Follow-Up Management
//

import SwiftUI

struct DoctorFollowUpsView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var reminderService: ReminderService

    @State private var selectedAppointment: HMSAppointment?
    @State private var showScheduleFollowUp = false
    @State private var showPatientRecords = false
    @State private var reminderSentFor: UUID?
    @State private var showReminderBanner = false
    @State private var showResolveConfirmation = false
    @State private var appointmentToResolve: HMSAppointment?

    private let accentColor: Color = .teal

    private var followUpAppointments: [HMSAppointment] {
        dataStore.appointments
            .filter { $0.status == .followUpPending }
            .sorted { $0.scheduledDate > $1.scheduledDate }
    }

    private var completedWithFollowUp: [HMSAppointment] {
        dataStore.appointments
            .filter { $0.status == .completed && $0.followUpReason != nil }
            .sorted { $0.scheduledDate > $1.scheduledDate }
    }

    var embedded: Bool = false

    var body: some View {
        if embedded { innerContent } else { NavigationStack { innerContent } }
    }

    @ViewBuilder
    private var innerContent: some View {
            ZStack(alignment: .top) {
                ScrollView {
                    VStack(spacing: 24) {
                        // MARK: - Stats Bar
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                DashboardStatPill(
                                    icon: "exclamationmark.circle.fill",
                                    label: "Pending",
                                    value: "\(followUpAppointments.count)",
                                    color: .purple
                                )
                                DashboardStatPill(
                                    icon: "checkmark.circle.fill",
                                    label: "Resolved",
                                    value: "\(completedWithFollowUp.count)",
                                    color: .green
                                )
                                DashboardStatPill(
                                    icon: "calendar.badge.clock",
                                    label: "This Week",
                                    value: "\(thisWeekFollowUps.count)",
                                    color: .orange
                                )
                            }
                            .padding(.horizontal, 20)
                        }
                        .animateOnAppear(delay: 0)

                        // MARK: - Active Follow-Ups
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader(title: "Pending Follow-Ups", icon: "arrow.uturn.backward.circle.fill")
                                .padding(.horizontal, 20)

                            if followUpAppointments.isEmpty {
                                EmptyStateView(
                                    icon: "checkmark.circle.fill",
                                    title: "All Clear",
                                    message: "No pending follow-up appointments at this time."
                                )
                            } else {
                                ForEach(Array(followUpAppointments.enumerated()), id: \.element.id) { index, appointment in
                                    followUpCard(appointment, isPending: true)
                                        .animateOnAppear(delay: 0.05 + Double(index) * 0.05)
                                }
                            }
                        }
                        .animateOnAppear(delay: 0.05)

                        // MARK: - Completed with Follow-Up Notes
                        if !completedWithFollowUp.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                SectionHeader(title: "Follow-Up History", icon: "clock.arrow.circlepath")
                                    .padding(.horizontal, 20)

                                ForEach(Array(completedWithFollowUp.prefix(5).enumerated()), id: \.element.id) { index, appointment in
                                    followUpCard(appointment, isPending: false)
                                        .animateOnAppear(delay: 0.15 + Double(index) * 0.05)
                                }
                            }
                        }

                        Spacer(minLength: 40)
                    }
                    .padding(.top, 10)
                }

                // MARK: - Reminder Sent Banner
                if showReminderBanner {
                    HStack(spacing: 10) {
                        Image(systemName: "bell.badge.fill")
                            .foregroundStyle(.white)
                        Text("Follow-up reminder sent successfully")
                            .font(.subheadline.bold())
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                    .background(.purple.gradient, in: .rect(cornerRadius: 14))
                    .padding(.horizontal, 20)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(10)
                }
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
            .navigationTitle("Follow-Ups")
            .sheet(isPresented: $showScheduleFollowUp) {
                if let appointment = selectedAppointment {
                    ScheduleFollowUpSheet(originalAppointment: appointment)
                }
            }
            .sheet(isPresented: $showPatientRecords) {
                if let appointment = selectedAppointment {
                    FollowUpPatientRecordsSheet(patientId: appointment.patientId)
                }
            }
            .confirmationDialog(
                "Mark Follow-Up as Resolved",
                isPresented: $showResolveConfirmation,
                titleVisibility: .visible
            ) {
                Button("Resolve & Complete") {
                    if let apt = appointmentToResolve {
                        resolveFollowUp(apt)
                    }
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("This will mark the follow-up as completed. The appointment will be moved to follow-up history.")
            }
    }

    // MARK: - Computed

    private var thisWeekFollowUps: [HMSAppointment] {
        let calendar = Calendar.current
        let startOfWeek = calendar.dateInterval(of: .weekOfYear, for: Date())?.start ?? Date()
        let endOfWeek = calendar.date(byAdding: .day, value: 7, to: startOfWeek) ?? Date()
        return followUpAppointments.filter { $0.scheduledDate >= startOfWeek && $0.scheduledDate <= endOfWeek }
    }

    // MARK: - Actions

    private func sendReminder(for appointment: HMSAppointment) {
        let patient = dataStore.patient(for: appointment.patientId)
        let patientName = patient?.fullName ?? "Patient"

        Task {
            await reminderService.scheduleFollowUpReminder(
                patientId: appointment.patientId,
                appointmentId: appointment.id,
                title: "Follow-Up Reminder",
                body: "\(patientName), your doctor has requested a follow-up visit.\(appointment.followUpReason.map { " Reason: \($0)" } ?? "")"
            )

            reminderSentFor = appointment.id
            withAnimation(.spring(response: 0.4)) {
                showReminderBanner = true
            }

            try? await Task.sleep(for: .seconds(3))
            withAnimation(.spring(response: 0.4)) {
                showReminderBanner = false
            }
        }
    }

    private func resolveFollowUp(_ appointment: HMSAppointment) {
        if let index = dataStore.appointments.firstIndex(where: { $0.id == appointment.id }) {
            withAnimation(.spring(response: 0.4)) {
                dataStore.appointments[index].status = .completed
            }
        }
    }

    // MARK: - Follow-Up Card

    @ViewBuilder
    private func followUpCard(_ appointment: HMSAppointment, isPending: Bool) -> some View {
        let patient = dataStore.patient(for: appointment.patientId)
        let dept = dataStore.department(for: appointment.departmentId)
        let daysSince = Calendar.current.dateComponents([.day], from: appointment.scheduledDate, to: Date()).day ?? 0

        VStack(spacing: 0) {
            HStack(spacing: 14) {
                ProfileAvatarView(
                    initials: patient?.initials ?? "?",
                    size: 48,
                    color: isPending ? .purple : .gray
                )

                VStack(alignment: .leading, spacing: 4) {
                    Text(patient?.fullName ?? "Patient")
                        .font(.headline)
                    if let dept {
                        Text(dept.name)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 4) {
                        Image(systemName: "clock")
                            .font(.caption2)
                            .accessibilityHidden(true)
                        Text(appointment.scheduledDate.mediumDateString)
                            .font(.caption)
                    }
                    .foregroundStyle(.secondary)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 4) {
                    if isPending {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.purple.gradient)
                            .accessibilityHidden(true)
                        if daysSince > 0 {
                            Text("\(daysSince)d ago")
                                .font(.caption2.bold())
                                .foregroundStyle(daysSince > 7 ? .red : .orange)
                        }
                    } else {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.green.gradient)
                            .accessibilityHidden(true)
                    }
                }
            }
            .padding(16)

            if let reason = appointment.followUpReason {
                Divider()
                HStack(spacing: 8) {
                    Image(systemName: "text.quote")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(reason)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }

            // Reminder sent indicator
            if isPending && reminderSentFor == appointment.id {
                Divider()
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                    Text("Reminder sent")
                        .font(.caption.bold())
                        .foregroundStyle(.green)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }

            if isPending {
                Divider()
                // Primary actions
                HStack(spacing: 12) {
                    Button {
                        sendReminder(for: appointment)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "bell.fill")
                            Text("Remind")
                        }
                        .font(.caption.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                    }
                    .buttonStyle(.bordered)
                    .tint(.purple)

                    Button {
                        selectedAppointment = appointment
                        showPatientRecords = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "doc.text.fill")
                            Text("Records")
                        }
                        .font(.caption.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                    }
                    .buttonStyle(.bordered)
                    .tint(.teal)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)

                // Secondary actions
                HStack(spacing: 12) {
                    Button {
                        selectedAppointment = appointment
                        showScheduleFollowUp = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "calendar.badge.plus")
                            Text("Schedule")
                        }
                        .font(.caption.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                    }
                    .buttonStyle(.bordered)
                    .tint(.blue)

                    Button {
                        appointmentToResolve = appointment
                        showResolveConfirmation = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark.circle.fill")
                            Text("Resolve")
                        }
                        .font(.caption.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                    }
                    .buttonStyle(.bordered)
                    .tint(.green)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
        }
        .glassCard()
        .padding(.horizontal, 20)
    }
}

// MARK: - Schedule Follow-Up Sheet

struct ScheduleFollowUpSheet: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @Environment(\.dismiss) private var dismiss

    let originalAppointment: HMSAppointment

    @State private var selectedDate = Date()
    @State private var selectedTimeSlot = "10:00 AM"
    @State private var additionalNotes = ""
    @State private var isSaved = false

    private let timeSlots = [
        "9:00 AM", "9:30 AM", "10:00 AM", "10:30 AM",
        "11:00 AM", "11:30 AM", "12:00 PM", "2:00 PM",
        "2:30 PM", "3:00 PM", "3:30 PM", "4:00 PM", "4:30 PM"
    ]

    private let accentColor: Color = .teal

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    if isSaved {
                        // Success state
                        VStack(spacing: 16) {
                            Image(systemName: "calendar.badge.checkmark")
                                .font(.system(size: 56))
                                .foregroundStyle(.green.gradient)
                                .symbolEffect(.bounce, value: isSaved)
                            Text("Follow-Up Scheduled")
                                .font(.title2.bold())
                            Text("A new appointment has been created and linked to the original visit.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(30)
                        .glassCard()
                        .padding(.horizontal, 20)
                        .animateOnAppear(delay: 0)
                    } else {
                        // Original appointment info
                        let patient = dataStore.patient(for: originalAppointment.patientId)
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader(title: "Original Visit", icon: "calendar")
                                .padding(.horizontal, 20)
                            HStack(spacing: 14) {
                                ProfileAvatarView(
                                    initials: patient?.initials ?? "?",
                                    size: 48,
                                    color: .blue
                                )
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(patient?.fullName ?? "Patient")
                                        .font(.headline)
                                    Text(originalAppointment.scheduledDate.mediumDateString)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    if let reason = originalAppointment.followUpReason {
                                        Text("Reason: \(reason)")
                                            .font(.caption)
                                            .foregroundStyle(.purple)
                                    }
                                }
                                Spacer()
                            }
                            .padding(16)
                            .glassCard()
                            .padding(.horizontal, 20)
                        }
                        .animateOnAppear(delay: 0)

                        // Date picker
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader(title: "Follow-Up Date", icon: "calendar.badge.plus")
                                .padding(.horizontal, 20)
                            DatePicker(
                                "Date",
                                selection: $selectedDate,
                                in: Date()...,
                                displayedComponents: .date
                            )
                            .datePickerStyle(.graphical)
                            .tint(accentColor)
                            .padding(16)
                            .glassCard()
                            .padding(.horizontal, 20)
                        }
                        .animateOnAppear(delay: 0.1)

                        // Time slot
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader(title: "Time Slot", icon: "clock.fill")
                                .padding(.horizontal, 20)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(timeSlots, id: \.self) { slot in
                                        Button {
                                            withAnimation(.spring(response: 0.3)) {
                                                selectedTimeSlot = slot
                                            }
                                        } label: {
                                            Text(slot)
                                                .font(.caption.bold())
                                                .padding(.horizontal, 14)
                                                .padding(.vertical, 10)
                                                .foregroundStyle(selectedTimeSlot == slot ? .white : .primary)
                                                .background {
                                                    if selectedTimeSlot == slot {
                                                        Capsule().glassEffect(.clear.tint(accentColor), in: .capsule)
                                                    } else {
                                                        Capsule().glassEffect(in: .capsule)
                                                    }
                                                }
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal, 20)
                            }
                        }
                        .animateOnAppear(delay: 0.15)

                        // Notes
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader(title: "Additional Notes", icon: "text.quote")
                                .padding(.horizontal, 20)

                            TextEditor(text: $additionalNotes)
                                .frame(minHeight: 80)
                                .padding(12)
                                .scrollContentBackground(.hidden)
                                .glassCard()
                                .padding(.horizontal, 20)
                        }
                        .animateOnAppear(delay: 0.2)

                        // Schedule button
                        Button {
                            scheduleFollowUp()
                        } label: {
                            HStack {
                                Image(systemName: "calendar.badge.plus")
                                Text("Schedule Follow-Up")
                                    .font(.headline.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .controlSize(.large)
                        .buttonStyle(.glassProminent)
                        .tint(Color.purple.gradient)
                        .padding(.horizontal, 20)
                        .animateOnAppear(delay: 0.25)
                    }

                    Spacer(minLength: 40)
                }
                .padding(.top, 10)
            }
            .background {
                RadialGradient(
                    colors: [Color.purple.opacity(0.12), Color(.systemGroupedBackground)],
                    center: .top,
                    startRadius: 10,
                    endRadius: 1000
                )
                .ignoresSafeArea()
            }
            .navigationTitle("Schedule Follow-Up")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(isSaved ? "Done" : "Cancel") { dismiss() }
                        .foregroundStyle(isSaved ? .blue : .red)
                }
            }
        }
    }

    private func scheduleFollowUp() {
        let newAppointment = HMSAppointment(
            id: UUID(),
            patientId: originalAppointment.patientId,
            doctorId: originalAppointment.doctorId,
            departmentId: originalAppointment.departmentId,
            scheduledDate: selectedDate,
            timeSlot: selectedTimeSlot,
            status: .confirmed,
            declineReason: nil,
            followUpReason: additionalNotes.isEmpty ? "Follow-up: \(originalAppointment.followUpReason ?? "Scheduled follow-up")" : additionalNotes,
            parentAppointmentId: originalAppointment.id,
            isFollowUp: true,
            createdAt: Date(),
            updatedAt: Date()
        )

        withAnimation(.spring(response: 0.4)) {
            dataStore.appointments.append(newAppointment)

            // Mark original as completed since follow-up is now scheduled
            if let index = dataStore.appointments.firstIndex(where: { $0.id == originalAppointment.id }) {
                dataStore.appointments[index].status = .completed
            }

            isSaved = true
        }
    }
}

// MARK: - Patient Records Sheet (Follow-Up Context)

struct FollowUpPatientRecordsSheet: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @Environment(\.dismiss) private var dismiss

    let patientId: UUID

    private let accentColor: Color = .teal

    private var patient: HMSPatient? { dataStore.patient(for: patientId) }

    private var patientPrescriptions: [HMSPrescription] {
        dataStore.prescriptionsForPatient(patientId)
            .sorted { $0.createdAt > $1.createdAt }
    }

    private var patientLabTests: [HMSLabTest] {
        dataStore.labTestsForPatient(patientId)
            .filter { $0.sendToDoctor }
            .sorted { $0.scheduledDate > $1.scheduledDate }
    }

    private var patientAppointments: [HMSAppointment] {
        dataStore.appointmentsForPatient(patientId)
            .sorted { $0.scheduledDate > $1.scheduledDate }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    patientHeaderSection
                    recentPrescriptionsSection
                    recentLabTestsSection
                    visitHistorySection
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
            .navigationTitle("Patient Records")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    // MARK: - Extracted Sub-Views

    private var patientHeaderSection: some View {
        HStack(spacing: 14) {
            ProfileAvatarView(
                initials: patient?.initials ?? "?",
                size: 56,
                color: .blue
            )
            VStack(alignment: .leading, spacing: 4) {
                Text(patient?.fullName ?? "Patient")
                    .font(.title3.bold())
                Text("\(patient?.age ?? 0)y • \(patient?.gender ?? "—") • \(patient?.bloodType ?? "—")")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(16)
        .glassCard()
        .padding(.horizontal, 20)
        .animateOnAppear(delay: 0)
    }

    private var recentPrescriptionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Recent Prescriptions", icon: "doc.text.fill")
                .padding(.horizontal, 20)

            if patientPrescriptions.isEmpty {
                Text("No prescriptions on file")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 20)
            } else {
                ForEach(patientPrescriptions.prefix(3)) { rx in
                    HStack(spacing: 12) {
                        Image(systemName: "doc.text.fill")
                            .foregroundStyle(rx.status == .active ? accentColor.gradient : Color.gray.gradient)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Prescription v\(rx.version)")
                                .font(.subheadline.bold())
                            Text(rx.createdAt.mediumDateString)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(rx.status.rawValue.capitalized)
                            .font(.caption2.bold())
                            .foregroundStyle(rx.status == .active ? .green : .red)
                    }
                    .padding(12)
                    .glassCard()
                    .padding(.horizontal, 20)
                }
            }
        }
        .animateOnAppear(delay: 0.1)
    }

    private var recentLabTestsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Recent Lab Tests", icon: "flask.fill")
                .padding(.horizontal, 20)

            if patientLabTests.isEmpty {
                Text("No lab tests on file")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 20)
            } else {
                ForEach(patientLabTests.prefix(3)) { test in
                    HStack(spacing: 12) {
                        Image(systemName: "flask.fill")
                            .foregroundStyle(Color.purple.gradient)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(test.testName)
                                .font(.subheadline.bold())
                            Text(test.scheduledDate.mediumDateString)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(test.status.rawValue.replacingOccurrences(of: "_", with: " ").capitalized)
                            .font(.caption2.bold())
                            .foregroundStyle(.secondary)
                    }
                    .padding(12)
                    .glassCard()
                    .padding(.horizontal, 20)
                }
            }
        }
        .animateOnAppear(delay: 0.15)
    }

    private var visitHistorySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Visit History", icon: "calendar")
                .padding(.horizontal, 20)

            ForEach(patientAppointments.prefix(5)) { apt in
                HStack(spacing: 12) {
                    Image(systemName: apt.status.icon)
                        .foregroundStyle(apt.status == .completed ? Color.green.gradient : Color.blue.gradient)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        let dept = dataStore.department(for: apt.departmentId)
                        Text(dept?.name ?? "Department")
                            .font(.subheadline.bold())
                        Text("\(apt.scheduledDate.mediumDateString) • \(apt.timeSlot)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(apt.status.displayName)
                        .font(.caption2.bold())
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .glassCard()
                .padding(.horizontal, 20)
            }
        }
        .animateOnAppear(delay: 0.2)
    }
}

#Preview {
    DoctorFollowUpsView()
        .environmentObject(HMSDataStore())
        .environmentObject(AuthService())
        .environmentObject(ReminderService(database: MockDatabaseService()))
}
