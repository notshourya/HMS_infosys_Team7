//
//  PatientDashboardView.swift
//  HMS
//
//  Hospital Management System — Patient Dashboard
//  Profile bottom-sheet, no reminders, clickable cards, expandable widgets
//

import SwiftUI

struct PatientDashboardView: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var reminderService: ReminderService

    @State private var showProfileSheet = false
    @State private var selectedAppointment: HMSAppointment?
    @State private var expandedHealthOverview = false
    @State private var expandedAdherence = false

    private let accentColor: Color = .blue
    private var todaysConfirmedAppointments: [HMSAppointment] {
        dataStore.todayAppointments
            .filter { $0.status == .confirmed }
            .sorted { $0.scheduledDate < $1.scheduledDate }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    // MARK: - Greeting Header
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Good \(greetingPeriod),")
                            .font(.title2)
                            .foregroundStyle(.secondary)

                        Text(auth.currentUserName)
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
                    .animateOnAppear(delay: 0)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Good \(greetingPeriod), \(auth.currentUserName)")

                    // MARK: - Quick Stats
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            DashboardStatPill(
                                icon: "stethoscope",
                                label: "Appointments",
                                value: "\(dataStore.upcomingAppointments.count)",
                                color: .blue
                            )
                            DashboardStatPill(
                                icon: "pills.fill",
                                label: "Medications",
                                value: "\(dataStore.medicationReminders.count)",
                                color: .green
                            )
                            DashboardStatPill(
                                icon: "heart.fill",
                                label: "Vitals",
                                value: "Normal",
                                color: .pink
                            )
                            DashboardStatPill(
                                icon: "testtube.2",
                                label: "Lab Results",
                                value: "2 new",
                                color: .purple
                            )
                        }
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.1)

                    // MARK: - Today's Appointments (Clickable)
                    if !todaysConfirmedAppointments.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader(title: "Today's Appointments", icon: "calendar")
                                .padding(.horizontal, 20)

                            ForEach(todaysConfirmedAppointments) { appointment in
                                Button {
                                    selectedAppointment = appointment
                                } label: {
                                    appointmentCard(appointment)
                                }
                                .buttonStyle(.plain)
                                .padding(.horizontal, 20)
                            }
                        }
                        .animateOnAppear(delay: 0.2)
                    }

                    // MARK: - Medication Adherence Widget (Expandable)
                    adherenceWidget
                        .padding(.horizontal, 20)
                        .animateOnAppear(delay: 0.3)

                    // MARK: - Health Overview Card (Expandable)
                    healthOverviewCard
                        .padding(.horizontal, 20)
                        .animateOnAppear(delay: 0.35)

                    // MARK: - Quick Actions
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: "Quick Actions", icon: "bolt.fill")
                            .padding(.horizontal, 20)

                        LazyVGrid(columns: [
                            GridItem(.flexible(), spacing: 12),
                            GridItem(.flexible(), spacing: 12)
                        ], spacing: 12) {
                            quickAction(icon: "plus.circle.fill", title: "Book Appointment", color: .blue)
                            quickAction(icon: "doc.text.fill", title: "Medical Records", color: .teal)
                            quickAction(icon: "pill.fill", title: "Prescriptions", color: .green)
                            quickAction(icon: "testtube.2", title: "Lab Results", color: .purple)
                        }
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.45)

                    Spacer(minLength: 40)
                }
            }
            .background {
                RadialGradient(colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)], center: .top, startRadius: 10, endRadius: 1000)
                    .ignoresSafeArea()
            }
            .navigationTitle("Dashboard")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showProfileSheet = true
                    } label: {
                        ProfileAvatarView(initials: String(auth.currentUserName.prefix(2)).uppercased(), size: 32)
                    }
                }
            }
            .sheet(isPresented: $showProfileSheet) {
                PatientProfileSheet()
            }
            .sheet(item: $selectedAppointment) { appointment in
                AppointmentDetailSheet(appointment: appointment)
            }
        }
    }

    // MARK: - Subviews

    @ViewBuilder
    private func appointmentCard(_ appointment: HMSAppointment) -> some View {
        HStack(spacing: 14) {
            Circle()
                .fill(accentColor.gradient)
                .frame(width: 44, height: 44)
                .overlay {
                    Image(systemName: "stethoscope")
                        .font(.title3)
                        .foregroundStyle(.white)
                        .accessibilityHidden(true)
                }

            VStack(alignment: .leading, spacing: 4) {
                Text(dataStore.doctor(for: appointment.doctorId)?.fullName ?? "Doctor")
                    .font(.headline)
                    .foregroundStyle(.primary)
                Text(appointment.scheduledAt.timeString)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Text(appointment.status.displayName)
                .font(.caption.bold())
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background {
                    Capsule()
                        .glassEffect(in: .capsule)
                }

            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(16)
        .glassCard()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Appointment with \(dataStore.doctor(for: appointment.doctorId)?.fullName ?? "Doctor") at \(appointment.scheduledAt.timeString). Status: \(appointment.status.displayName)")
    }

    // MARK: - Expandable Adherence Widget

    private var adherenceWidget: some View {
        let adherence = reminderService.overallAdherencePercentage()
        let color: Color = adherence >= 80 ? .green : adherence >= 50 ? .orange : .red

        return VStack(spacing: 0) {
            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                    expandedAdherence.toggle()
                }
            } label: {
                HStack(spacing: 16) {
                    ZStack {
                        Circle()
                            .stroke(Color.gray.opacity(0.2), lineWidth: 6)
                        Circle()
                            .trim(from: 0, to: adherence / 100)
                            .stroke(color.gradient, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Text("\(Int(adherence))%")
                            .font(.caption.bold().monospacedDigit())
                    }
                    .frame(width: 50, height: 50)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Medication Adherence")
                            .font(.headline)
                            .foregroundStyle(.primary)
                        Text(adherence >= 80 ? "Great job staying on track!" : adherence >= 50 ? "Room for improvement" : "Needs attention")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Image(systemName: expandedAdherence ? "chevron.up" : "chevron.down")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)

            if expandedAdherence {
                Divider()
                    .padding(.vertical, 12)

                VStack(spacing: 12) {
                    let taken = reminderService.adherenceRecords.filter { $0.status == .taken }.count
                    let missed = reminderService.adherenceRecords.filter { $0.status == .missed }.count

                    HStack(spacing: 16) {
                        adherenceStatPill(icon: "checkmark.circle.fill", label: "Taken", value: "\(taken)", color: .green)
                        adherenceStatPill(icon: "xmark.circle.fill", label: "Missed", value: "\(missed)", color: .red)
                        adherenceStatPill(icon: "circle", label: "Total", value: "\(max(taken + missed, 1))", color: .secondary)
                    }

                    Text(adherenceMessage(adherence))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(16)
        .glassCard()
        .accessibilityElement(children: .combine)
        .accessibleStat(label: "Medication Adherence", value: "\(Int(adherence)) percent")
    }

    @ViewBuilder
    private func adherenceStatPill(icon: String, label: String, value: String, color: Color) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.caption2)
                    .foregroundStyle(color)
                Text(value)
                    .font(.subheadline.bold().monospacedDigit())
            }
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Expandable Health Overview Card

    private var healthOverviewCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                    expandedHealthOverview.toggle()
                }
            } label: {
                HStack {
                    Image(systemName: "heart.fill")
                        .foregroundStyle(.pink.gradient)
                    Text("Health Overview")
                        .font(.headline.bold())
                        .foregroundStyle(.primary)
                    Spacer()
                    Text("Today")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Image(systemName: expandedHealthOverview ? "chevron.up" : "chevron.down")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)

            HStack(spacing: 20) {
                healthMetric(icon: "heart.fill", label: "Heart Rate", value: "72", unit: "bpm", color: .pink)
                healthMetric(icon: "lungs.fill", label: "SpO2", value: "98", unit: "%", color: .cyan)
                healthMetric(icon: "figure.walk", label: "Steps", value: "4,521", unit: "steps", color: .green)
            }

            if expandedHealthOverview {
                Divider()

                VStack(spacing: 12) {
                    HStack(spacing: 20) {
                        healthMetric(icon: "drop.fill", label: "Blood Pressure", value: "120/80", unit: "mmHg", color: .blue)
                        healthMetric(icon: "bed.double.fill", label: "Sleep", value: "7.2", unit: "hrs", color: .indigo)
                        healthMetric(icon: "wind", label: "Resp Rate", value: "16", unit: "br/min", color: .teal)
                    }

                    HStack(spacing: 8) {
                        Image(systemName: "info.circle")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text("Data from HealthKit & Apple Watch. Tap any metric for history.")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(20)
        .glassCard()
    }

    @ViewBuilder
    private func healthMetric(icon: String, label: String, value: String, unit: String, color: Color) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(color.gradient)
                .accessibilityHidden(true)
            Text(value)
                .font(.title3.bold().monospacedDigit())
                .contentTransition(.numericText())
            Text(unit)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibleStat(label: label, value: "\(value) \(unit)")
    }

    @ViewBuilder
    private func quickAction(icon: String, title: String, color: Color) -> some View {
        Button {
            HapticService.selection()
        } label: {
            VStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(color.gradient)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.caption.bold())
                    .foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            .glassCard()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isButton)
    }

    // MARK: - Helpers

    private var greetingPeriod: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 0..<12: return "Morning"
        case 12..<17: return "Afternoon"
        default: return "Evening"
        }
    }

    private func adherenceMessage(_ percentage: Double) -> String {
        switch percentage {
        case 90...: "Excellent adherence! Consistency supports better outcomes."
        case 75..<90: "Good adherence. Try to maintain a regular schedule."
        case 50..<75: "Your adherence needs improvement. Set up reminders."
        default: "Low adherence detected. Consistent intake is crucial."
        }
    }
}

