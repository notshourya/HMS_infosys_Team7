//
//  DoctorSlotManagementView.swift
//  HMS_Team7
//
//  Doctor Schedule Management — Phase 2
//  • Propose / edit a recurring weekly slot template (sent to admin for approval)
//  • View concrete approved slots week-by-week
//  • Block / unblock individual slots (with below-minimum-hours warning)
//

import SwiftUI
import Combine

// MARK: - ViewModel

@MainActor
final class DoctorScheduleViewModel: ObservableObject {

    // MARK: Published state
    @Published var templates: [DoctorWeeklyTemplate] = []
    @Published var slots: [DoctorSlot] = []
    @Published var minHoursPerWeek: Int = 40
    @Published var isLoading = false
    @Published var isSaving = false
    @Published var errorMessage: String?
    @Published var successMessage: String?

    // MARK: Private
    private var doctorId: UUID?
    private var accessToken: String?

    // MARK: Computed

    var activeTemplate: DoctorWeeklyTemplate? {
        templates.first { $0.status == .approved }
    }

    var pendingTemplate: DoctorWeeklyTemplate? {
        templates.first { $0.status == .pending }
    }

    /// Most recent template of any status — used for display
    var latestTemplate: DoctorWeeklyTemplate? { templates.first }

    func availableHours(for weekStart: Date) -> Double {
        let cal = Calendar.current
        guard let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart) else { return 0 }
        return slots.filter {
            $0.slotDate >= weekStart && $0.slotDate < weekEnd && $0.status == .available
        }.reduce(0) { $0 + $1.durationHours }
    }

    func slots(for date: Date) -> [DoctorSlot] {
        Calendar.current.isDate(date, inSameDayAs: Date()) == false || true
            ? slots.filter { Calendar.current.isDate($0.slotDate, inSameDayAs: date) }
                   .sorted { $0.startTime < $1.startTime }
            : []
    }

    // MARK: Load

    func load(token: String, doctorId: UUID) async {
        self.accessToken = token
        self.doctorId = doctorId
        isLoading = true
        defer { isLoading = false }

        async let t = fetchTemplates(token: token, doctorId: doctorId)
        async let s = fetchSlots(token: token, doctorId: doctorId)
        async let m = fetchMinHours(token: token, doctorId: doctorId)

        templates        = (try? await t) ?? []
        slots            = (try? await s) ?? []
        minHoursPerWeek  = (try? await m) ?? 40
    }

    func reload() async {
        guard let token = accessToken, let doctorId = doctorId else { return }
        await load(token: token, doctorId: doctorId)
    }

    // MARK: Submit Template

    func submitTemplate(rules: [SlotRule], effectiveFrom: Date) async throws {
        guard let token = accessToken,
              let doctorId = doctorId,
              let baseURL = SupabaseConfig.url else { throw URLError(.badURL) }

        isSaving = true
        defer { isSaving = false }

        let totalHours = rules.reduce(0) { $0 + $1.durationHours }
        let encoder = JSONEncoder()
        let rulesData = try encoder.encode(rules)
        guard let rulesJSON = try JSONSerialization.jsonObject(with: rulesData) as? [[String: Any]] else {
            throw URLError(.cannotDecodeRawData)
        }

        let dfDate = DateFormatter()
        dfDate.dateFormat = "yyyy-MM-dd"
        dfDate.timeZone = TimeZone(secondsFromGMT: 0)

        let payload: [String: Any] = [
            "doctor_id":          doctorId.uuidString.lowercased(),
            "slot_rules":         rulesJSON,
            "total_weekly_hours": totalHours,
            "status":             "pending",
            "effective_from":     dfDate.string(from: effectiveFrom)
        ]

        let url = baseURL
            .appendingPathComponent("rest")
            .appendingPathComponent("v1")
            .appendingPathComponent("doctor_weekly_templates")

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)",       forHTTPHeaderField: "Authorization")
        req.setValue("application/json",      forHTTPHeaderField: "Content-Type")
        req.setValue("application/json",      forHTTPHeaderField: "Accept")
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (_, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else { throw URLError(.badServerResponse) }

        await reload()
    }

    // MARK: Block / Unblock

    func blockSlot(_ slot: DoctorSlot, reason: String?) async throws {
        guard let token = accessToken, let baseURL = SupabaseConfig.url else { throw URLError(.badURL) }

        let url = baseURL
            .appendingPathComponent("rest").appendingPathComponent("v1")
            .appendingPathComponent("rpc").appendingPathComponent("block_doctor_slot")

        var params: [String: Any] = ["p_slot_id": slot.id.uuidString.lowercased()]
        if let r = reason, !r.isEmpty { params["p_reason"] = r }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)",  forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.httpBody = try JSONSerialization.data(withJSONObject: params)

        let (_, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else { throw URLError(.badServerResponse) }

        if let idx = slots.firstIndex(where: { $0.id == slot.id }) {
            slots[idx].status = .blocked
            slots[idx].blockedReason = reason
        }
    }

    func unblockSlot(_ slot: DoctorSlot) async throws {
        guard let token = accessToken, let baseURL = SupabaseConfig.url else { throw URLError(.badURL) }

        var comps = URLComponents(
            url: baseURL.appendingPathComponent("rest").appendingPathComponent("v1")
                        .appendingPathComponent("doctor_slots"),
            resolvingAgainstBaseURL: false
        )
        comps?.queryItems = [URLQueryItem(name: "id", value: "eq.\(slot.id.uuidString.lowercased())")]
        guard let url = comps?.url else { throw URLError(.badURL) }

        var req = URLRequest(url: url)
        req.httpMethod = "PATCH"
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)",  forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "status": "available",
            "blocked_reason": NSNull()
        ])

        let (_, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else { throw URLError(.badServerResponse) }

        if let idx = slots.firstIndex(where: { $0.id == slot.id }) {
            slots[idx].status = .available
            slots[idx].blockedReason = nil
        }
    }

    // MARK: Helpers

    /// True if blocking this slot would drop this week's available hours below minHoursPerWeek
    func wouldDropBelowMin(blocking slot: DoctorSlot) -> Bool {
        let cal = Calendar.current
        guard let weekStart = cal.date(
            from: cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: slot.slotDate)
        ) else { return false }
        let current = availableHours(for: weekStart)
        return (current - slot.durationHours) < Double(minHoursPerWeek)
    }

    // MARK: Private Fetch

    private func fetchTemplates(token: String, doctorId: UUID) async throws -> [DoctorWeeklyTemplate] {
        guard let baseURL = SupabaseConfig.url else { return [] }
        var comps = URLComponents(
            url: baseURL.appendingPathComponent("rest").appendingPathComponent("v1")
                        .appendingPathComponent("doctor_weekly_templates"),
            resolvingAgainstBaseURL: false
        )
        comps?.queryItems = [
            URLQueryItem(name: "doctor_id", value: "eq.\(doctorId.uuidString.lowercased())"),
            URLQueryItem(name: "order",     value: "created_at.desc"),
            URLQueryItem(name: "limit",     value: "10")
        ]
        guard let url = comps?.url else { return [] }
        var req = URLRequest(url: url)
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)",  forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, _) = try await URLSession.shared.data(for: req)
        return (try? hmsDecoder().decode([DoctorWeeklyTemplate].self, from: data)) ?? []
    }

    private func fetchSlots(token: String, doctorId: UUID) async throws -> [DoctorSlot] {
        guard let baseURL = SupabaseConfig.url else { return [] }
        let dfDate = DateFormatter()
        dfDate.dateFormat = "yyyy-MM-dd"
        dfDate.timeZone = TimeZone(secondsFromGMT: 0)
        let today   = dfDate.string(from: Date())
        let horizon = dfDate.string(from: Calendar.current.date(byAdding: .day, value: 56, to: Date())!)

        var comps = URLComponents(
            url: baseURL.appendingPathComponent("rest").appendingPathComponent("v1")
                        .appendingPathComponent("doctor_slots"),
            resolvingAgainstBaseURL: false
        )
        comps?.queryItems = [
            URLQueryItem(name: "doctor_id",  value: "eq.\(doctorId.uuidString.lowercased())"),
            URLQueryItem(name: "slot_date",  value: "gte.\(today)"),
            URLQueryItem(name: "slot_date",  value: "lte.\(horizon)"),
            URLQueryItem(name: "order",      value: "slot_date.asc,start_time.asc"),
            URLQueryItem(name: "limit",      value: "500")
        ]
        guard let url = comps?.url else { return [] }
        var req = URLRequest(url: url)
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)",  forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, _) = try await URLSession.shared.data(for: req)
        return (try? hmsDecoder().decode([DoctorSlot].self, from: data)) ?? []
    }

    private func fetchMinHours(token: String, doctorId: UUID) async throws -> Int {
        guard let baseURL = SupabaseConfig.url else { return 40 }
        var comps = URLComponents(
            url: baseURL.appendingPathComponent("rest").appendingPathComponent("v1")
                        .appendingPathComponent("doctor_accounts"),
            resolvingAgainstBaseURL: false
        )
        comps?.queryItems = [
            URLQueryItem(name: "user_id", value: "eq.\(doctorId.uuidString.lowercased())"),
            URLQueryItem(name: "select",  value: "weekly_min_hours"),
            URLQueryItem(name: "limit",   value: "1")
        ]
        guard let url = comps?.url else { return 40 }
        var req = URLRequest(url: url)
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)",  forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, _) = try await URLSession.shared.data(for: req)
        if let arr = try? JSONDecoder().decode([[String: Int]].self, from: data),
           let first = arr.first, let h = first["weekly_min_hours"] { return h }
        return 40
    }
}

