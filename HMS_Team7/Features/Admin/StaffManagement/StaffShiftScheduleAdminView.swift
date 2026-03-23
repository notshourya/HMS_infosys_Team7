
//
//  StaffShiftScheduleView.swift
//  HMS_Team7
//
//  Dedicated view for admin to manage shifts for nurses, lab staff, and pharmacy staff.
//

import SwiftUI

struct StaffShiftScheduleAdminView: View {
    let member: StaffRow
    @ObservedObject var vm: StaffManagementViewModel

    @State private var shifts: [StaffShift] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showAddSheet = false

    // Edit state
    @State private var editingShift: StaffShift?

    private let accentColor: Color = .teal

    var body: some View {
        VStack(spacing: 16) {
            Button {
                showAddSheet = true
            } label: {
                Label("Add Shift", systemImage: "plus.circle.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background {
                        Capsule()
                            .fill(accentColor.opacity(0.15))
                            .overlay(
                                Capsule()
                                    .strokeBorder(accentColor.opacity(0.3), lineWidth: 1)
                            )
                    }
            }
            .buttonStyle(.plain)

            // Shifts List
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Upcoming Shifts", systemImage: "calendar.badge.clock")
                        .font(.subheadline.bold())
                        .foregroundStyle(.secondary)
                    Spacer()
                    if isLoading {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("\(shifts.count) total")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }

                if isLoading && shifts.isEmpty {
                    ProgressView()
                        .frame(maxWidth: .infinity, minHeight: 100)
                } else if shifts.isEmpty {
                    emptyShiftsView
                } else {
                    shiftsList
                }
            }
            .padding(16)
            .glassCard()
        }
        .task {
            await loadShifts()
        }
        .refreshable {
            await loadShifts()
        }
        .sheet(item: $editingShift) { shift in
            EditShiftSheet(
                shift: shift,
                allShifts: shifts,
                onSave: {
                    Task { await loadShifts() }
                },
                vm: vm,
                member: member
            )
        }
        .sheet(isPresented: $showAddSheet) {
            AddShiftSheet(
                member: member,
                allShifts: shifts,
                vm: vm,
                onSave: { Task { await loadShifts() } }
            )
        }
    }

    // MARK: - Empty State (unchanged)
    private var emptyShiftsView: some View {
        HStack {
            Spacer()
            VStack(spacing: 8) {
                Image(systemName: "calendar.badge.plus")
                    .font(.system(size: 36))
                    .foregroundStyle(.tertiary)
                Text("No shifts assigned")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                Button {
                    showAddSheet = true
                } label: {
                    Text("Add one")
                        .font(.caption.bold())
                        .foregroundStyle(accentColor)
                }
            }
            .padding(.vertical, 24)
            Spacer()
        }
    }

    // MARK: - Shifts List (grouped by date)
    private var shiftsList: some View {
        let grouped = Dictionary(grouping: shifts) { shift -> Date in
            Calendar.current.startOfDay(for: shift.shiftDate)
        }
        let sortedDates = grouped.keys.sorted()

        return LazyVStack(alignment: .leading, spacing: 16) {
            ForEach(sortedDates, id: \.self) { date in
                let dayShifts = grouped[date]?.sorted { $0.startTime < $1.startTime } ?? []
                VStack(alignment: .leading, spacing: 6) {
                    Text(date, format: .dateTime.weekday().day().month().year())
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)

                    ForEach(dayShifts) { shift in
                        shiftRow(shift)
                    }
                }
            }
        }
    }

    // MARK: - Shift Row with Edit & Delete
    @ViewBuilder
    private func shiftRow(_ shift: StaffShift) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "clock.fill")
                .font(.caption)
                .foregroundStyle(accentColor)
                .frame(width: 16)

            Text("\(Self.formatTime(shift.startTime)) – \(Self.formatTime(shift.endTime))")
                .font(.subheadline.monospacedDigit())

            Spacer()

            HStack(spacing: 8) {
                Button {
                    editingShift = shift
                } label: {
                    Image(systemName: "pencil")
                        .font(.caption)
                        .foregroundStyle(.blue)
                }
                .buttonStyle(.plain)

                Button(role: .destructive) {
                    Task { await removeShift(id: shift.id) }
                } label: {
                    Image(systemName: "trash")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .background {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.secondary.opacity(0.07))
        }
    }

    // MARK: - Static Helpers (for use in sheets)
    static func formatTime(_ hhmm: String) -> String {
        let formats = ["HH:mm:ss", "HH:mm"]
        let outFormatter = DateFormatter()
        outFormatter.dateFormat = "h:mm a"
        outFormatter.amSymbol = "AM"
        outFormatter.pmSymbol = "PM"

        for format in formats {
            let fmt = DateFormatter()
            fmt.dateFormat = format
            if let date = fmt.date(from: hhmm) {
                return outFormatter.string(from: date)
            }
        }
        return hhmm
    }

    static func isOverlapping(newStart: String, newEnd: String, existingStart: String, existingEnd: String) -> Bool {
        func minutes(from time: String) -> Int? {
            let components = time.split(separator: ":").compactMap { Int($0) }
            guard components.count >= 2 else { return nil }
            return components[0] * 60 + components[1]
        }

        guard let newStartMin = minutes(from: newStart),
              let newEndMin = minutes(from: newEnd),
              let existingStartMin = minutes(from: existingStart),
              let existingEndMin = minutes(from: existingEnd) else {
            return false
        }
        return newStartMin < existingEndMin && newEndMin > existingStartMin
    }

    static func dateFromTimeString(_ time: String) -> Date? {
        let formats = ["HH:mm:ss", "HH:mm"]
        let today = Date()
        for format in formats {
            let fmt = DateFormatter()
            fmt.dateFormat = format
            if let timeDate = fmt.date(from: time) {
                let calendar = Calendar.current
                let components = calendar.dateComponents([.hour, .minute, .second], from: timeDate)
                return calendar.date(bySettingHour: components.hour ?? 0,
                                     minute: components.minute ?? 0,
                                     second: components.second ?? 0,
                                     of: today)
            }
        }
        return nil
    }

    private func timeString(from date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }

    // MARK: - Actions
    private func loadShifts() async {
        isLoading = true
        shifts = (try? await vm.fetchShifts(staffId: member.id)) ?? []
        isLoading = false
    }

    private func removeShift(id: UUID) async {
        if let err = await vm.deleteShift(id: id) {
            errorMessage = err
        } else {
            withAnimation {
                shifts.removeAll { $0.id == id }
            }
        }
    }
}