// MARK: - Profile Bottom Sheet (Black, No Gradient)

struct PatientProfileSheet: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var dataStore: HMSDataStore
    @Environment(\.dismiss) private var dismiss

    @State private var showSignOutConfirmation = false
    @State private var showEmergencyShare = false
    @State private var showMedicalProfile = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    // Profile Header
                    VStack(spacing: 12) {
                        ProfileAvatarView(initials: String(auth.currentUserName.prefix(2)).uppercased(), size: 80)
                        Text(auth.currentUserName)
                            .font(.title2.bold())
                        if !auth.currentUserEmail.isEmpty {
                            Text(auth.currentUserEmail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 20)

                    // Account Section
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: "Account", icon: "person.fill")
                            .padding(.horizontal, 20)
                        settingsRow(icon: "person.text.rectangle", title: "Personal Information", color: .blue)
                        settingsRow(icon: "bell.badge.fill", title: "Notifications", color: .orange)
                        settingsRow(icon: "hand.raised.fill", title: "Privacy & Consent", color: .purple)
                    }

                    // Health Section
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: "Health", icon: "heart.fill")
                            .padding(.horizontal, 20)
                        Button { showMedicalProfile = true } label: {
                            HStack {
                                settingsRow(icon: "doc.text.fill", title: "Medical Records", color: .teal)
                                if dataStore.medicalProfile.pendingReviewItems.count > 0 {
                                    Text("\(dataStore.medicalProfile.pendingReviewItems.count)")
                                        .font(.caption2.bold())
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(.orange))
                                        .padding(.trailing, 20)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        settingsRow(icon: "heart.text.clipboard", title: "HealthKit Sync", color: .pink)
                        settingsRow(icon: "applewatch", title: "Apple Watch", color: .green)
                    }

                    // Emergency
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: "Emergency", icon: "staroflife.fill")
                            .padding(.horizontal, 20)
                        Button {
                            showEmergencyShare = true
                        } label: {
                            settingsRow(icon: "square.and.arrow.up.fill", title: "Emergency Share Card", color: .red)
                        }
                        .buttonStyle(.plain)
                    }

                    // Sign Out
                    Button(role: .destructive) {
                        showSignOutConfirmation = true
                    } label: {
                        HStack {
                            Image(systemName: "rectangle.portrait.and.arrow.right")
                            Text("Sign Out")
                                .font(.headline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glassProminent)
                    .tint(Color.red.gradient)
                    .padding(.horizontal, 20)
                    .padding(.top, 10)

                    Spacer(minLength: 40)
                }
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog("Sign out of HMS?", isPresented: $showSignOutConfirmation, titleVisibility: .visible) {
                Button("Sign Out", role: .destructive) {
                    auth.triggerSignOut()
                }
            } message: {
                Text("Your local vault data will be preserved for next login.")
            }
            .sheet(isPresented: $showEmergencyShare) {
                EmergencyShareView()
            }
            .sheet(isPresented: $showMedicalProfile) {
                MedicalProfileView()
            }
        }
    }

    @ViewBuilder
    private func settingsRow(icon: String, title: String, color: Color) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.body)
                .foregroundStyle(color.gradient)
                .frame(width: 28)
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.primary)
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .glassCard()
        .padding(.horizontal, 20)
    }
}