// MARK: - Supabase JSON Decoder (handles DATE-only strings)

private func hmsDecoder() -> JSONDecoder {
    let d = JSONDecoder()
    d.dateDecodingStrategy = .custom { dec in
        let c = try dec.singleValueContainer()
        let s = try c.decode(String.self)
        // Date-only "yyyy-MM-dd" → local timezone midnight
        if s.count == 10 {
            let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"
            df.timeZone = .current
            if let date = df.date(from: s) { return date }
        }
        // Full ISO8601 with fractional seconds
        let isoFull = ISO8601DateFormatter()
        isoFull.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = isoFull.date(from: s) { return date }
        // Standard ISO8601
        let iso = ISO8601DateFormatter()
        if let date = iso.date(from: s) { return date }
        throw DecodingError.dataCorruptedError(in: c, debugDescription: "Cannot parse date: \(s)")
    }
    return d
}

// MARK: - Main Sheet

struct DoctorSlotManagementView: View {
    @EnvironmentObject var auth: AuthService
    @Environment(\.dismiss) private var dismiss

    @StateObject private var vm = DoctorScheduleViewModel()
    @State private var selectedTab: ScheduleTab = .template
    @State private var showTemplateBuilder = false
    @State private var slotsSelectedDay: Date = Calendar.current.startOfDay(for: Date())

