//
//  PatientAppointmentsView.swift
//  HMS
//
//  Hospital Management System — Patient Appointments Tab
//  Integrated calendar with month display + clickable appointment cards
//

import SwiftUI

struct PatientAppointmentsView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService

    @State private var selectedFilter: AppointmentStatus? = nil
    @State private var showBooking = false
    @State private var showCalendar = true
    @State private var selectedDate: Date = Date()
    @State private var selectedAppointment: HMSAppointment?
    @State private var loadErrorMessage: String?

    private let accentColor: Color = .blue
    private let calendar = Calendar.current

    private var filteredAppointments: [HMSAppointment] {
        var result = dataStore.appointments

        if let filter = selectedFilter {
            result = result.filter { $0.status == filter }
        }

        if showCalendar {
            result = result.filter { calendar.isDate($0.scheduledDate, inSameDayAs: selectedDate) }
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

                    // MARK: - Calendar Section
                    if showCalendar {
                        calendarSection
                            .animateOnAppear(delay: 0)
                    }

                    // MARK: - Filter Pills
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            filterPill(label: "All", filter: nil)
                            filterPill(label: "Upcoming", filter: .confirmed)
                            filterPill(label: "Pending", filter: .pending)
                            filterPill(label: "Completed", filter: .completed)
                            filterPill(label: "Cancelled", filter: .cancelled)
                        }
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.05)

                    // MARK: - Appointment List
                    if filteredAppointments.isEmpty {
                        EmptyStateView(
                            icon: "calendar.badge.exclamationmark",
                            title: showCalendar ? "No Appointments on \(selectedDate.formatted(.dateTime.month().day()))" : "No Appointments",
                            message: "You don't have any \(selectedFilter?.displayName.lowercased() ?? "") appointments\(showCalendar ? " for this date" : " yet").",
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
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        withAnimation(.spring(response: 0.3)) {
                            showCalendar.toggle()
                        }
                    } label: {
                        Image(systemName: showCalendar ? "calendar.circle.fill" : "calendar.circle")
                            .font(.title3)
                            .foregroundStyle(accentColor.gradient)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showBooking = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                            .foregroundStyle(accentColor.gradient)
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

    // MARK: - Calendar Section (Multi-week with month display)

    private var calendarSection: some View {
        VStack(spacing: 12) {
            // Month + Year header
            HStack {
                Text(selectedDate.formatted(.dateTime.month(.wide).year()))
                    .font(.title3.bold())

                Spacer()

                HStack(spacing: 16) {
                    Button {
                        withAnimation(.spring(response: 0.3)) {
                            selectedDate = calendar.date(byAdding: .weekOfYear, value: -1, to: selectedDate) ?? selectedDate
                        }
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.caption.bold())
                            .foregroundStyle(accentColor)
                    }

                    Button {
                        withAnimation(.spring(response: 0.3)) {
                            selectedDate = Date()
                        }
                    } label: {
                        Text("Today")
                            .font(.caption.bold())
                            .foregroundStyle(accentColor)
                    }

                    Button {
                        withAnimation(.spring(response: 0.3)) {
                            selectedDate = calendar.date(byAdding: .weekOfYear, value: 1, to: selectedDate) ?? selectedDate
                        }
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.caption.bold())
                            .foregroundStyle(accentColor)
                    }
                }
            }
            .padding(.horizontal, 20)

            // Multi-week calendar (4 weeks)
            ExtendedCalendarView(
                selectedDate: $selectedDate,
                appointments: dataStore.appointments,
                accentColor: accentColor
            )
        }
    }

    // MARK: - Filter Pill

    @ViewBuilder
    private func filterPill(label: String, filter: AppointmentStatus?) -> some View {
        Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                selectedFilter = filter
            }
        } label: {
            Text(label)
                .font(.caption.bold())
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .foregroundStyle(selectedFilter == filter ? .white : .primary)
                .background {
                    if selectedFilter == filter {
                        Capsule().glassEffect(.clear.tint(accentColor), in: .capsule)
                    } else {
                        Capsule().glassEffect(in: .capsule)
                    }
                }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Appointment Row (Clickable)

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
              let patientId = auth.currentUserId else {
            return
        }

        do {
            try await dataStore.refreshPatientBookingData(accessToken: accessToken, patientId: patientId)
            loadErrorMessage = nil
        } catch {
            loadErrorMessage = "Could not refresh appointments right now."
        }
    }
}

// MARK: - Extended Calendar View (4 weeks)

struct ExtendedCalendarView: View {
    @Binding var selectedDate: Date
    let appointments: [HMSAppointment]
    var accentColor: Color = .blue

    private let calendar = Calendar.current
    private let dayLabels = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

    private var weeks: [[Date]] {
        var allWeeks: [[Date]] = []
        for weekOffset in -1...2 {
            if let weekStart = getMonday(for: selectedDate, weekOffset: weekOffset) {
                let week = (0..<7).compactMap {
                    calendar.date(byAdding: .day, value: $0, to: weekStart)
                }
                allWeeks.append(week)
            }
        }
        return allWeeks
    }

    var body: some View {
        VStack(spacing: 8) {
            // Day labels
            HStack(spacing: 0) {
                ForEach(dayLabels, id: \.self) { day in
                    Text(day)
                        .font(.caption2.bold())
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 16)

            // Week rows
            ForEach(weeks, id: \.self) { week in
                HStack(spacing: 0) {
                    ForEach(week, id: \.self) { date in
                        dayCell(date)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
        .padding(.vertical, 8)
        .glassCard()
        .padding(.horizontal, 20)
    }

    @ViewBuilder
    private func dayCell(_ date: Date) -> some View {
        let isSelected = calendar.isDate(date, inSameDayAs: selectedDate)
        let isToday = calendar.isDateInToday(date)
        let hasAppts = appointments.contains { calendar.isDate($0.scheduledDate, inSameDayAs: date) }
        let isCurrentMonth = calendar.component(.month, from: date) == calendar.component(.month, from: selectedDate)

        Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                selectedDate = date
            }
        } label: {
            VStack(spacing: 4) {
                Text("\(calendar.component(.day, from: date))")
                    .font(.subheadline)
                    .fontWeight(isToday ? .bold : .regular)
                    .foregroundStyle(
                        isSelected ? Color.white :
                        isToday ? accentColor :
                        isCurrentMonth ? Color.primary : Color.secondary.opacity(0.5)
                    )
                    .frame(width: 36, height: 36)
                    .background {
                        if isSelected {
                            Circle()
                                .glassEffect(.clear.tint(accentColor), in: .circle)
                        } else if isToday {
                            Circle()
                                .stroke(accentColor, lineWidth: 1.5)
                        }
                    }

                // Appointment indicator dot
                Circle()
                    .fill(hasAppts ? accentColor : Color.clear)
                    .frame(width: 5, height: 5)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    private func getMonday(for date: Date, weekOffset: Int) -> Date? {
        guard let targetWeek = calendar.date(byAdding: .weekOfYear, value: weekOffset, to: date) else { return nil }
        let weekday = calendar.component(.weekday, from: targetWeek)
        let daysFromMonday = (weekday == 1) ? -6 : -(weekday - 2)
        return calendar.date(byAdding: .day, value: daysFromMonday, to: targetWeek)
    }
}

#Preview {
    PatientAppointmentsView()
        .environmentObject(HMSDataStore())
}
