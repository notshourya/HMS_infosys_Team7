//
//  DoctorSlotManagementView.swift
//  HMS
//
//  Hospital Management System — Doctor Availability & Slot Management
//
//  Allows doctors to set weekly availability schedule,
//  view booked/available slots, block time, and manage their calendar.
//

import SwiftUI

struct DoctorSlotManagementView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService
    @Environment(\.dismiss) private var dismiss

    @State private var selectedDay: Weekday = .monday
    @State private var schedule: [Weekday: [TimeSlotEntry]] = [:]
    @State private var showAddSlot: Bool = false
    @State private var newSlotStart: String = "9:00 AM"
    @State private var newSlotEnd: String = "9:30 AM"
    @State private var isSaving: Bool = false
    @State private var showSaved: Bool = false
    @State private var didLoadSchedule = false

    private let accentColor: Color = .teal

    // MARK: - Body

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // Day selector
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Weekday.allCases, id: \.self) { day in
                                Button {
                                    withAnimation(.spring(response: 0.3)) {
                                        selectedDay = day
                                    }
                                } label: {
                                    VStack(spacing: 4) {
                                        Text(day.shortName)
                                            .font(.caption2.bold())
                                        Text(day.initial)
                                            .font(.title3.bold())
                                    }
                                    .frame(width: 50, height: 60)
                                    .foregroundStyle(selectedDay == day ? .white : .primary)
                                    .background {
                                        if selectedDay == day {
                                            RoundedRectangle(cornerRadius: 14)
                                                .glassEffect(.clear.tint(accentColor), in: .rect(cornerRadius: 14))
                                        } else {
                                            RoundedRectangle(cornerRadius: 14)
                                                .glassEffect(in: .rect(cornerRadius: 14))
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0)

                    // Availability info
                    let daySlots = schedule[selectedDay] ?? []
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(selectedDay.fullName)")
                                .font(.title3.bold())
                            Text("\(daySlots.count) time slot\(daySlots.count == 1 ? "" : "s") configured")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            showAddSlot = true
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "plus.circle.fill")
                                Text("Add Slot")
                                    .font(.caption.bold())
                            }
                        }
                        .buttonStyle(.bordered)
                        .tint(accentColor)
                    }
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0.05)

                    // Slot list
                    if daySlots.isEmpty {
                        EmptyStateView(
                            icon: "calendar.badge.plus",
                            title: "No Slots",
                            message: "No availability set for \(selectedDay.fullName). Tap 'Add Slot' to create one.",
                            color: accentColor
                        )
                        .padding(.horizontal, 20)
                        .animateOnAppear(delay: 0.1)
                    } else {
                        VStack(spacing: 10) {
                            ForEach(Array(daySlots.enumerated()), id: \.element.id) { index, slot in
                                slotRow(slot, dayIndex: selectedDay)
                                    .animateOnAppear(delay: 0.1 + Double(index) * 0.05)
                            }
                        }
                        .padding(.horizontal, 20)
                    }

                    // Quick presets
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: "Quick Presets", icon: "wand.and.stars")
                            .padding(.horizontal, 20)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                presetButton("Morning Only", icon: "sunrise.fill", color: .orange) {
                                    applyPreset(.morning)
                                }
                                presetButton("Afternoon Only", icon: "sun.max.fill", color: .yellow) {
                                    applyPreset(.afternoon)
                                }
                                presetButton("Full Day", icon: "clock.fill", color: .blue) {
                                    applyPreset(.fullDay)
                                }
                                presetButton("Clear All", icon: "trash", color: .red) {
                                    withAnimation(.spring(response: 0.3)) {
                                        schedule[selectedDay] = []
                                    }
                                }
                            }
                            .padding(.horizontal, 20)
                        }
                    }
                    .animateOnAppear(delay: 0.2)

                    // Save button
                    Button {
                        Task { await saveSchedule() }
                    } label: {
                        HStack {
                            if isSaving {
                                ProgressView().tint(.white)
                            } else if showSaved {
                                Image(systemName: "checkmark.circle.fill")
                                Text("Saved!")
                            } else {
                                Image(systemName: "square.and.arrow.down")
                                Text("Save Schedule")
                            }
                        }
                        .font(.headline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glassProminent)
                    .tint(showSaved ? Color.green.gradient : accentColor.gradient)
                    .disabled(isSaving)
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0.25)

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
            .navigationTitle("Manage Availability")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showAddSlot) {
                addSlotSheet
            }
            .onAppear {
                if !didLoadSchedule {
                    didLoadSchedule = true
                    schedule = loadDoctorSchedule()
                }
            }
        }
    }

    // MARK: - Slot Row

    @ViewBuilder
    private func slotRow(_ slot: TimeSlotEntry, dayIndex: Weekday) -> some View {
        HStack(spacing: 14) {
            VStack(spacing: 2) {
                Text(slot.startTime)
                    .font(.caption.bold().monospacedDigit())
                Text(slot.endTime)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .frame(width: 65)

            Rectangle()
                .fill(slot.isBlocked ? Color.red.gradient : accentColor.gradient)
                .frame(width: 3)
                .clipShape(Capsule())

            VStack(alignment: .leading, spacing: 4) {
                Text(slot.isBlocked ? "Blocked" : "Available")
                    .font(.subheadline.bold())
                    .foregroundStyle(slot.isBlocked ? .red : accentColor)
                Text(slot.durationText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            // Toggle block
            Button {
                withAnimation(.spring(response: 0.3)) {
                    toggleBlock(slot, day: dayIndex)
                }
            } label: {
                Image(systemName: slot.isBlocked ? "lock.fill" : "lock.open.fill")
                    .foregroundStyle(slot.isBlocked ? .red : .green)
            }

            // Delete
            Button {
                withAnimation(.spring(response: 0.3)) {
                    removeSlot(slot, day: dayIndex)
                }
            } label: {
                Image(systemName: "trash")
                    .foregroundStyle(.red.opacity(0.7))
            }
        }
        .padding(14)
        .glassCard()
    }

    // MARK: - Add Slot Sheet

    private var addSlotSheet: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Spacer()

                VStack(spacing: 16) {
                    Image(systemName: "clock.badge.plus")
                        .font(.system(size: 48))
                        .foregroundStyle(accentColor.gradient)

                    Text("Add Time Slot")
                        .font(.title2.bold())

                    Text("Add an availability slot for \(selectedDay.fullName)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                VStack(spacing: 16) {
                    // Start time picker
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Start Time")
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                        Picker("Start Time", selection: $newSlotStart) {
                            ForEach(allTimeOptions, id: \.self) { time in
                                Text(time).tag(time)
                            }
                        }
                        .pickerStyle(.wheel)
                        .frame(height: 100)
                    }

                    // End time picker
                    VStack(alignment: .leading, spacing: 4) {
                        Text("End Time")
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                        Picker("End Time", selection: $newSlotEnd) {
                            ForEach(allTimeOptions, id: \.self) { time in
                                Text(time).tag(time)
                            }
                        }
                        .pickerStyle(.wheel)
                        .frame(height: 100)
                    }
                }
                .padding(.horizontal, 20)

                Button {
                    addSlot()
                    showAddSlot = false
                } label: {
                    HStack {
                        Image(systemName: "plus.circle.fill")
                        Text("Add Slot")
                            .font(.headline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .buttonStyle(.glassProminent)
                .tint(accentColor.gradient)
                .padding(.horizontal, 20)

                Spacer()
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
            .navigationTitle("Add Slot")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { showAddSlot = false }
                }
            }
        }
    }

    // MARK: - Preset Button

    @ViewBuilder
    private func presetButton(_ title: String, icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .foregroundStyle(color.gradient)
                Text(title)
                    .font(.caption.bold())
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .glassEffect(in: .capsule)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Actions

    private func addSlot() {
        let slot = TimeSlotEntry(
            startTime: newSlotStart,
            endTime: newSlotEnd,
            isBlocked: false
        )
        withAnimation(.spring(response: 0.3)) {
            if schedule[selectedDay] == nil {
                schedule[selectedDay] = []
            }
            schedule[selectedDay]?.append(slot)
            schedule[selectedDay]?.sort { $0.startTime < $1.startTime }
        }
    }

    private func removeSlot(_ slot: TimeSlotEntry, day: Weekday) {
        schedule[day]?.removeAll { $0.id == slot.id }
    }

    private func toggleBlock(_ slot: TimeSlotEntry, day: Weekday) {
        if let index = schedule[day]?.firstIndex(where: { $0.id == slot.id }) {
            schedule[day]?[index].isBlocked.toggle()
        }
    }

    private func applyPreset(_ preset: SchedulePreset) {
        withAnimation(.spring(response: 0.3)) {
            schedule[selectedDay] = preset.slots
        }
    }

    private func saveSchedule() async {
        isSaving = true

        // Convert to the availability format: [String: [[String]]]
        var scheduleDict: [String: [[String]]] = [:]
        for (day, slots) in schedule {
            let pairs = slots.filter { !$0.isBlocked }.map { [$0.startTime, $0.endTime] }
            if !pairs.isEmpty {
                scheduleDict[day.rawValue] = pairs
            }
        }

        // Save to the doctor record in dataStore
        if let doctorId = auth.currentUserId,
           let index = dataStore.doctors.firstIndex(where: { $0.id == doctorId }) {
            dataStore.doctors[index].availabilitySchedule = scheduleDict
        }

        try? await Task.sleep(nanoseconds: 500_000_000)
        isSaving = false

        withAnimation(.spring(response: 0.3)) {
            showSaved = true
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            withAnimation { showSaved = false }
        }
    }

    // MARK: - Static Helpers

    private let allTimeOptions: [String] = {
        var times: [String] = []
        for hour in 8...17 {
            for minute in stride(from: 0, to: 60, by: 30) {
                let h = hour > 12 ? hour - 12 : hour
                let ampm = hour >= 12 ? "PM" : "AM"
                times.append(String(format: "%d:%02d %@", h, minute, ampm))
            }
        }
        return times
    }()

    static func defaultSchedule() -> [Weekday: [TimeSlotEntry]] {
        var sched: [Weekday: [TimeSlotEntry]] = [:]
        for day in Weekday.allCases {
            if day == .sunday {
                sched[day] = []
            } else {
                sched[day] = SchedulePreset.fullDay.slots
            }
        }
        return sched
    }

    /// Load the doctor's saved availability, or fall back to defaults
    private func loadDoctorSchedule() -> [Weekday: [TimeSlotEntry]] {
        guard let doctorId = auth.currentUserId,
              let doctor = dataStore.doctors.first(where: { $0.id == doctorId }),
              let saved = doctor.availabilitySchedule, !saved.isEmpty else {
            return Self.defaultSchedule()
        }

        var result: [Weekday: [TimeSlotEntry]] = [:]
        for day in Weekday.allCases {
            if let pairs = saved[day.rawValue] {
                result[day] = pairs.compactMap { pair in
                    guard pair.count == 2 else { return nil }
                    return TimeSlotEntry(startTime: pair[0], endTime: pair[1], isBlocked: false)
                }
            } else {
                result[day] = []
            }
        }
        return result
    }
}

// MARK: - Supporting Types

enum Weekday: String, CaseIterable {
    case monday, tuesday, wednesday, thursday, friday, saturday, sunday

    var shortName: String {
        switch self {
        case .monday: "MON"
        case .tuesday: "TUE"
        case .wednesday: "WED"
        case .thursday: "THU"
        case .friday: "FRI"
        case .saturday: "SAT"
        case .sunday: "SUN"
        }
    }

    var initial: String {
        String(shortName.prefix(1))
    }

    var fullName: String {
        rawValue.capitalized
    }
}

struct TimeSlotEntry: Identifiable {
    let id = UUID()
    var startTime: String
    var endTime: String
    var isBlocked: Bool

    var durationText: String {
        "30 min slot"
    }
}

enum SchedulePreset {
    case morning
    case afternoon
    case fullDay

    var slots: [TimeSlotEntry] {
        switch self {
        case .morning:
            return [
                TimeSlotEntry(startTime: "9:00 AM", endTime: "9:30 AM", isBlocked: false),
                TimeSlotEntry(startTime: "9:30 AM", endTime: "10:00 AM", isBlocked: false),
                TimeSlotEntry(startTime: "10:00 AM", endTime: "10:30 AM", isBlocked: false),
                TimeSlotEntry(startTime: "10:30 AM", endTime: "11:00 AM", isBlocked: false),
                TimeSlotEntry(startTime: "11:00 AM", endTime: "11:30 AM", isBlocked: false),
                TimeSlotEntry(startTime: "11:30 AM", endTime: "12:00 PM", isBlocked: false),
            ]
        case .afternoon:
            return [
                TimeSlotEntry(startTime: "2:00 PM", endTime: "2:30 PM", isBlocked: false),
                TimeSlotEntry(startTime: "2:30 PM", endTime: "3:00 PM", isBlocked: false),
                TimeSlotEntry(startTime: "3:00 PM", endTime: "3:30 PM", isBlocked: false),
                TimeSlotEntry(startTime: "3:30 PM", endTime: "4:00 PM", isBlocked: false),
                TimeSlotEntry(startTime: "4:00 PM", endTime: "4:30 PM", isBlocked: false),
                TimeSlotEntry(startTime: "4:30 PM", endTime: "5:00 PM", isBlocked: false),
            ]
        case .fullDay:
            return SchedulePreset.morning.slots + [
                TimeSlotEntry(startTime: "12:00 PM", endTime: "12:30 PM", isBlocked: false),
            ] + SchedulePreset.afternoon.slots
        }
    }
}

// MARK: - Preview

#Preview {
    DoctorSlotManagementView()
        .environmentObject(HMSDataStore())
        .environmentObject(AuthService())
}