    private let accentColor: Color = .teal

    enum ScheduleTab: String, CaseIterable {
        case template = "Template"
        case slots    = "My Slots"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // Tab picker
                    Picker("Tab", selection: $selectedTab) {
                        ForEach(ScheduleTab.allCases, id: \.self) { t in
                            Text(t.rawValue).tag(t)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0)

                    if vm.isLoading {
                        ProgressView("Loading schedule…").padding(.top, 40)
                    } else {
                        Group {
                            switch selectedTab {
                            case .template: templateTab
                            case .slots:    slotsTab
                            }
                        }
                        .transition(.opacity)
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
            .navigationTitle("My Schedule")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .alert("Error", isPresented: Binding(
                get: { vm.errorMessage != nil },
                set: { if !$0 { vm.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { vm.errorMessage = nil }
            } message: {
                Text(vm.errorMessage ?? "")
            }
            .sheet(isPresented: $showTemplateBuilder, onDismiss: {
                Task { await vm.reload() }
            }) {
                TemplateBuilderSheet(vm: vm)
                    .environmentObject(auth)
            }
            .task {
                guard let token = auth.currentAccessToken,
                      let id = auth.currentUserId else { return }
                await vm.load(token: token, doctorId: id)
            }
        }
    }

    // MARK: - Template Tab

    @ViewBuilder
    private var templateTab: some View {
        // Status card
        TemplateStatusCard(template: vm.latestTemplate, minHours: vm.minHoursPerWeek)
            .padding(.horizontal, 20)
            .animateOnAppear(delay: 0.05)

        // Admin notes
        if let notes = vm.latestTemplate?.adminNotes, !notes.isEmpty {
            HStack(spacing: 10) {
                Image(systemName: "person.badge.key.fill")
                    .foregroundStyle(Color.blue)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Admin Note").font(.caption.bold()).foregroundStyle(.secondary)
                    Text(notes).font(.subheadline)
                }
                Spacer()
            }
            .padding(14)
            .glassCard()
            .padding(.horizontal, 20)
            .animateOnAppear(delay: 0.1)
        }

        // Rules summary
        if let template = vm.activeTemplate ?? vm.latestTemplate {
            TemplateRulesCard(template: template)
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0.15)
        } else {
            // No template yet
            VStack(spacing: 10) {
                Image(systemName: "calendar.badge.plus")
                    .font(.system(size: 40))
                    .foregroundStyle(accentColor.gradient)
                Text("No Template Yet").font(.headline)
                Text("Propose your recurring weekly schedule for admin approval.")
                    .font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
            }
            .padding(.top, 20)
            .animateOnAppear(delay: 0.1)
        }

        // Edit / propose button
        let canEdit = vm.pendingTemplate == nil
        Button {
            showTemplateBuilder = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: canEdit ? "pencil.and.list.clipboard" : "clock.fill")
                    .foregroundStyle(canEdit ? AnyShapeStyle(accentColor.gradient) : AnyShapeStyle(Color.secondary))
                Text(canEdit ? "Edit & Submit New Template" : "Pending Review — Edit After Response")
                    .font(.headline.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
        }
        .controlSize(.large)
        .buttonStyle(.glassProminent)
        .tint(canEdit ? accentColor : .secondary)
        .disabled(!canEdit)
        .padding(.horizontal, 20)
        .animateOnAppear(delay: 0.2)
    }

    // MARK: - Slots Tab

    @ViewBuilder
    private var slotsTab: some View {
        WeekSlotsSectionView(vm: vm, selectedDay: $slotsSelectedDay)
    }
}

// MARK: - Template Status Card

struct TemplateStatusCard: View {
    let template: DoctorWeeklyTemplate?
    let minHours: Int

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill((template?.status.color ?? Color.secondary).opacity(0.15))
                    .frame(width: 48, height: 48)
                Image(systemName: template?.status.icon ?? "clock.fill")
                    .foregroundStyle((template?.status.color ?? Color.secondary).gradient)
                    .font(.title3)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(template?.status.displayName ?? "No Template")
                    .font(.headline)
                if let t = template {
                    Text(String(format: "%.1f hrs/week proposed · min %d hrs", t.totalWeeklyHours, minHours))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Min \(minHours) hrs/week required")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            if let t = template {
                Text(t.status.displayName)
                    .font(.caption2.bold())
                    .foregroundStyle(t.status.color)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(t.status.color.opacity(0.12)))
            }
        }
        .padding(16)
        .glassCard()
    }
}