struct AddShiftSheet: View {
    let member: StaffRow
    let allShifts: [StaffShift]
    @ObservedObject var vm: StaffManagementViewModel
    let onSave: () -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var shiftDate = Date()
    @State private var startTime = Calendar.current.date(from: DateComponents(hour: 9, minute: 0)) ?? Date()
    @State private var endTime = Calendar.current.date(from: DateComponents(hour: 17, minute: 0)) ?? Date()
    @State private var errorMessage: String?
    @State private var isSaving = false
    private let accentColor: Color = .teal

    private var isValid: Bool {
        timeString(from: startTime) < timeString(from: endTime)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    VStack(spacing: 14) {
                        shiftFieldRow(
                            icon: "calendar",
                            title: "Date",
                            selection: $shiftDate,
                            components: .date
                        )
                        shiftFieldRow(
                            icon: "clock",
                            title: "Start Time",
                            selection: $startTime,
                            components: .hourAndMinute
                        )
                        shiftFieldRow(
                            icon: "clock.fill",
                            title: "End Time",
                            selection: $endTime,
                            components: .hourAndMinute
                        )
                    }
                    .padding(16)
                    .glassCard()

                    if let error = errorMessage {
                        ErrorTextView(message: error)
                            .padding(.horizontal, 20)
                    }

                    Button {
                        Task { await save() }
                    } label: {
                        HStack(spacing: 10) {
                            if isSaving {
                                ProgressView().tint(.primary)
                            } else {
                                Image(systemName: "plus.circle.fill")
                                    .foregroundStyle(accentColor.gradient)
                            }
                            Text("Save Shift")
                                .font(.headline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glassProminent)
                    .tint(accentColor)
                    .padding(.horizontal, 20)
                    .disabled(isSaving || !isValid)

                    Spacer(minLength: 40)
                }
                .padding(.top, 10)
                .padding(.horizontal, 20)
            }
            .navigationTitle("Add Shift")
            .navigationBarTitleDisplayMode(.inline)
            .background {
                RadialGradient(
                    colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                    center: .top, startRadius: 10, endRadius: 1000
                )
                .ignoresSafeArea()
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task { await save() }
                    }
                    .disabled(isSaving || !isValid)
                }
            }
        }
    }

    private func save() async {
        let startStr = timeString(from: startTime)
        let endStr = timeString(from: endTime)
        guard startStr < endStr else {
            errorMessage = "End time must be after start time."
            return
        }

        let existingOnSameDay = allShifts.filter {
            Calendar.current.isDate($0.shiftDate, inSameDayAs: shiftDate)
        }
        for other in existingOnSameDay {
            if StaffShiftScheduleAdminView.isOverlapping(newStart: startStr, newEnd: endStr, existingStart: other.startTime, existingEnd: other.endTime) {
                let conflictRange = "\(StaffShiftScheduleAdminView.formatTime(other.startTime)) – \(StaffShiftScheduleAdminView.formatTime(other.endTime))"
                errorMessage = "Overlaps with existing shift (\(conflictRange))."
                return
            }
        }

        isSaving = true
        let result = await vm.addShift(
            staffId: member.id,
            date: shiftDate,
            startTime: startStr,
            endTime: endStr,
            notes: nil
        )
        isSaving = false

        switch result {
        case .success:
            onSave()
            dismiss()
        case .failure(let error):
            errorMessage = error.localizedDescription
        }
    }

    private func timeString(from date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }

    @ViewBuilder
    private func shiftFieldRow(
        icon: String,
        title: String,
        selection: Binding<Date>,
        components: DatePickerComponents
    ) -> some View {
        HStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(accentColor.opacity(0.08))
                    .frame(width: 40, height: 40)
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(accentColor.opacity(0.7))
            }
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.primary)
            Spacer()
            DatePicker("", selection: selection, displayedComponents: components)
                .datePickerStyle(.compact)
                .labelsHidden()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .glassEffect(in: .capsule)
    }
}
struct EditShiftSheet: View {
    let shift: StaffShift
    let allShifts: [StaffShift]
    let onSave: () -> Void
    @ObservedObject var vm: StaffManagementViewModel
    let member: StaffRow