// MARK: - Appointment Detail Sheet

struct AppointmentDetailSheet: View {
    let appointment: HMSAppointment
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var dataStore: HMSDataStore
    @Environment(\.dismiss) private var dismiss

    @State private var showCancelConfirmation = false
    @State private var showRescheduleSheet = false
    @State private var showCancelledBanner = false
    @State private var selectedPrescription: HMSPrescription?
    @State private var isCancelling = false
    @State private var cancelErrorMessage: String?

    /// Whether this appointment can be cancelled or rescheduled
    private var canModify: Bool {
        let modifiableStatuses: [AppointmentStatus] = [.pending, .confirmed, .followUpPending]
        return modifiableStatuses.contains(appointment.status) && appointment.scheduledDate > Date()
    }

    /// Whether the appointment is already past or terminal
    private var isTerminal: Bool {
        [AppointmentStatus.completed, .cancelled, .declined, .rescheduled].contains(appointment.status)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    doctorHeaderSection
                    statusBadgeSection
                    if showCancelledBanner { cancelledBannerSection }
                    detailsSection
                    dataSharingSection
                    if showsPrescription {
                        prescriptionSection
                    }
                    actionsSection
                    Spacer(minLength: 40)
                }
            }
            .background {
                Color(.systemGroupedBackground).ignoresSafeArea()
            }
            .navigationTitle("Appointment Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog("Cancel this appointment?", isPresented: $showCancelConfirmation, titleVisibility: .visible) {
                Button("Cancel Appointment", role: .destructive) {
                    Task { await cancelAppointment() }
                }
            } message: {
                Text("This will cancel your appointment with \(dataStore.doctor(for: appointment.doctorId)?.fullName ?? "the doctor") on \(appointment.scheduledDate.mediumDateString). You can book a new appointment at any time.")
            }
            .sheet(isPresented: $showRescheduleSheet) {
                rescheduleBookingSheet
            }
            .sheet(item: $selectedPrescription) { rx in
                PatientPrescriptionDetailSheet(prescription: rx)
            }
            .alert("Unable to Cancel", isPresented: Binding(
                get: { cancelErrorMessage != nil },
                set: { if !$0 { cancelErrorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { cancelErrorMessage = nil }
            } message: {
                Text(cancelErrorMessage ?? "Please try again.")
            }
        }
    }

    // MARK: - Doctor Header

    @ViewBuilder
    private var doctorHeaderSection: some View {
        if let doctor = dataStore.doctor(for: appointment.doctorId) {
            VStack(spacing: 12) {
                ProfileAvatarView(initials: doctor.initials, size: 64, color: .teal)
                Text("Dr. \(doctor.name)")
                    .font(.title2.bold())
                Text(doctor.designation)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 10)
        }
    }

    // MARK: - Status Badge

    private var statusBadgeSection: some View {
        HStack(spacing: 8) {
            Image(systemName: appointment.status.icon)
                .font(.caption)
            Text(appointment.status.displayName)
                .font(.caption.bold())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .foregroundStyle(statusColor)
        .background {
            Capsule().fill(statusColor.opacity(0.12))
        }
    }

    // MARK: - Cancelled Banner

    private var cancelledBannerSection: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
            Text("Appointment cancelled successfully")
                .font(.subheadline.bold())
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.green.opacity(0.1))
        }
        .padding(.horizontal, 20)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    // MARK: - Details Section

    private var detailsSection: some View {
        VStack(spacing: 12) {
            detailRow(icon: "calendar", label: "Date", value: appointment.scheduledDate.mediumDateString)
            detailRow(icon: "clock", label: "Time", value: appointment.scheduledAt.timeString)
            detailRow(icon: "clock.badge", label: "Duration", value: "\(appointment.durationMinutes ?? 30) min")
            if let dept = dataStore.department(for: appointment.departmentId) {
                detailRow(icon: "building.2", label: "Department", value: dept.name)
            }
            let normalizedReasonText = appointment.reasonText?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            let shouldHideReasonForStatus =
                appointment.status == .cancelled ||
                appointment.status == .rescheduled ||
                normalizedReasonText == "reschedule request"
            if !shouldHideReasonForStatus, let reason = appointment.reasonText, !reason.isEmpty {
                detailRow(icon: "note.text", label: "Reason", value: reason)
            }
            if !shouldHideReasonForStatus, appointment.status == .cancelled, let reason = appointment.declineReason, !reason.isEmpty {
                detailRow(icon: "xmark.circle", label: "Cancel Reason", value: reason)
            }
        }
        .padding(16)
        .glassCard()
        .padding(.horizontal, 20)
    }

    // MARK: - Data Sharing (Three-Tier Consent)

    /// Whether prescriptions are relevant for this appointment
    private var showsPrescription: Bool {
        [AppointmentStatus.completed, .followUpPending].contains(appointment.status)
    }

    @ViewBuilder
    private var dataSharingSection: some View {
        let consent = dataStore.consentGrants.first {
            $0.appointmentId == appointment.id && $0.isActive
        }
        let currentLevel = consent?.level ?? .none
        let activeScopes = consent?.scope ?? []
        let doctorName = dataStore.doctor(for: appointment.doctorId)?.name ?? "Doctor"

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "hand.raised.fill")
                    .font(.caption)
                    .foregroundStyle(.purple)
                Text(isTerminal ? "Data Shared with \(doctorName.components(separatedBy: " ").last ?? doctorName)" : "Data Sharing")
                    .font(.subheadline.bold())
            }

            // Three-tier picker
            ForEach(ConsentLevel.allCases, id: \.rawValue) { level in
                if isTerminal {
                    // Read-only indicator
                    HStack(spacing: 12) {
                        Image(systemName: currentLevel == level ? "largecircle.fill.circle" : "circle")
                            .font(.body)
                            .foregroundStyle(currentLevel == level ? .purple : Color.secondary.opacity(0.3))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(level.displayName)
                                .font(.subheadline.bold())
                                .foregroundStyle(currentLevel == level ? .primary : .tertiary)
                            Text(level.description)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if currentLevel == level {
                            Image(systemName: "checkmark")
                                .font(.caption.bold())
                                .foregroundStyle(.purple)
                        }
                    }
                } else {
                    // Tappable selector
                    Button {
                        setConsentLevel(level, currentConsent: consent)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: currentLevel == level ? "largecircle.fill.circle" : "circle")
                                .font(.body)
                                .foregroundStyle(currentLevel == level ? .purple : .secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(level.displayName)
                                    .font(.subheadline.bold())
                                    .foregroundStyle(.primary)
                                Text(level.description)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if currentLevel == level {
                                Image(systemName: "checkmark")
                                    .font(.caption.bold())
                                    .foregroundStyle(.purple)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }

            // Scope toggles — only when "Selected" is active
            if currentLevel == .selected {
                Divider().padding(.vertical, 4)

                ForEach(ConsentScope.allCases, id: \.rawValue) { scope in
                    let isShared = activeScopes.contains(scope)

                    if isTerminal {
                        HStack(spacing: 12) {
                            Image(systemName: scope.icon)
                                .font(.caption)
                                .foregroundStyle(isShared ? .purple : .secondary)
                                .frame(width: 20)
                            Text(scope.displayName)
                                .font(.caption)
                            Spacer()
                            Image(systemName: isShared ? "checkmark.circle.fill" : "xmark.circle")
                                .font(.caption)
                                .foregroundStyle(isShared ? .green : .secondary)
                        }
                    } else {
                        Button {
                            toggleScope(scope, currentConsent: consent)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: scope.icon)
                                    .font(.caption)
                                    .foregroundStyle(isShared ? .purple : .secondary)
                                    .frame(width: 20)
                                Text(scope.displayName)
                                    .font(.caption)
                                    .foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: isShared ? "checkmark.circle.fill" : "circle")
                                    .font(.body)
                                    .foregroundStyle(isShared ? .green : .secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(16)
        .glassCard()
        .padding(.horizontal, 20)
    }

    // MARK: - Linked Prescription

    @ViewBuilder
    private var prescriptionSection: some View {
        let linked = dataStore.prescriptions.filter { $0.appointmentId == appointment.id }

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "doc.text.fill")
                    .font(.caption)
                    .foregroundStyle(.green)
                Text("Prescription")
                    .font(.subheadline.bold())
            }

            if linked.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.body)
                        .foregroundStyle(.secondary)
                    Text("No prescription for this appointment")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
            } else {
                ForEach(linked) { rx in
                    Button {
                        selectedPrescription = rx
                    } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                Circle()
                                    .fill(Color.green.opacity(0.12))
                                    .frame(width: 40, height: 40)
                                Image(systemName: "doc.text.fill")
                                    .font(.body)
                                    .foregroundStyle(.green)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Prescription v\(rx.version)")
                                    .font(.subheadline.bold())
                                    .foregroundStyle(.primary)
                                Text("Valid until \(rx.validUntil.mediumDateString)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(rx.status.rawValue.capitalized)
                                .font(.caption2.bold())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .foregroundStyle(rx.status == .active ? .green : .secondary)
                                .background(Capsule().fill(rx.status == .active ? Color.green.opacity(0.12) : Color.secondary.opacity(0.1)))
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .glassCard()
        .padding(.horizontal, 20)
    }

    // MARK: - Actions Section

    @ViewBuilder
    private var actionsSection: some View {
        if canModify {
            VStack(spacing: 12) {
                Button {
                    showRescheduleSheet = true
                } label: {
                    HStack {
                        Image(systemName: "calendar.badge.clock")
                        Text("Reschedule")
                            .font(.headline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .buttonStyle(.glassProminent)
                .tint(Color.blue.gradient)

                Button(role: .destructive) {
                    showCancelConfirmation = true
                } label: {
                    HStack {
                        if isCancelling {
                            ProgressView()
                        } else {
                            Image(systemName: "xmark.circle.fill")
                        }
                        Text(isCancelling ? "Cancelling..." : "Cancel Appointment")
                            .font(.headline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .buttonStyle(.glassProminent)
                .tint(Color.red.gradient)
                .disabled(isCancelling)
            }
            .padding(.horizontal, 20)
        } else if isTerminal {
            terminalInfoPill
        }
    }

    private var terminalInfoPill: some View {
        let message: String = appointment.status == .completed ? "This appointment has been completed." :
            appointment.status == .cancelled ? "This appointment was cancelled." :
            appointment.status == .rescheduled ? "This appointment was rescheduled." :
            "This appointment was declined."
        return HStack(spacing: 8) {
            Image(systemName: "info.circle")
                .font(.caption)
            Text(message)
                .font(.caption)
        }
        .foregroundStyle(.secondary)
        .padding(12)
        .frame(maxWidth: .infinity)
        .glassCard()
        .padding(.horizontal, 20)
    }

    // MARK: - Reschedule Sheet

    @ViewBuilder
    private var rescheduleBookingSheet: some View {
        let doctor = dataStore.doctor(for: appointment.doctorId)
        let dept = dataStore.department(for: appointment.departmentId)

        AppointmentBookingView(
            followUpDoctor: doctor,
            followUpDepartment: dept,
            followUpParentAppointmentId: appointment.id,
            isReschedule: true
        )
    }

    // MARK: - Cancel Logic

    @MainActor
    private func cancelAppointment() async {
        if let idx = dataStore.appointments.firstIndex(where: { $0.id == appointment.id }) {
            let cancellationReason = "Cancelled by patient"
            if SupabaseConfig.isConfigured, let token = auth.currentAccessToken {
                isCancelling = true
                cancelErrorMessage = nil
                defer { isCancelling = false }
                do {
                    _ = try await dataStore.cancelAppointment(
                        accessToken: token,
                        appointmentId: appointment.id,
                        reason: cancellationReason
                    )
                } catch {
                    cancelErrorMessage = error.localizedDescription
                    return
                }
            } else {
                withAnimation(.spring(response: 0.3)) {
                    dataStore.appointments[idx].status = .cancelled
                    dataStore.appointments[idx].declineReason = cancellationReason
                    dataStore.appointments[idx].updatedAt = Date()
                }
            }
            withAnimation(.spring(response: 0.3)) { showCancelledBanner = true }
            HapticService.success()
            // Auto-dismiss after delay
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                dismiss()
            }
        }
    }

    // MARK: - Helpers

    private var statusColor: Color {
        switch appointment.status {
        case .pending: .blue
        case .confirmed: .green
        case .inProgress: .orange
        case .completed: .teal
        case .cancelled, .declined: .red
        case .followUpPending: .purple
        case .rescheduled: .orange
        }
    }

    @ViewBuilder
    private func detailRow(icon: String, label: String, value: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 20)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.caption.bold())
        }
    }

    // MARK: - Consent Helpers

    private func setConsentLevel(_ level: ConsentLevel, currentConsent: ConsentGrant?) {
        HapticService.selection()
        if let consent = currentConsent,
           let idx = dataStore.consentGrants.firstIndex(where: { $0.id == consent.id }) {
            withAnimation(.spring(response: 0.3)) {
                dataStore.consentGrants[idx].level = level
                switch level {
                case .fullAccess:
                    dataStore.consentGrants[idx].scope = ConsentScope.allCases
                case .none:
                    dataStore.consentGrants[idx].scope = []
                case .selected:
                    break // Keep existing scopes or let user toggle
                }
            }
        } else {
            let scopes: [ConsentScope] = level == .fullAccess ? ConsentScope.allCases : []
            let newGrant = ConsentGrant(
                id: UUID(),
                patientId: appointment.patientId,
                doctorId: appointment.doctorId,
                appointmentId: appointment.id,
                level: level,
                scope: scopes,
                grantedAt: Date(),
                revokedAt: nil,
                isActive: true
            )
            withAnimation(.spring(response: 0.3)) {
                dataStore.consentGrants.append(newGrant)
            }
        }
    }

    private func toggleScope(_ scope: ConsentScope, currentConsent: ConsentGrant?) {
        HapticService.selection()
        if let consent = currentConsent,
           let idx = dataStore.consentGrants.firstIndex(where: { $0.id == consent.id }) {
            var scopes = dataStore.consentGrants[idx].scope
            if scopes.contains(scope) {
                scopes.removeAll { $0 == scope }
            } else {
                scopes.append(scope)
            }
            withAnimation(.spring(response: 0.3)) {
                dataStore.consentGrants[idx].scope = scopes
            }
        }
    }
}

#Preview {
    PatientDashboardView()
        .environmentObject(AuthService())
        .environmentObject(HMSDataStore())
        .environmentObject(ReminderService(database: MockDatabaseService()))
}