// MARK: - Template Rules Card

struct TemplateRulesCard: View {
    let template: DoctorWeeklyTemplate
    private let accentColor: Color = .teal

    @State private var isExpanded = false

    private var rulesByDay: [(Int, [SlotRule])] {
        let grouped = Dictionary(grouping: template.slotRules) { $0.dayOfWeek }
        return (1...7).compactMap { day in
            guard let rules = grouped[day], !rules.isEmpty else { return nil }
            return (day, rules.sorted { $0.startTime < $1.startTime })
        }
    }

    private var totalSlots: Int { template.slotRules.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Tappable header
            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack {
                    Image(systemName: "calendar.badge.clock")
                        .foregroundStyle(accentColor)
                    Text("Weekly Pattern")
                        .font(.subheadline.bold())
                    Spacer()
                    Text("\(totalSlots) slot\(totalSlots == 1 ? "" : "s")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .padding(16)
            }
            .buttonStyle(.plain)

            if isExpanded {
                Divider().padding(.horizontal, 16)

                VStack(alignment: .leading, spacing: 12) {
                    if rulesByDay.isEmpty {
                        Text("No slot rules defined.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 16)
                    } else {
                        ForEach(rulesByDay, id: \.0) { day, rules in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(dayName(day))
                                    .font(.caption.bold())
                                    .foregroundStyle(.secondary)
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
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            if day != rulesByDay.last?.0 { Divider() }
                        }
                    }
                }
                .padding(16)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .glassCard()
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: isExpanded)
    }

    private func dayName(_ iso: Int) -> String {
        ["Monday","Tuesday","Wednesday","Thursday","Friday","Saturday","Sunday"][max(0, iso - 1)]
    }
}

// MARK: - Week Slots Section

struct WeekSlotsSectionView: View {
    @EnvironmentObject var auth: AuthService
    @ObservedObject var vm: DoctorScheduleViewModel
    @Binding var selectedDay: Date

    @State private var blockTarget: DoctorSlot?
    @State private var blockReason: String = ""
    @State private var showBlockConfirm = false

    private let accentColor: Color = .teal
    private var selectedSlots: [DoctorSlot] { vm.slots(for: selectedDay) }

    var body: some View {
        VStack(spacing: 12) {
            if vm.slots.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "calendar.badge.exclamationmark")
                        .font(.system(size: 36)).foregroundStyle(.secondary)
                    Text("No slots yet").font(.headline)
                    Text("Submit and get a template approved to see slots here.")
                        .font(.caption).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center).padding(.horizontal, 30)
                }
                .padding(.top, 20)
            } else if selectedSlots.isEmpty {
                Text("No slots for this day.")
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
            } else {
                DaySlotSectionView(
                    date: selectedDay,
                    slots: selectedSlots,
                    minHoursWarning: { vm.wouldDropBelowMin(blocking: $0) },
                    onBlock: { slot in
                        blockTarget = slot
                        blockReason = ""
                        showBlockConfirm = true
                    },
                    onUnblock: { slot in
                        Task {
                            do { try await vm.unblockSlot(slot) }
                            catch { vm.errorMessage = error.localizedDescription }
                        }
                    }
                )
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0.05)
            }
        }
        .alert("Block Slot", isPresented: $showBlockConfirm, presenting: blockTarget) { slot in
            TextField("Reason (optional)", text: $blockReason)
            Button("Block", role: .destructive) {
                Task {
                    do { try await vm.blockSlot(slot, reason: blockReason.isEmpty ? nil : blockReason) }
                    catch { vm.errorMessage = error.localizedDescription }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { slot in
            if vm.wouldDropBelowMin(blocking: slot) {
                Text("Blocking this slot will bring your weekly availability below the required \(vm.minHoursPerWeek) hours. You can still proceed.")
            } else {
                Text("Block \(formatTime(slot.startTime)) – \(formatTime(slot.endTime)) on \(slot.slotDate.formatted(date: .abbreviated, time: .omitted))?")
            }
        }
    }
}

// MARK: - Hours Gauge Pill

struct HoursGaugePill: View {
    let available: Double
    let minimum: Double

    private var fraction: Double { minimum > 0 ? min(available / minimum, 1.0) : 1.0 }
    private var isBelow: Bool { available < minimum }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: isBelow ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(isBelow ? Color.orange : Color.green)

            VStack(alignment: .leading, spacing: 2) {
                Text(String(format: "%.1f / %.0f hrs available", available, minimum))
                    .font(.caption.bold())
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.secondary.opacity(0.2))
                        Capsule()
                            .fill((isBelow ? Color.orange : Color.green).gradient)
                            .frame(width: geo.size.width * fraction)
                    }
                }
                .frame(height: 6)
            }

            Text(isBelow ? "Below min" : "On track")
                .font(.caption2.bold())
                .foregroundStyle(isBelow ? Color.orange : Color.green)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 4)
    }
}