    @Environment(\.dismiss) private var dismiss

    @State private var editDate: Date
    @State private var editStartTime: Date
    @State private var editEndTime: Date
    @State private var errorMessage: String?
    @State private var isSaving = false

    private let accentColor: Color = .teal
    private var isValid: Bool {
        timeString(from: editStartTime) < timeString(from: editEndTime)
    }

    init(shift: StaffShift, allShifts: [StaffShift], onSave: @escaping () -> Void, vm: StaffManagementViewModel, member: StaffRow) {
        self.shift = shift
        self.allShifts = allShifts
        self.onSave = onSave
        self.vm = vm
        self.member = member

        _editDate = State(initialValue: shift.shiftDate)
        _editStartTime = State(initialValue: StaffShiftScheduleAdminView.dateFromTimeString(shift.startTime) ?? Date())
        _editEndTime = State(initialValue: StaffShiftScheduleAdminView.dateFromTimeString(shift.endTime) ?? Date())
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    VStack(spacing: 14) {
                        shiftFieldRow(
                            icon: "calendar",
                            title: "Date",
                            selection: $editDate,
                            components: .date
                        )
                        shiftFieldRow(
                            icon: "clock",
                            title: "Start Time",
                            selection: $editStartTime,
                            components: .hourAndMinute
                        )
                        shiftFieldRow(
                            icon: "clock.fill",
                            title: "End Time",
                            selection: $editEndTime,
                            components: .hourAndMinute
                        )
                    }
                    .padding(16)
                    .glassCard()

                    if let error = errorMessage {
                        ErrorTextView(message: error)
                            .padding(.horizontal, 20)
                    }

                    Button {
                        Task { await save() }
                    } label: {
                        HStack(spacing: 10) {
                            if isSaving {
                                ProgressView().tint(.primary)
                            } else {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(accentColor.gradient)
                            }
                            Text("Save Changes")
                                .font(.headline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glassProminent)
                    .tint(accentColor)
                    .padding(.horizontal, 20)
                    .disabled(isSaving || !isValid)

                    Spacer(minLength: 40)
                }
                .padding(.top, 10)
                .padding(.horizontal, 20)
            }
            .navigationTitle("Edit Shift")
            .navigationBarTitleDisplayMode(.inline)
            .background {
                RadialGradient(
                    colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                    center: .top, startRadius: 10, endRadius: 1000
                )
                .ignoresSafeArea()
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task { await save() }
                    }
                    .disabled(isSaving || !isValid)
                }
            }
        }
    }

    private func save() async {
        // Validate times
        let startStr = timeString(from: editStartTime)
        let endStr = timeString(from: editEndTime)
        guard startStr < endStr else {
            errorMessage = "End time must be after start time."
            return
        }

        // Check overlaps with other shifts (excluding self)
        let otherShifts = allShifts.filter { $0.id != shift.id }
        let existingOnSameDay = otherShifts.filter {
            Calendar.current.isDate($0.shiftDate, inSameDayAs: editDate)
        }
        for other in existingOnSameDay {
            if StaffShiftScheduleAdminView.isOverlapping(newStart: startStr, newEnd: endStr, existingStart: other.startTime, existingEnd: other.endTime) {
                let conflictRange = "\(StaffShiftScheduleAdminView.formatTime(other.startTime)) – \(StaffShiftScheduleAdminView.formatTime(other.endTime))"
                errorMessage = "Overlaps with existing shift (\(conflictRange))."
                return
            }
        }

        isSaving = true
        let result = await vm.updateShift(id: shift.id, staffId: member.id, date: editDate, startTime: startStr, endTime: endStr, notes: nil)
        isSaving = false

        switch result {
        case .success:
            onSave()
            dismiss()
        case .failure(let error):
            errorMessage = error.localizedDescription
        }
    }

    private func timeString(from date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }

    @ViewBuilder
    private func shiftFieldRow(
        icon: String,
        title: String,
        selection: Binding<Date>,
        components: DatePickerComponents
    ) -> some View {
        HStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(accentColor.opacity(0.08))
                    .frame(width: 40, height: 40)
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(accentColor.opacity(0.7))
            }
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.primary)
            Spacer()
            DatePicker("", selection: selection, displayedComponents: components)
                .datePickerStyle(.compact)
                .labelsHidden()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .glassEffect(in: .capsule)
    }
}
