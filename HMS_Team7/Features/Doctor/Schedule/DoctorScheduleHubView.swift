//
//  DoctorScheduleHubView.swift
//  HMS_Team7
//
//  Unified Schedule tab: Appointments + Slots & Template in one scrollable screen.
//

import SwiftUI

// MARK: - Hub

struct DoctorScheduleHubView: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var dataStore: HMSDataStore

    private let accentColor: Color = .teal

    enum HubSegment: String, CaseIterable {
        case appointments  = "Appointments"
        case slotsTemplate = "Slots & Template"
    }

    @State private var segment: HubSegment = .appointments
    @State private var selectedDate = Date()
    @State private var selectedFilter: ApptFilter = .all
    @State private var calendarWeekIndex: Int? = 104
    @State private var loadError: String?
    @State private var showTemplateSection = false

    @StateObject private var scheduleVM = DoctorScheduleViewModel()

    // MARK: - Appointment helpers

    private var doctorId: UUID? { auth.currentUserId }

    private var allAppointments: [HMSAppointment] {
        guard let id = doctorId else { return [] }
        return dataStore.appointmentsForDoctor(id)
            .sorted { $0.scheduledDate < $1.scheduledDate }
    }

    private var appointmentDates: Set<String> {
        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"
        return Set(allAppointments.map { df.string(from: $0.scheduledDate) })
    }

    private var appointmentsForDate: [HMSAppointment] {
        allAppointments.filter {
            Calendar.current.isDate($0.scheduledDate, inSameDayAs: selectedDate)
        }
    }

    private var filteredAppointments: [HMSAppointment] {
        switch selectedFilter {
        case .all:       return appointmentsForDate
        case .pending:   return appointmentsForDate.filter { $0.status == .pending }
        case .confirmed: return appointmentsForDate.filter { $0.status == .confirmed }
        case .followUp:  return appointmentsForDate.filter { $0.status == .followUpPending }
        }
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // Segment control
                    Picker("", selection: $segment) {
                        ForEach(HubSegment.allCases, id: \.self) { s in
                            Text(s.rawValue).tag(s)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0)

                    // Shared calendar — always in the same position regardless of segment
                    InfiniteWeekCalendar(
                        selectedDate: $selectedDate,
                        scrolledIndex: $calendarWeekIndex,
                        appointmentDates: appointmentDates,
                        accentColor: accentColor
                    )
                    .animateOnAppear(delay: 0.05)

                    switch segment {
                    case .appointments:  appointmentsContent
                    case .slotsTemplate: slotsContent
                    }

                    Spacer(minLength: 40)
                }
                .padding(.top, 10)
            }
            .background {
                RadialGradient(
                    colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                    center: .top, startRadius: 10, endRadius: 1000
                )
                .ignoresSafeArea()
            }
            .navigationTitle("Schedule")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if segment == .appointments {
                        Menu {
                            Picker("Filter", selection: $selectedFilter) {
                                ForEach(ApptFilter.allCases, id: \.self) { f in
                                    Label(f.rawValue, systemImage: f.icon).tag(f)
                                }
                            }
                        } label: {
                            Image(systemName: selectedFilter == .all
                                  ? "line.3.horizontal.decrease.circle"
                                  : "line.3.horizontal.decrease.circle.fill")
                                .foregroundStyle(accentColor)
                        }
                    } else {
                        NavigationLink {
                            TemplateBuilderView(vm: scheduleVM)
                                .environmentObject(auth)
                        } label: {
                            Image(systemName: scheduleVM.pendingTemplate == nil
                                  ? "pencil.and.list.clipboard"
                                  : "clock.fill")
                                .foregroundStyle(scheduleVM.pendingTemplate == nil ? accentColor : Color.secondary)
                        }
                        .disabled(scheduleVM.pendingTemplate != nil)
                    }
                }
            }
            .task(id: auth.currentUserId) { await refreshLoop() }
            .task(id: auth.currentUserId) {
                guard let id = auth.currentUserId, let token = auth.currentAccessToken else { return }
                await scheduleVM.load(token: token, doctorId: id)
            }
        }
    }

    // MARK: - Appointments Content

    @ViewBuilder
    private var appointmentsContent: some View {
        if let err = loadError {
            Text(err).font(.caption).foregroundStyle(.red).padding(.horizontal, 20)
        }

        if dataStore.isSyncingAppointments && filteredAppointments.isEmpty {
            ProgressView("Loading…").padding(.top, 20)
        } else if filteredAppointments.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "calendar.badge.checkmark")
                    .font(.system(size: 44))
                    .foregroundStyle(.secondary.opacity(0.5))
                Text("No Appointments")
                    .font(.headline.bold())
                Text("Nothing scheduled for this day.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 40)
            .animateOnAppear(delay: 0.15)
        } else {
            LazyVStack(spacing: 12) {
                ForEach(Array(filteredAppointments.enumerated()), id: \.element.id) { index, appt in
                    NavigationLink {
                        DoctorAppointmentDetailView(appointment: appt)
                            .environmentObject(auth)
                            .environmentObject(dataStore)
                    } label: {
                        ScheduleAppointmentCard(appointment: appt, accentColor: accentColor)
                    }
                    .buttonStyle(.plain)
                    .animateOnAppear(delay: 0.15 + Double(index) * 0.05)
                }
            }
            .padding(.horizontal, 20)
        }
    }

    // MARK: - Slots & Template Content

    @ViewBuilder
    private var slotsContent: some View {
        // PRIMARY: Slot calendar (daily hero)
        WeekSlotsSectionView(vm: scheduleVM, selectedDay: $selectedDate)
            .animateOnAppear(delay: 0.05)

        // SECONDARY: Template info card (collapsed by default)
        templateOverviewCard
            .padding(.horizontal, 20)
            .animateOnAppear(delay: 0.15)
    }

    private var templateOverviewCard: some View {
        let template = scheduleVM.latestTemplate
        let color = template?.status.color ?? Color.secondary
        let icon  = template?.status.icon  ?? "clock.fill"

        let rulesByDay: [(Int, [SlotRule])] = {
            guard let t = template else { return [] }
            let grouped = Dictionary(grouping: t.slotRules) { $0.dayOfWeek }
            return (1...7).compactMap { day in
                guard let rules = grouped[day], !rules.isEmpty else { return nil }
                return (day, rules.sorted { $0.startTime < $1.startTime })
            }
        }()

        return VStack(spacing: 0) {
            // Tappable header (always visible)
            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    showTemplateSection.toggle()
                }
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        Circle().fill(color.opacity(0.15)).frame(width: 36, height: 36)
                        Image(systemName: icon).foregroundStyle(color.gradient)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Weekly Template").font(.subheadline.bold())
                        if let t = template {
                            Text(String(format: "%.1f hrs · %@", t.totalWeeklyHours, t.status.displayName))
                                .font(.caption).foregroundStyle(.secondary)
                        } else {
                            Text("No template submitted yet")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if let t = template {
                        Text(t.status.displayName)
                            .font(.caption2.bold())
                            .foregroundStyle(color)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Capsule().fill(color.opacity(0.12)))
                    }
                    Image(systemName: showTemplateSection ? "chevron.up" : "chevron.down")
                        .font(.caption2).foregroundStyle(.tertiary)
                }
                .padding(16)
            }
            .buttonStyle(.plain)

            if showTemplateSection {
                // Admin notes
                if let notes = template?.adminNotes, !notes.isEmpty {
                    Divider().padding(.horizontal, 16)
                    HStack(spacing: 10) {
                        Image(systemName: "person.badge.key.fill").foregroundStyle(Color.blue)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Admin Note").font(.caption.bold()).foregroundStyle(.secondary)
                            Text(notes).font(.subheadline)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                }

                // Slot rules
                Divider().padding(.horizontal, 16)
                if rulesByDay.isEmpty {
                    Text("No slot rules defined.")
                        .font(.caption).foregroundStyle(.secondary)
                        .padding(16)
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(rulesByDay, id: \.0) { day, rules in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(["Monday","Tuesday","Wednesday","Thursday","Friday","Saturday","Sunday"][max(0, day - 1)])
                                    .font(.caption.bold()).foregroundStyle(.secondary)
                                ForEach(rules) { rule in
                                    HStack(spacing: 8) {
                                        Rectangle()
                                            .fill(accentColor.gradient)
                                            .frame(width: 3, height: 28)
                                            .clipShape(Capsule())
                                        Text("\(formatTime(rule.startTime)) – \(formatTime(rule.endTime))")
                                            .font(.subheadline.monospacedDigit())
                                        Spacer()
                                        Text(String(format: "%.1f hr", rule.durationHours))
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            if day != rulesByDay.last?.0 { Divider() }
                        }
                    }
                    .padding(16)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
        .glassCard()
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: showTemplateSection)
    }

    // MARK: - Refresh

    private func refreshLoop() async {
        while !Task.isCancelled {
            await refreshAppointments()
            try? await Task.sleep(for: .seconds(20))
        }
    }

    private func refreshAppointments() async {
        guard let token = auth.currentAccessToken, let id = doctorId else {
            loadError = "Sign in again to load appointments."
            return
        }
        do {
            try await dataStore.refreshDoctorAppointmentsData(accessToken: token, doctorId: id)
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
    }
}

// MARK: - Filter Enum

enum ApptFilter: String, CaseIterable {
    case all       = "All"
    case pending   = "Pending"
    case confirmed = "Confirmed"
    case followUp  = "Follow-Up"

    var icon: String {
        switch self {
        case .all:       "calendar"
        case .pending:   "clock"
        case .confirmed: "checkmark.circle"
        case .followUp:  "arrow.uturn.right.circle"
        }
    }
}

// MARK: - Infinite Week Calendar Strip

struct InfiniteWeekCalendar: View {
    @Binding var selectedDate: Date
    @Binding var scrolledIndex: Int?
    let appointmentDates: Set<String>
    var accentColor: Color = .teal

    private static let weekCount = 208
    private static let centerWeek = 104

    @State private var monthLabel = ""

    private let cal = Calendar.current
    private let dowLabels = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

    private func monday(for index: Int) -> Date {
        let today = Date()
        let wd = cal.component(.weekday, from: today)
        let toMon = wd == 1 ? -6 : 2 - wd
        let thisMonday = cal.date(byAdding: .day, value: toMon, to: today)!
        return cal.date(byAdding: .weekOfYear, value: index - Self.centerWeek, to: thisMonday)!
    }

    private func days(for index: Int) -> [Date] {
        let start = monday(for: index)
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
    }

    private func hasAppointment(on date: Date) -> Bool {
        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"
        return appointmentDates.contains(df.string(from: date))
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text(monthLabel)
                    .font(.subheadline.bold())
                    .contentTransition(.numericText())
                Spacer()
                Button {
                    withAnimation(.spring(response: 0.35)) {
                        selectedDate = Date()
                        scrolledIndex = Self.centerWeek
                    }
                } label: {
                    Text("Today")
                        .font(.caption.bold())
                        .foregroundStyle(
                            cal.isDateInToday(selectedDate) ? Color(.tertiaryLabel) : accentColor
                        )
                }
                .disabled(cal.isDateInToday(selectedDate))
            }
            .padding(.horizontal, 20)

            HStack(spacing: 0) {
                ForEach(dowLabels, id: \.self) { d in
                    Text(d)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 12)

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 0) {
                        ForEach(0..<Self.weekCount, id: \.self) { idx in
                            weekRow(for: idx)
                                .containerRelativeFrame(.horizontal)
                                .id(idx)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.paging)
                .scrollPosition(id: $scrolledIndex)
                .sensoryFeedback(.selection, trigger: scrolledIndex)
                .frame(height: 60)
                .onAppear {
                    let idx = scrolledIndex ?? Self.centerWeek
                    proxy.scrollTo(idx, anchor: .leading)
                    updateMonth(idx)
                }
                .onChange(of: scrolledIndex) { _, idx in
                    if let idx { updateMonth(idx) }
                }
            }
        }
        .padding(.vertical, 8)
        .glassCard()
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private func weekRow(for idx: Int) -> some View {
        HStack(spacing: 0) {
            ForEach(days(for: idx), id: \.self) { day in
                dayCell(day)
            }
        }
        .padding(.horizontal, 8)
    }

    @ViewBuilder
    private func dayCell(_ date: Date) -> some View {
        let isSelected = cal.isDate(date, inSameDayAs: selectedDate)
        let isToday    = cal.isDateInToday(date)
        let hasDot     = hasAppointment(on: date)
        let isWeekend  = cal.isDateInWeekend(date)

        Button {
            withAnimation(.spring(response: 0.28)) { selectedDate = date }
        } label: {
            VStack(spacing: 3) {
                Text("\(cal.component(.day, from: date))")
                    .font(.system(size: 15, weight: isToday ? .bold : .regular))
                    .foregroundStyle(
                        isSelected ? .white :
                        isToday    ? accentColor :
                        isWeekend  ? Color(.tertiaryLabel) : .primary
                    )
                    .frame(width: 30, height: 30)
                    .background {
                        if isSelected {
                            Circle().fill(accentColor.gradient)
                        } else if isToday {
                            Circle().stroke(accentColor, lineWidth: 1.5)
                        }
                    }
                Circle()
                    .fill(hasDot ? (isSelected ? Color.white.opacity(0.8) : accentColor) : Color.clear)
                    .frame(width: 4, height: 4)
            }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }

    private func updateMonth(_ idx: Int) {
        if let thursday = days(for: idx)[safe: 3] {
            let df = DateFormatter(); df.dateFormat = "MMMM yyyy"
            withAnimation(.easeInOut(duration: 0.2)) { monthLabel = df.string(from: thursday) }
        }
    }

}

// MARK: - Schedule Appointment Card

struct ScheduleAppointmentCard: View {
    let appointment: HMSAppointment
    var accentColor: Color = .teal

    @EnvironmentObject var dataStore: HMSDataStore

    private var patient: HMSPatient? { dataStore.patient(for: appointment.patientId) }

    private var statusColor: Color {
        switch appointment.status {
        case .pending:         .orange
        case .confirmed:       accentColor
        case .completed:       .green
        case .cancelled:       .red
        case .followUpPending: .purple
        case .declined:        .red
        case .inProgress:      .blue
        default:               .secondary
        }
    }

    var body: some View {
        HStack(spacing: 14) {
            ProfileAvatarView(initials: patient?.initials ?? "?", size: 44, color: .blue)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(patient?.fullName ?? "Patient").font(.headline).foregroundStyle(.primary)
                    if appointment.status == .followUpPending {
                        Text("Follow-Up")
                            .font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Capsule().fill(Color.purple))
                    }
                    if appointment.isFollowUp {
                        Text("Follow-Up Appt")
                            .font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Capsule().fill(Color.indigo))
                    }
                }
                HStack(spacing: 4) {
                    Image(systemName: "clock").font(.caption2)
                    Text(appointment.scheduledAt.timeString).font(.subheadline)
                }
                .foregroundStyle(.secondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 3) {
                Image(systemName: appointment.status.icon).foregroundStyle(statusColor.gradient)
                Text(appointment.status.displayName)
                    .font(.caption2.bold()).foregroundStyle(.secondary)
            }

            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(16)
        .glassCard()
    }
}