// MARK: - Day Slot Section

private struct DaySlotSectionView: View {
    let date: Date
    let slots: [DoctorSlot]
    let minHoursWarning: (DoctorSlot) -> Bool
    let onBlock: (DoctorSlot) -> Void
    let onUnblock: (DoctorSlot) -> Void

    private let accentColor: Color = .teal

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Day header
            HStack {
                Text(date.formatted(.dateTime.weekday(.wide)))
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Text(date.formatted(.dateTime.month().day()))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(slots.filter { $0.status == .available }.count) available")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            ForEach(slots) { slot in
                HStack(spacing: 12) {
                    // Time column
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(formatTime(slot.startTime))
                            .font(.caption.bold().monospacedDigit())
                        Text(formatTime(slot.endTime))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .frame(width: 70, alignment: .trailing)

                    // Status bar
                    Rectangle()
                        .fill(slot.status.color.gradient)
                        .frame(width: 3)
                        .clipShape(Capsule())

                    // Info
                    VStack(alignment: .leading, spacing: 2) {
                        Text(slot.status.displayName)
                            .font(.subheadline.bold())
                            .foregroundStyle(slot.status.color)
                        if let reason = slot.blockedReason, !reason.isEmpty {
                            Text(reason).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        } else {
                            Text(String(format: "%.1f hr", slot.durationHours))
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }

                    Spacer()

                    // Block / Unblock
                    if slot.status == .available {
                        Button {
                            onBlock(slot)
                        } label: {
                            Image(systemName: minHoursWarning(slot) ? "lock.trianglebadge.exclamationmark.fill" : "lock.open.fill")
                                .foregroundStyle(minHoursWarning(slot) ? Color.orange : Color.secondary)
                        }
                    } else if slot.status == .blocked {
                        Button {
                            onUnblock(slot)
                        } label: {
                            Image(systemName: "lock.fill")
                                .foregroundStyle(Color.red)
                        }
                    } else {
                        Image(systemName: slot.status == .booked ? "person.fill.checkmark" : "checkmark.seal.fill")
                            .foregroundStyle(slot.status.color)
                    }
                }
                .padding(12)
                .glassCard()
            }
        }
    }
}

