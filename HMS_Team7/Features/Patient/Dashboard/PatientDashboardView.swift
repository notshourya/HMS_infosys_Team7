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
    @EnvironmentObject var notifService: NotificationService
    @EnvironmentObject var healthKitService: HealthKitService

    @State private var showProfileSheet = false
    @State private var selectedAppointment: HMSAppointment?
    @State private var followUpToBook: HMSAppointment?
    @State private var expandedAdherence = false

    private let accentColor: Color = .blue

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

                    // MARK: - Follow-Up Required Banner
                    let followUpPending = dataStore.appointments.filter { $0.status == .followUpPending }
                    if !followUpPending.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader(title: "Follow-Up Required", icon: "arrow.uturn.backward.circle.fill")
                                .padding(.horizontal, 20)

                            ForEach(followUpPending) { appt in
                                followUpBannerCard(appt)
                                    .padding(.horizontal, 20)
                            }
                        }
                        .animateOnAppear(delay: 0.15)
                    }

                    // MARK: - Today's Appointments (Clickable)
                    if !dataStore.todayAppointments.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader(title: "Today's Appointments", icon: "calendar")
                                .padding(.horizontal, 20)

                            ForEach(dataStore.todayAppointments) { appointment in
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
                    HStack(spacing: 14) {
                        NotificationBellButton(accentColor: .blue)
                        Button {
                            showProfileSheet = true
                        } label: {
                            ProfileAvatarView(initials: String(auth.currentUserName.prefix(2)).uppercased(), size: 32)
                        }
                    }
                }
            }
            .task(id: auth.currentUserId) {
                guard let userId = auth.currentUserId,
                      let token = auth.currentAccessToken else { return }
                await notifService.load(userId: userId, accessToken: token)
            }
            .task {
                await healthKitService.fetchAllVitals()
            }
            .sheet(isPresented: $showProfileSheet) {
                PatientProfileSheet()
            }
            .sheet(item: $selectedAppointment) { appointment in
                AppointmentDetailSheet(appointment: appointment)
            }
            .sheet(item: $followUpToBook) { appt in
                let doctor = dataStore.doctor(for: appt.doctorId)
                let dept = dataStore.department(for: appt.departmentId)
                AppointmentBookingView(
                    followUpDoctor: doctor,
                    followUpDepartment: dept,
                    followUpParentAppointmentId: appt.id,
                    followUpReasonText: appt.followUpReason,
                    isReschedule: false
                )
            }
        }
    }

    // MARK: - Follow-Up Banner Card

    @ViewBuilder
    private func followUpBannerCard(_ appointment: HMSAppointment) -> some View {
        HStack(spacing: 14) {
            Circle()
                .fill(Color.purple.gradient)
                .frame(width: 44, height: 44)
                .overlay {
                    Image(systemName: "arrow.uturn.backward.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.white)
                        .accessibilityHidden(true)
                }

            VStack(alignment: .leading, spacing: 4) {
                Text("Follow-Up Required")
                    .font(.headline)
                    .foregroundStyle(.primary)
                if let doctor = dataStore.doctor(for: appointment.doctorId) {
                    Text("Dr. \(doctor.name)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let reason = appointment.followUpReason {
                    Text(reason)
                        .font(.caption)
                        .foregroundStyle(.purple)
                        .lineLimit(1)
                }
            }

            Spacer()

            Button {
                followUpToBook = appointment
            } label: {
                Text("Book Now")
                    .font(.caption.bold())
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .foregroundStyle(.white)
                    .background(Capsule().fill(Color.purple))
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .glassCard()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Follow-up required with \(dataStore.doctor(for: appointment.doctorId)?.fullName ?? "Doctor"). Tap Book Now to schedule.")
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
                Text(appointment.timeSlot)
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
        .accessibilityLabel("Appointment with \(dataStore.doctor(for: appointment.doctorId)?.fullName ?? "Doctor") at \(appointment.timeSlot). Status: \(appointment.status.displayName)")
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

    // MARK: - Health Overview Card

    private struct MetricEntry: Identifiable {
        let id: HealthMetricType
        let type: HealthMetricType
        let displayValue: String
        let unit: String
        let checkValue: Double
    }

    private var availableMetrics: [MetricEntry] {
        let s = healthKitService.healthSummary
        var entries: [MetricEntry] = []
        if let hr = s.latestHeartRate {
            entries.append(.init(id: .heartRate, type: .heartRate, displayValue: "\(Int(hr))", unit: "BPM", checkValue: hr))
        }
        if let rhr = s.restingHeartRate {
            entries.append(.init(id: .restingHeartRate, type: .restingHeartRate, displayValue: "\(Int(rhr))", unit: "BPM", checkValue: rhr))
        }
        if let spo2 = s.latestBloodOxygen {
            entries.append(.init(id: .bloodOxygen, type: .bloodOxygen, displayValue: String(format: "%.0f", spo2), unit: "%", checkValue: spo2))
        }
        if let sys = s.latestSystolic, let dia = s.latestDiastolic {
            entries.append(.init(id: .bloodPressureSystolic, type: .bloodPressureSystolic, displayValue: "\(Int(sys))/\(Int(dia))", unit: "mmHg", checkValue: sys))
        }
        if let steps = s.todaySteps {
            entries.append(.init(id: .steps, type: .steps, displayValue: Int(steps).formatted(), unit: "steps", checkValue: steps))
        }
        if let sleep = s.lastNightSleep {
            entries.append(.init(id: .sleepHours, type: .sleepHours, displayValue: String(format: "%.1f", sleep), unit: "hrs", checkValue: sleep))
        }
        if let rr = s.respiratoryRate {
            entries.append(.init(id: .respiratoryRate, type: .respiratoryRate, displayValue: "\(Int(rr))", unit: "br/min", checkValue: rr))
        }
        return entries
    }

    private func rangeStatus(for metric: HealthMetricType, value: Double) -> Color {
        let r = metric.normalRange
        if value >= r.low && value <= r.high { return .green }
        let buffer = (r.high - r.low) * 0.15
        if value >= r.low - buffer && value <= r.high + buffer { return .orange }
        return .red
    }

    private var healthOverviewCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header
            HStack {
                Image(systemName: "heart.fill")
                    .foregroundStyle(.pink.gradient)
                Text("Health Overview")
                    .font(.headline.bold())
                Spacer()
                if healthKitService.isLoading {
                    ProgressView().scaleEffect(0.7)
                } else if healthKitService.isAuthorized {
                    Text("Today")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if !healthKitService.isAuthorized {
                // Not connected yet
                Button {
                    Task { await requestHealthKitAccess() }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "heart.text.clipboard")
                            .font(.body)
                            .foregroundStyle(.pink.gradient)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Connect HealthKit")
                                .font(.subheadline.bold())
                                .foregroundStyle(.primary)
                            Text("See your live vitals, steps, sleep & more")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(14)
                    .background(.pink.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
            } else {
                let metrics = availableMetrics
                if metrics.isEmpty && !healthKitService.isLoading {
                    HStack(spacing: 10) {
                        Image(systemName: "waveform.path.ecg")
                            .foregroundStyle(.secondary)
                        Text("No health data yet. Start tracking with your iPhone or Apple Watch.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        ForEach(metrics) { entry in
                            metricCard(entry)
                        }
                    }

                    // Legend
                    HStack(spacing: 12) {
                        ForEach([("In Range", Color.green), ("Borderline", Color.orange), ("Out of Range", Color.red)], id: \.0) { label, color in
                            HStack(spacing: 4) {
                                Circle().fill(color).frame(width: 6, height: 6)
                                Text(label).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                    }
                }
            }
        }
        .padding(20)
        .glassCard()
    }

    @ViewBuilder
    private func metricCard(_ entry: MetricEntry) -> some View {
        let status = rangeStatus(for: entry.type, value: entry.checkValue)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: entry.type.icon)
                    .font(.subheadline)
                    .foregroundStyle(entry.type.color.gradient)
                    .accessibilityHidden(true)
                Spacer()
                Circle()
                    .fill(status)
                    .frame(width: 8, height: 8)
            }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(entry.displayValue)
                    .font(.title3.bold().monospacedDigit())
                    .foregroundStyle(.primary)
                    .contentTransition(.numericText())
                Text(entry.unit)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(entry.type.rawValue)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(12)
        .glassCard()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(entry.type.rawValue): \(entry.displayValue) \(entry.unit)")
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

    private func requestHealthKitAccess() async {
        let granted = await healthKitService.requestAuthorization()
        if granted {
            await healthKitService.fetchAllVitals()
        } else {
            // Already denied — send user to Settings to manually enable
            if let url = URL(string: UIApplication.openSettingsURLString) {
                await UIApplication.shared.open(url)
            }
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
    @EnvironmentObject var healthKitService: HealthKitService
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
                        Button {
                            Task {
                                let granted = await healthKitService.requestAuthorization()
                                if granted {
                                    await healthKitService.fetchAllVitals()
                                } else if let url = URL(string: UIApplication.openSettingsURLString) {
                                    await UIApplication.shared.open(url)
                                }
                            }
                        } label: {
                            settingsRow(icon: "heart.text.clipboard", title: "HealthKit Sync", color: .pink)
                        }
                        .buttonStyle(.plain)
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
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(.headline)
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
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService
    @Environment(\.dismiss) private var dismiss

    @State private var showCancelConfirmation = false
    @State private var showRescheduleSheet = false
    @State private var showFollowUpBooking = false
    @State private var showCancelledBanner = false
    @State private var selectedPrescription: HMSPrescription?
    @State private var isCancelling = false
    @State private var cancelError: String?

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
                VStack(spacing: 16) {
                    doctorHeaderSection
                    if showCancelledBanner { cancelledBannerSection }
                    detailsSection
                    dataSharingSection
                    if showsPrescription {
                        prescriptionSection
                    }
                    actionsSection
                    Spacer(minLength: 40)
                }
                .padding(.top, 16)
            }
            .background {
                RadialGradient(colors: [Color.teal.opacity(0.10), Color(.systemGroupedBackground)], center: .top, startRadius: 10, endRadius: 900)
                    .ignoresSafeArea()
            }
            .navigationTitle("Appointment Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(.headline)
                }
            }
            .confirmationDialog("Cancel this appointment?", isPresented: $showCancelConfirmation, titleVisibility: .visible) {
                Button("Cancel Appointment", role: .destructive) {
                    Task { await cancelAppointment() }
                }
            } message: {
                Text("This will cancel your appointment with \(dataStore.doctor(for: appointment.doctorId)?.fullName ?? "the doctor") on \(appointment.scheduledDate.mediumDateString). Cancellations must be at least 12 hours before the appointment.")
            }
            .sheet(isPresented: $showRescheduleSheet) {
                rescheduleBookingSheet
            }
            .sheet(isPresented: $showFollowUpBooking) {
                followUpBookingSheet
            }
            .sheet(item: $selectedPrescription) { rx in
                PatientPrescriptionDetailSheet(prescription: rx)
            }
        }
    }

    // MARK: - Doctor Header

    @ViewBuilder
    private var doctorHeaderSection: some View {
        let doctor = dataStore.doctor(for: appointment.doctorId)
        let dept = dataStore.department(for: appointment.departmentId)

        HStack(spacing: 14) {
            ProfileAvatarView(initials: doctor?.initials ?? "?", size: 52, color: .teal)

            VStack(alignment: .leading, spacing: 4) {
                Text("Dr. \(doctor?.name ?? "Doctor")")
                    .font(.headline)
                if let designation = doctor?.designation, !designation.isEmpty {
                    Text(designation)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if let dept {
                    Text(dept.name)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            // Status badge
            HStack(spacing: 5) {
                Image(systemName: appointment.status.icon)
                    .font(.caption2)
                Text(appointment.status.displayName)
                    .font(.caption2.bold())
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .foregroundStyle(statusColor)
            .background(Capsule().fill(statusColor.opacity(0.12)))
        }
        .padding(16)
        .glassCard()
        .padding(.horizontal, 20)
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
            detailRow(icon: "clock", label: "Time", value: appointment.timeSlot)
            if let dept = dataStore.department(for: appointment.departmentId) {
                detailRow(icon: "building.2", label: "Department", value: dept.name)
            }
            if appointment.isFollowUp {
                detailRow(icon: "arrow.uturn.backward.circle", label: "Type", value: "Follow-Up")
            }
            if let reason = appointment.followUpReason, !reason.isEmpty {
                detailRow(icon: "note.text", label: "Follow-Up Reason", value: reason)
            }
            if [.cancelled, .declined].contains(appointment.status),
               let reason = appointment.declineReason, !reason.isEmpty {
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
        if appointment.status == .followUpPending {
            VStack(spacing: 12) {
                Button {
                    showFollowUpBooking = true
                } label: {
                    HStack {
                        Image(systemName: "calendar.badge.plus")
                        Text("Book Follow-Up Appointment")
                            .font(.headline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .buttonStyle(.glassProminent)
                .tint(Color.purple.gradient)
            }
            .padding(.horizontal, 20)
        } else if canModify {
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
                .disabled(isCancelling)

                Button(role: .destructive) {
                    cancelError = nil
                    showCancelConfirmation = true
                } label: {
                    HStack {
                        if isCancelling {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: "xmark.circle.fill")
                        }
                        Text(isCancelling ? "Cancelling…" : "Cancel Appointment")
                            .font(.headline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .buttonStyle(.glassProminent)
                .tint(Color.red.gradient)
                .disabled(isCancelling)

                if let err = cancelError {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }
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

    @ViewBuilder
    private var followUpBookingSheet: some View {
        let doctor = dataStore.doctor(for: appointment.doctorId)
        let dept = dataStore.department(for: appointment.departmentId)

        AppointmentBookingView(
            followUpDoctor: doctor,
            followUpDepartment: dept,
            followUpParentAppointmentId: appointment.id,
            followUpReasonText: appointment.followUpReason,
            isReschedule: false
        )
    }

    // MARK: - Cancel Logic

    @MainActor
    private func cancelAppointment() async {
        guard let accessToken = auth.currentAccessToken,
              let baseURL = SupabaseConfig.url else {
            cancelError = "Session expired. Please sign in again."
            return
        }
        isCancelling = true
        cancelError = nil

        let rpcURL = baseURL
            .appendingPathComponent("rest").appendingPathComponent("v1")
            .appendingPathComponent("rpc").appendingPathComponent("cancel_appointment")
        var req = URLRequest(url: rpcURL)
        req.httpMethod = "POST"
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.httpBody = try? JSONSerialization.data(withJSONObject: [
            "p_appointment_id": appointment.id.uuidString.lowercased(),
            "p_reason": "Cancelled by patient"
        ])

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            if let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                // Optimistic local update
                if let idx = dataStore.appointments.firstIndex(where: { $0.id == appointment.id }) {
                    withAnimation(.spring(response: 0.3)) {
                        dataStore.appointments[idx].status = .cancelled
                        dataStore.appointments[idx].declineReason = "Cancelled by patient"
                        dataStore.appointments[idx].updatedAt = Date()
                    }
                }
                isCancelling = false
                HapticService.success()
                withAnimation { showCancelledBanner = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { dismiss() }
            } else {
                isCancelling = false
                let raw = String(data: data, encoding: .utf8) ?? ""
                // Parse Supabase JSON error: {"code":"...","message":"..."}
                let parsed = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])
                let serverMsg = parsed?["message"] as? String ?? raw
                switch serverMsg {
                case "cancellation_too_late":
                    cancelError = "Cannot cancel within 12 hours of the appointment."
                case "appointment_not_cancellable":
                    cancelError = "This appointment can no longer be cancelled."
                case "forbidden":
                    cancelError = "You are not authorised to cancel this appointment."
                default:
                    cancelError = serverMsg.isEmpty ? "Cancellation failed. Please try again." : serverMsg
                }
                HapticService.error()
            }
        } catch {
            isCancelling = false
            cancelError = "Network error. Please try again."
            HapticService.error()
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
        .environmentObject(NotificationService())
        .environmentObject(HealthKitService())
}