// MARK: - Template Builder (Navigation Destination)

struct TemplateBuilderView: View {
    @ObservedObject var vm: DoctorScheduleViewModel
    @EnvironmentObject var auth: AuthService
    @Environment(\.dismiss) private var dismiss

    @State private var rulesByDay: [Int: [SlotRule]] = [:]
    @State private var selectedDay: Int = 1
    @State private var effectiveFrom: Date = nextMonday()
    @State private var submitError: String?
    @State private var showSubmitError = false
    @State private var showBelowMinWarning = false
    @State private var newStart = Date.today9AM
    @State private var newEnd   = Date.today10AM
    @State private var showCopySheet = false
    @State private var copyTargetDays: Set<Int> = []

    private let accentColor: Color = .teal
    private let isoWeekDays: [(Int, String)] = [
        (1,"Mon"),(2,"Tue"),(3,"Wed"),(4,"Thu"),(5,"Fri"),(6,"Sat"),(7,"Sun")
    ]

    private var rulesForDay: [SlotRule] { rulesByDay[selectedDay] ?? [] }
    private var totalHours: Double { rulesByDay.values.flatMap { $0 }.reduce(0) { $0 + $1.durationHours } }
    private var newSlotIsValid: Bool { newEnd > newStart }
    private var newSlotMins: Int { Int(newEnd.timeIntervalSince(newStart) / 60) }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                // Day strip — fixed, fills full width
                HStack(spacing: 6) {
                    ForEach(isoWeekDays, id: \.0) { dayNum, label in
                        dayButton(dayNum: dayNum, label: label)
                    }
                }
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0)

                // Effective from
                HStack {
                    Label("Effective from", systemImage: "calendar.badge.clock")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    DatePicker("", selection: $effectiveFrom, in: Date()..., displayedComponents: .date)
                        .datePickerStyle(.compact).labelsHidden().tint(accentColor)
                }
                .padding(.horizontal, 24)
                .animateOnAppear(delay: 0.03)

                // Unified slot editor card
                slotEditorCard
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0.05)

                // Submission section
                submissionSection
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0.1)

                Spacer(minLength: 40)
            }
            .padding(.top, 10)
        }
        .background {
            RadialGradient(
                colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                center: .top, startRadius: 10, endRadius: 1000
            )
            .ignoresSafeArea()
        }
        .navigationTitle("Build Template")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Submission Failed", isPresented: $showSubmitError) {
            Button("OK", role: .cancel) {}
        } message: { Text(submitError ?? "") }
        .sheet(isPresented: $showCopySheet) { copySheet }
        .onAppear { prefillFromActiveTemplate() }
    }

    // MARK: - Slot Editor Card (existing slots + add form in one card)

    private var slotEditorCard: some View {
        VStack(spacing: 20) {
            // Card header: day name + actions
            HStack(spacing: 10) {
                Text(fullDayName(selectedDay))
                    .font(.headline.bold())
                Spacer()
                let dayHours = rulesForDay.reduce(0.0) { $0 + $1.durationHours }
                if dayHours > 0 {
                    Text(String(format: "%.1f hr", dayHours))
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Capsule().fill(accentColor.gradient))
                        .transition(.scale.combined(with: .opacity))

                    Button {
                        copyTargetDays = []
                        showCopySheet = true
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.subheadline)
                            .foregroundStyle(accentColor)
                            .padding(7)
                            .glassEffect(in: .circle)
                    }
                }
            }

            // Existing slots — native swipe-to-delete
            if !rulesForDay.isEmpty {
                List {
                    ForEach(Array(rulesForDay.enumerated()), id: \.element.id) { index, rule in
                        HStack(spacing: 14) {
                            ZStack {
                                Circle().fill(accentColor.opacity(0.15)).frame(width: 32, height: 32)
                                Text("\(index + 1)")
                                    .font(.caption.bold())
                                    .foregroundStyle(accentColor)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text("\(formatTime(rule.startTime)) – \(formatTime(rule.endTime))")
                                    .font(.title3.bold().monospacedDigit())
                                Text(String(format: "%.1f hr", rule.durationHours))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 6)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                withAnimation(.spring(response: 0.3)) {
                                    rulesByDay[selectedDay]?.removeAll { $0.id == rule.id }
                                }
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                            .tint(.red)
                        }
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets())
                    }
                }
                .listStyle(.plain)
                .scrollDisabled(true)
                .frame(height: CGFloat(rulesForDay.count) * 56)
            }

            // Add new slot form
            HStack(spacing: 0) {
                VStack(spacing: 3) {
                    Text("Start").font(.caption2.bold()).foregroundStyle(.secondary)
                    DatePicker("", selection: $newStart, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.compact).labelsHidden().tint(accentColor)
                }
                .frame(maxWidth: .infinity)

                VStack(spacing: 3) {
                    Text(" ").font(.caption2.bold())
                    Image(systemName: "arrow.right")
                        .font(.caption).foregroundStyle(.tertiary)
                }

                VStack(spacing: 3) {
                    Text("End").font(.caption2.bold()).foregroundStyle(.secondary)
                    DatePicker("", selection: $newEnd, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.compact).labelsHidden().tint(accentColor)
                }
                .frame(maxWidth: .infinity)

                VStack(spacing: 3) {
                    Text(" ").font(.caption2.bold()) // matches "Start"/"End" label height
                    if newSlotIsValid {
                        Text("\(newSlotMins)m")
                            .font(.caption.bold().monospacedDigit())
                            .foregroundStyle(accentColor)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .glassEffect(.regular.tint(accentColor.opacity(0.15)), in: .capsule)
                            .transition(.scale.combined(with: .opacity))
                    } else {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption).foregroundStyle(.orange)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
            }
            .animation(.spring(response: 0.3), value: newSlotIsValid)

            Button { addRule() } label: {
                Label("Add to \(fullDayName(selectedDay))", systemImage: "plus.circle.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(accentColor)
            .disabled(!newSlotIsValid)
        }
        .padding(14)
        .glassCard()
        .animation(.spring(response: 0.35), value: rulesForDay.count)
    }

    // MARK: - Submission Section

    private var submissionSection: some View {
        let isBelowMin = totalHours < Double(vm.minHoursPerWeek)
        let buttonColor: Color = totalHours == 0 ? accentColor : isBelowMin ? .orange : .green

        return VStack(spacing: 12) {
            HoursGaugePill(available: totalHours, minimum: Double(vm.minHoursPerWeek))

            Button {
                if isBelowMin && totalHours > 0 {
                    showBelowMinWarning = true
                } else {
                    Task { await submit() }
                }
            } label: {
                HStack(spacing: 10) {
                    if vm.isSaving { ProgressView().tint(.white) }
                    else { Image(systemName: isBelowMin ? "exclamationmark.triangle.fill" : "paperplane.fill") }
                    Text(vm.isSaving ? "Submitting…" : "Submit for Approval")
                        .font(.headline.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .buttonStyle(.glassProminent)
            .tint(buttonColor)
            .disabled(vm.isSaving || totalHours == 0)
            .padding(.top, 8)
        }
        .alert("Below Minimum Hours", isPresented: $showBelowMinWarning) {
            Button("Submit Anyway", role: .destructive) { Task { await submit() } }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Your template has \(String(format: "%.1f", totalHours)) hrs/week, below the required \(vm.minHoursPerWeek) hrs. You can still submit, but admin may reject it.")
        }
    }

    @ViewBuilder
    private func dayButton(dayNum: Int, label: String) -> some View {
        let count = (rulesByDay[dayNum] ?? []).count
        let isSelected = selectedDay == dayNum
        let hasSlots = count > 0

        Button {
            withAnimation(.spring(response: 0.3)) { selectedDay = dayNum }
        } label: {
            ZStack(alignment: .topTrailing) {
                VStack(spacing: 5) {
                    Text(label)
                        .font(.system(size: 11, weight: .semibold))
                    Text("\(count)")
                        .font(.system(size: 17, weight: .bold))
                        .contentTransition(.numericText())
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .foregroundStyle(isSelected ? .white : hasSlots ? accentColor : .primary)
                .background {
                    RoundedRectangle(cornerRadius: 12)
                        .glassEffect(
                            isSelected ? .clear.tint(accentColor) : .regular,
                            in: .rect(cornerRadius: 12)
                        )
                }

                // Filled dot when has slots and not selected
                if hasSlots && !isSelected {
                    Circle()
                        .fill(accentColor)
                        .frame(width: 6, height: 6)
                        .offset(x: -4, y: 4)
                }
            }
        }
        .buttonStyle(.plain)
        .animation(.spring(response: 0.3), value: isSelected)
    }

    // MARK: - Copy Sheet

    private var copySheet: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        copyTargetDays = Set(isoWeekDays.map(\.0).filter { $0 != selectedDay })
                    } label: {
                        Label("Copy to All Days", systemImage: "calendar")
                            .foregroundStyle(accentColor)
                    }
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
                }

                Section("Select Days") {
                    ForEach(isoWeekDays, id: \.0) { dayNum, label in
                        if dayNum != selectedDay {
                            Button {
                                if copyTargetDays.contains(dayNum) {
                                    copyTargetDays.remove(dayNum)
                                } else {
                                    copyTargetDays.insert(dayNum)
                                }
                            } label: {
                                HStack {
                                    Text(fullDayName(dayNum)).foregroundStyle(.primary)
                                    Spacer()
                                    Image(systemName: copyTargetDays.contains(dayNum)
                                          ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(copyTargetDays.contains(dayNum)
                                                         ? accentColor : Color.secondary)
                                }
                                .padding(.vertical, 6)
                            }
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
                        }
                    }
                }
            }
            .navigationTitle("Copy \(fullDayName(selectedDay)) Slots")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { showCopySheet = false }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Apply") {
                        withAnimation(.spring(response: 0.3)) {
                            for day in copyTargetDays {
                                let existing = Set((rulesByDay[day] ?? []).map { "\($0.startTime)-\($0.endTime)" })
                                for rule in rulesForDay where !existing.contains("\(rule.startTime)-\(rule.endTime)") {
                                    rulesByDay[day, default: []].append(
                                        SlotRule(dayOfWeek: day, startTime: rule.startTime, endTime: rule.endTime)
                                    )
                                }
                                rulesByDay[day]?.sort { $0.startTime < $1.startTime }
                            }
                        }
                        copyTargetDays = []
                        showCopySheet = false
                    }
                    .fontWeight(.semibold)
                    .disabled(copyTargetDays.isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func addRule() {
        let df = DateFormatter(); df.dateFormat = "HH:mm"
        let rule = SlotRule(dayOfWeek: selectedDay,
                            startTime: df.string(from: newStart),
                            endTime:   df.string(from: newEnd))
        withAnimation(.spring(response: 0.3)) {
            rulesByDay[selectedDay, default: []].append(rule)
            rulesByDay[selectedDay]?.sort { $0.startTime < $1.startTime }
        }
        newStart = newEnd
        newEnd = Calendar.current.date(byAdding: .hour, value: 1, to: newEnd) ?? newEnd
    }

    private func submit() async {
        let allRules = rulesByDay.values.flatMap { $0 }
        guard !allRules.isEmpty else { return }
        do {
            try await vm.submitTemplate(rules: allRules, effectiveFrom: effectiveFrom)
            dismiss()
        } catch {
            submitError = error.localizedDescription
            showSubmitError = true
        }
    }

    private func prefillFromActiveTemplate() {
        guard let template = vm.activeTemplate ?? vm.latestTemplate else { return }
        rulesByDay = Dictionary(grouping: template.slotRules, by: \.dayOfWeek)
    }
}

// MARK: - Helpers

private func fullDayName(_ iso: Int) -> String {
    ["Monday","Tuesday","Wednesday","Thursday","Friday","Saturday","Sunday"][max(0, iso - 1)]
}