// MARK: - Template Builder Sheet

struct TemplateBuilderSheet: View {
    @EnvironmentObject var auth: AuthService
    @ObservedObject var vm: DoctorScheduleViewModel
    @Environment(\.dismiss) private var dismiss

    // Builder state: rules keyed by ISO day (1=Mon…7=Sun)
    @State private var rulesByDay: [Int: [SlotRule]] = [:]
    @State private var selectedDay: Int = 1
    @State private var showAddSlot = false
    @State private var newStart = Date.today9AM
    @State private var newEnd   = Date.today10AM
    @State private var effectiveFrom: Date = nextMonday()
    @State private var submitError: String?
    @State private var showSubmitError = false

    private let accentColor: Color = .teal
    private let isoWeekDays: [(Int, String)] = [
        (1,"Mon"),(2,"Tue"),(3,"Wed"),(4,"Thu"),(5,"Fri"),(6,"Sat"),(7,"Sun")
    ]

    private var rulesForDay: [SlotRule] {
        rulesByDay[selectedDay] ?? []
    }

    private var totalHours: Double {
        rulesByDay.values.flatMap { $0 }.reduce(0) { $0 + $1.durationHours }
    }

    private var isBelowMin: Bool { totalHours < Double(vm.minHoursPerWeek) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {

                    // Day selector
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(isoWeekDays, id: \.0) { dayNum, label in
                                let count = (rulesByDay[dayNum] ?? []).count
                                Button {
                                    withAnimation(.spring(response: 0.3)) { selectedDay = dayNum }
                                } label: {
                                    VStack(spacing: 4) {
                                        Text(label)
                                            .font(.caption2.bold())
                                        Text("\(count)")
                                            .font(.title3.bold())
                                        if count > 0 {
                                            Circle().fill(accentColor).frame(width: 5, height: 5)
                                        } else {
                                            Circle().fill(Color.clear).frame(width: 5, height: 5)
                                        }
                                    }
                                    .frame(width: 52, height: 64)
                                    .foregroundStyle(selectedDay == dayNum ? .white : .primary)
                                    .background {
                                        if selectedDay == dayNum {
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

                    // Day header + add button
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(fullDayName(selectedDay)).font(.title3.bold())
                            Text("\(rulesForDay.count) slot\(rulesForDay.count == 1 ? "" : "s")")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            newStart = Date.today9AM; newEnd = Date.today10AM
                            showAddSlot = true
                        } label: {
                            Label("Add Slot", systemImage: "plus.circle.fill")
                                .font(.caption.bold())
                        }
                        .buttonStyle(.bordered)
                        .tint(accentColor)
                    }
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0.05)

                    // Rules list
                    if rulesForDay.isEmpty {
                        Text("No slots for \(fullDayName(selectedDay)). Tap Add Slot.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 20)
                    } else {
                        VStack(spacing: 8) {
                            ForEach(rulesForDay) { rule in
                                HStack(spacing: 12) {
                                    Rectangle()
                                        .fill(accentColor.gradient)
                                        .frame(width: 3, height: 36).clipShape(Capsule())
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(formatTime(rule.startTime)) – \(formatTime(rule.endTime))")
                                            .font(.subheadline.bold().monospacedDigit())
                                        Text(String(format: "%.1f hr", rule.durationHours))
                                            .font(.caption2).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button {
                                        withAnimation(.spring(response: 0.3)) {
                                            rulesByDay[selectedDay]?.removeAll { $0.id == rule.id }
                                        }
                                    } label: {
                                        Image(systemName: "trash").foregroundStyle(.red.opacity(0.7))
                                    }
                                }
                                .padding(12)
                                .glassCard()
                            }
                        }
                        .padding(.horizontal, 20)
                    }

                    // Total hours summary
                    HoursGaugePill(available: totalHours, minimum: Double(vm.minHoursPerWeek))
                        .padding(.horizontal, 20)
                        .animateOnAppear(delay: 0.1)

                    // Effective from picker
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Effective From (Monday)")
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                        DatePicker("Effective From", selection: $effectiveFrom, in: Date()..., displayedComponents: .date)
                            .datePickerStyle(.compact)
                            .labelsHidden()
                    }
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0.15)

                    // Submit
                    Button {
                        Task { await submit() }
                    } label: {
                        HStack(spacing: 10) {
                            if vm.isSaving {
                                ProgressView().tint(.primary)
                            } else {
                                Image(systemName: "paperplane.fill")
                                    .foregroundStyle(accentColor.gradient)
                            }
                            Text(vm.isSaving ? "Submitting…" : "Submit for Approval")
                                .font(.headline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glassProminent)
                    .tint(accentColor)
                    .disabled(vm.isSaving || totalHours == 0)
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0.2)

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
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(.red)
                }
            }
            .sheet(isPresented: $showAddSlot) {
                addSlotSheet
            }
            .alert("Submission Failed", isPresented: $showSubmitError) {
                Button("OK", role: .cancel) {}
            } message: { Text(submitError ?? "") }
            .onAppear { prefillFromActiveTemplate() }
        }
    }

    // MARK: Add Slot Sheet

    private var addSlotSheet: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Spacer()

                Image(systemName: "clock.badge.plus")
                    .font(.system(size: 48)).foregroundStyle(accentColor.gradient)
                Text("New Time Slot")
                    .font(.title2.bold())
                Text("For \(fullDayName(selectedDay))")
                    .font(.subheadline).foregroundStyle(.secondary)

                VStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Start Time").font(.caption.bold()).foregroundStyle(.secondary)
                        DatePicker("Start", selection: $newStart, displayedComponents: .hourAndMinute)
                            .datePickerStyle(.wheel).labelsHidden().frame(height: 100)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("End Time").font(.caption.bold()).foregroundStyle(.secondary)
                        DatePicker("End", selection: $newEnd, displayedComponents: .hourAndMinute)
                            .datePickerStyle(.wheel).labelsHidden().frame(height: 100)
                    }
                }
                .padding(.horizontal, 20)

                Button {
                    addRule()
                    showAddSlot = false
                } label: {
                    Label("Add Slot", systemImage: "plus.circle.fill")
                        .font(.headline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .buttonStyle(.glassProminent)
                .tint(accentColor)
                .disabled(newEnd <= newStart)
                .padding(.horizontal, 20)

                Spacer()
            }
            .background {
                RadialGradient(colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                               center: .top, startRadius: 10, endRadius: 1000)
                    .ignoresSafeArea()
            }
            .navigationTitle("Add Slot")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { showAddSlot = false }
                        .foregroundStyle(.red)
                }
            }
        }
    }

    // MARK: Actions

    private func addRule() {
        let df = DateFormatter(); df.dateFormat = "HH:mm"
        let rule = SlotRule(dayOfWeek: selectedDay,
                            startTime: df.string(from: newStart),
                            endTime:   df.string(from: newEnd))
        withAnimation(.spring(response: 0.3)) {
            rulesByDay[selectedDay, default: []].append(rule)
            rulesByDay[selectedDay]?.sort { $0.startTime < $1.startTime }
        }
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
        var grouped: [Int: [SlotRule]] = [:]
        for rule in template.slotRules {
            grouped[rule.dayOfWeek, default: []].append(rule)
        }
        rulesByDay = grouped
    }

    private func fullDayName(_ iso: Int) -> String {
        ["Monday","Tuesday","Wednesday","Thursday","Friday","Saturday","Sunday"][max(0, iso - 1)]
    }
}

// MARK: - Weekday enum (kept for calendarHeader compatibility)

enum Weekday: String, CaseIterable {
    case monday, tuesday, wednesday, thursday, friday, saturday, sunday

    var shortName: String {
        switch self {
        case .monday: "MON"; case .tuesday: "TUE"; case .wednesday: "WED"
        case .thursday: "THU"; case .friday: "FRI"; case .saturday: "SAT"
        case .sunday: "SUN"
        }
    }
    var initial: String { String(shortName.prefix(1)) }
    var fullName: String { rawValue.capitalized }
    var isoNumber: Int {
        switch self {
        case .monday: 1; case .tuesday: 2; case .wednesday: 3; case .thursday: 4
        case .friday: 5; case .saturday: 6; case .sunday: 7
        }
    }
}

// MARK: - Shared helpers

/// Format "HH:mm" or "HH:mm:ss" → "9:00 AM"
func formatTime(_ hhmm: String) -> String {
    for fmt in ["HH:mm:ss", "HH:mm"] {
        let df = DateFormatter(); df.dateFormat = fmt
        if let d = df.date(from: hhmm) {
            let out = DateFormatter(); out.dateFormat = "h:mm a"
            return out.string(from: d)
        }
    }
    return hhmm
}

/// Monday of the week at a given offset from today
func mondayOf(weekOffset: Int) -> Date {
    let cal = Calendar.current
    let base = cal.date(byAdding: .weekOfYear, value: weekOffset, to: Date()) ?? Date()
    let weekday = cal.component(.weekday, from: base)          // 1=Sun … 7=Sat
    let daysFromMonday = (weekday + 5) % 7                     // 0=Mon … 6=Sun
    return cal.date(byAdding: .day, value: -daysFromMonday, to: base)!
}

/// Next Monday from today
func nextMonday() -> Date { mondayOf(weekOffset: 1) }

extension Date {
    static var today9AM: Date {
        Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date()) ?? Date()
    }
    static var today10AM: Date {
        Calendar.current.date(bySettingHour: 10, minute: 0, second: 0, of: Date()) ?? Date()
    }
}

// MARK: - Preview

#Preview {
    DoctorSlotManagementView()
        .environmentObject(AuthService())
        .environmentObject(HMSDataStore())
}
