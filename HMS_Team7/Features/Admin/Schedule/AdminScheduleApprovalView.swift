//
//  AdminScheduleApprovalView.swift
//  HMS_Team7
//
//  Admin — Phase 3: Doctor Schedule Approval UI
//  • AdminScheduleViewModel — fetches pending template count + per-doctor data
//  • DoctorScheduleAdminView — embedded in StaffDetailView for doctors
//  • TemplateReviewSheet — approve / return for edit / reject
//  • MinHoursEditorSheet — set weekly_min_hours per doctor
//  • AdminPendingTemplatesBadge — overview card showing pending count
//

import SwiftUI
import Combine

// MARK: - Admin Schedule ViewModel

@MainActor
final class AdminScheduleViewModel: ObservableObject {

    // MARK: Published
    @Published var pendingTemplateCount: Int = 0
    @Published var templates: [DoctorWeeklyTemplate] = []
    @Published var minHoursPerWeek: Int = 40
    @Published var slots: [DoctorSlot] = []
    @Published var isLoading  = false
    @Published var isSaving   = false
    @Published var errorMessage: String?
    @Published var successMessage: String?

    private var token: String = ""

    // MARK: Load Pending Count (for overview badge)

    func loadPendingCount(token: String) async {
        self.token = token
        guard let baseURL = SupabaseConfig.url else { return }
        var comps = URLComponents(
            url: baseURL.appendingPathComponent("rest").appendingPathComponent("v1")
                        .appendingPathComponent("doctor_weekly_templates"),
            resolvingAgainstBaseURL: false
        )
        comps?.queryItems = [
            URLQueryItem(name: "status", value: "eq.pending"),
            URLQueryItem(name: "select", value: "id"),
            URLQueryItem(name: "limit",  value: "200")
        ]
        guard let url = comps?.url else { return }
        var req = URLRequest(url: url)
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let (data, _) = try? await URLSession.shared.data(for: req),
           let arr = try? JSONDecoder().decode([[String: String]].self, from: data) {
            pendingTemplateCount = arr.count
        }
    }

    // MARK: Load For a Specific Doctor

    func loadForDoctor(token: String, doctorId: UUID) async {
        self.token = token
        isLoading = true
        defer { isLoading = false }
        async let t = fetchTemplates(token: token, doctorId: doctorId)
        async let m = fetchMinHours(token: token, doctorId: doctorId)
        async let s = fetchRecentSlots(token: token, doctorId: doctorId)
        templates        = (try? await t) ?? []
        minHoursPerWeek  = (try? await m) ?? 40
        slots            = (try? await s) ?? []
    }

    func reload(doctorId: UUID) async {
        await loadForDoctor(token: token, doctorId: doctorId)
    }

    // MARK: Approve

    func approveTemplate(_ template: DoctorWeeklyTemplate) async {
        guard let baseURL = SupabaseConfig.url else { return }
        isSaving = true
        defer { isSaving = false }
        errorMessage = nil

        // 1. PATCH status → approved
        do {
            var comps = URLComponents(
                url: baseURL.appendingPathComponent("rest").appendingPathComponent("v1")
                            .appendingPathComponent("doctor_weekly_templates"),
                resolvingAgainstBaseURL: false
            )
            comps?.queryItems = [URLQueryItem(name: "id", value: "eq.\(template.id.uuidString.lowercased())")]
            guard let url = comps?.url else { return }
            var req = URLRequest(url: url)
            req.httpMethod = "PATCH"
            req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.httpBody = try JSONSerialization.data(withJSONObject: ["status": "approved"])
            let (_, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                errorMessage = "Failed to update template status."
                return
            }
        } catch {
            errorMessage = error.localizedDescription; return
        }

        // 2. Call generate_slots_for_template RPC
        do {
            let rpcURL = baseURL
                .appendingPathComponent("rest").appendingPathComponent("v1")
                .appendingPathComponent("rpc").appendingPathComponent("generate_slots_for_template")
            var req = URLRequest(url: rpcURL)
            req.httpMethod = "POST"
            req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.httpBody = try JSONSerialization.data(
                withJSONObject: ["p_template_id": template.id.uuidString.lowercased()]
            )
            let (data, rpcResponse) = try await URLSession.shared.data(for: req)
            if let http = rpcResponse as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                let msg = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
                errorMessage = "Template approved but slot generation failed: \(msg)"
                return
            }
        } catch {
            errorMessage = "Template approved but slot generation failed: \(error.localizedDescription)"
            return
        }

        // 3. Optimistic local update
        if let idx = templates.firstIndex(where: { $0.id == template.id }) {
            templates[idx].status = .approved
        }
        pendingTemplateCount = max(0, pendingTemplateCount - 1)
        successMessage = "Template approved — slots generated successfully."
    }

    // MARK: Reject / Return for Edit

    func rejectTemplate(_ template: DoctorWeeklyTemplate, notes: String) async {
        await updateStatus(template, to: .rejected, notes: notes)
    }

    func returnTemplate(_ template: DoctorWeeklyTemplate, notes: String) async {
        await updateStatus(template, to: .modified, notes: notes)
    }

    private func updateStatus(_ template: DoctorWeeklyTemplate, to status: TemplateStatus, notes: String) async {
        guard let baseURL = SupabaseConfig.url else { return }
        isSaving = true
        defer { isSaving = false }
        errorMessage = nil

        var comps = URLComponents(
            url: baseURL.appendingPathComponent("rest").appendingPathComponent("v1")
                        .appendingPathComponent("doctor_weekly_templates"),
            resolvingAgainstBaseURL: false
        )
        comps?.queryItems = [URLQueryItem(name: "id", value: "eq.\(template.id.uuidString.lowercased())")]
        guard let url = comps?.url else { return }

        var payload: [String: Any] = ["status": status.rawValue]
        if !notes.isEmpty { payload["admin_notes"] = notes }

        var req = URLRequest(url: url)
        req.httpMethod = "PATCH"
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else { return }
        req.httpBody = body

        if let (_, response) = try? await URLSession.shared.data(for: req),
           let http = response as? HTTPURLResponse,
           (200...299).contains(http.statusCode) {
            if let idx = templates.firstIndex(where: { $0.id == template.id }) {
                templates[idx].status = status
                templates[idx].adminNotes = notes.isEmpty ? nil : notes
            }
            if status == .rejected {
                pendingTemplateCount = max(0, pendingTemplateCount - 1)
            }
            successMessage = status == .rejected ? "Template rejected." : "Template returned for edits."
        } else {
            errorMessage = "Failed to update template."
        }
    }

    // MARK: Update Weekly Min Hours

    func updateMinHours(_ hours: Int, doctorId: UUID) async {
        guard let baseURL = SupabaseConfig.url else { return }
        isSaving = true
        defer { isSaving = false }
        errorMessage = nil

        var comps = URLComponents(
            url: baseURL.appendingPathComponent("rest").appendingPathComponent("v1")
                        .appendingPathComponent("doctor_accounts"),
            resolvingAgainstBaseURL: false
        )
        comps?.queryItems = [URLQueryItem(name: "user_id", value: "eq.\(doctorId.uuidString.lowercased())")]
        guard let url = comps?.url else { return }

        var req = URLRequest(url: url)
        req.httpMethod = "PATCH"
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["weekly_min_hours": hours])

        if let (_, response) = try? await URLSession.shared.data(for: req),
           let http = response as? HTTPURLResponse,
           (200...299).contains(http.statusCode) {
            minHoursPerWeek = hours
            successMessage = "Minimum hours updated to \(hours)h/week."
        } else {
            errorMessage = "Failed to update minimum hours."
        }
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
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, _) = try await URLSession.shared.data(for: req)
        return (try? adminHMSDecoder().decode([DoctorWeeklyTemplate].self, from: data)) ?? []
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
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, _) = try await URLSession.shared.data(for: req)
        if let arr = try? JSONDecoder().decode([[String: Int]].self, from: data),
           let first = arr.first, let h = first["weekly_min_hours"] { return h }
        return 40
    }

    private func fetchRecentSlots(token: String, doctorId: UUID) async throws -> [DoctorSlot] {
        guard let baseURL = SupabaseConfig.url else { return [] }
        let dfDate = DateFormatter()
        dfDate.dateFormat = "yyyy-MM-dd"
        dfDate.timeZone = TimeZone(secondsFromGMT: 0)
        let today   = dfDate.string(from: Date())
        let horizon = dfDate.string(from: Calendar.current.date(byAdding: .day, value: 14, to: Date())!)
        var comps = URLComponents(
            url: baseURL.appendingPathComponent("rest").appendingPathComponent("v1")
                        .appendingPathComponent("doctor_slots"),
            resolvingAgainstBaseURL: false
        )
        comps?.queryItems = [
            URLQueryItem(name: "doctor_id", value: "eq.\(doctorId.uuidString.lowercased())"),
            URLQueryItem(name: "slot_date", value: "gte.\(today)"),
            URLQueryItem(name: "slot_date", value: "lte.\(horizon)"),
            URLQueryItem(name: "order",     value: "slot_date.asc,start_time.asc"),
            URLQueryItem(name: "limit",     value: "100")
        ]
        guard let url = comps?.url else { return [] }
        var req = URLRequest(url: url)
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, _) = try await URLSession.shared.data(for: req)
        return (try? adminHMSDecoder().decode([DoctorSlot].self, from: data)) ?? []
    }
}

// MARK: - Custom Decoder (date-only + ISO8601)

private func adminHMSDecoder() -> JSONDecoder {
    let d = JSONDecoder()
    d.dateDecodingStrategy = .custom { dec in
        let c = try dec.singleValueContainer()
        let s = try c.decode(String.self)
        if s.count == 10 {
            let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"; df.timeZone = .current
            if let date = df.date(from: s) { return date }
        }
        let isoFull = ISO8601DateFormatter()
        isoFull.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = isoFull.date(from: s) { return date }
        let iso = ISO8601DateFormatter()
        if let date = iso.date(from: s) { return date }
        throw DecodingError.dataCorruptedError(in: c, debugDescription: "Cannot parse date: \(s)")
    }
    return d
}

// MARK: - Time Formatter

private func adminFormatTime(_ timeStr: String) -> String {
    let fmt1 = DateFormatter(); fmt1.dateFormat = "HH:mm:ss"
    let fmt2 = DateFormatter(); fmt2.dateFormat = "HH:mm"
    let out  = DateFormatter(); out.dateFormat  = "h:mm a"
    if let d = fmt1.date(from: timeStr) { return out.string(from: d) }
    if let d = fmt2.date(from: timeStr) { return out.string(from: d) }
    return timeStr
}

// MARK: - Admin Pending Templates Badge (Overview)

struct AdminPendingTemplatesBadge: View {
    let count: Int

    var body: some View {
        HStack(spacing: 14) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: "calendar.badge.clock")
                    .font(.title2)
                    .foregroundStyle(Color.orange.gradient)
                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.red))
                        .offset(x: 10, y: -6)
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Schedule Requests")
                    .font(.subheadline.bold())
                Text(count == 0 ? "No pending requests" : "\(count) pending review")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(count > 0 ? "Review" : "All Clear")
                .font(.caption.bold())
                .foregroundStyle(count > 0 ? Color.orange : Color.green)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    Capsule().fill((count > 0 ? Color.orange : Color.green).opacity(0.12))
                )
        }
        .padding(14)
        .glassCard()
    }
}

// MARK: - Doctor Schedule Admin View (embedded in StaffDetailView)

struct DoctorScheduleAdminView: View {
    let doctorId: UUID
    @EnvironmentObject var auth: AuthService
    @StateObject private var vm = AdminScheduleViewModel()

    @State private var showReview: DoctorWeeklyTemplate? = nil
    @State private var showMinHoursEditor = false

    private let accentColor: Color = .teal

    private var pendingTemplate: DoctorWeeklyTemplate? {
        vm.templates.first { $0.status == .pending }
    }

    private var activeTemplate: DoctorWeeklyTemplate? {
        vm.templates.first { $0.status == .approved }
    }

    var body: some View {
        Group {
            if vm.isLoading && vm.templates.isEmpty {
                ProgressView("Loading schedule…")
                    .padding(.top, 40)
                    .frame(maxWidth: .infinity)
            } else {
                scheduleContent
            }
        }
        .task {
            await vm.loadForDoctor(token: auth.currentAccessToken ?? "", doctorId: doctorId)
        }
        .sheet(item: $showReview) { template in
            TemplateReviewSheet(template: template, vm: vm, doctorId: doctorId)
        }
        .sheet(isPresented: $showMinHoursEditor) {
            MinHoursEditorSheet(currentHours: vm.minHoursPerWeek, doctorId: doctorId, vm: vm)
        }
    }

    // MARK: Content

    @ViewBuilder
    private var scheduleContent: some View {
        VStack(spacing: 14) {

            // Minimum Hours
            minHoursCard

            // Success / Error feedback
            if let suc = vm.successMessage {
                Label(suc, systemImage: "checkmark.circle.fill")
                    .font(.caption.bold())
                    .foregroundStyle(.green)
                    .padding(.horizontal, 4)
            }
            if let err = vm.errorMessage {
                Label(err, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.bold())
                    .foregroundStyle(.red)
                    .padding(.horizontal, 4)
            }

            // Pending request
            if let pending = pendingTemplate {
                pendingCard(pending)
            }

            // Active template
            if let active = activeTemplate {
                activeTemplateCard(active)
            }

            // Historical (rejected / modified)
            let others = vm.templates.filter { $0.status != .pending && $0.status != .approved }
            if !others.isEmpty {
                historicalCard(others)
            }

            // Empty state
            if vm.templates.isEmpty && !vm.isLoading {
                VStack(spacing: 10) {
                    Image(systemName: "calendar.badge.exclamationmark")
                        .font(.system(size: 36))
                        .foregroundStyle(.secondary)
                    Text("No schedule submitted yet")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 20)
            }

            // Slot activity
            if !vm.slots.isEmpty {
                slotActivityCard
            }
        }
    }

    // MARK: Min Hours Card

    @ViewBuilder
    private var minHoursCard: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Label("Minimum Weekly Hours", systemImage: "clock.fill")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                HStack(alignment: .bottom, spacing: 4) {
                    Text("\(vm.minHoursPerWeek)")
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .foregroundStyle(accentColor)
                    Text("hrs/week")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 4)
                }
            }
            Spacer()
            Button {
                showMinHoursEditor = true
            } label: {
                Label("Edit", systemImage: "pencil.circle.fill")
                    .font(.caption.bold())
            }
            .buttonStyle(.bordered)
            .tint(accentColor)
        }
        .padding(16)
        .glassCard()
    }

    // MARK: Pending Request Card

    @ViewBuilder
    private func pendingCard(_ template: DoctorWeeklyTemplate) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Pending Review", systemImage: TemplateStatus.pending.icon)
                    .font(.subheadline.bold())
                    .foregroundStyle(TemplateStatus.pending.color)
                Spacer()
                Text(relDate(template.createdAt))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Text("\(template.slotRules.count) slot rules · \(String(format: "%.1f", template.computedWeeklyHours))h/week")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                Button {
                    showReview = template
                } label: {
                    Label("Review", systemImage: "doc.text.magnifyingglass")
                        .font(.caption.bold())
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(accentColor)

                Button {
                    Task { await vm.approveTemplate(template) }
                } label: {
                    if vm.isSaving {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        Label("Approve", systemImage: "checkmark.circle.fill")
                            .font(.caption.bold())
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .disabled(vm.isSaving)
            }
        }
        .padding(16)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(TemplateStatus.pending.color.opacity(0.5), lineWidth: 1.5)
        )
        .glassCard()
    }

    // MARK: Active Template Card

    @ViewBuilder
    private func activeTemplateCard(_ template: DoctorWeeklyTemplate) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Active Schedule", systemImage: TemplateStatus.approved.icon)
                    .font(.subheadline.bold())
                    .foregroundStyle(TemplateStatus.approved.color)
                Spacer()
                Text(String(format: "%.1fh/wk", template.computedWeeklyHours))
                    .font(.caption.bold())
                    .foregroundStyle(TemplateStatus.approved.color)
            }

            Divider()

            let byDay = Dictionary(grouping: template.slotRules) { $0.dayOfWeek }
            ForEach(Array(byDay.keys.sorted()), id: \.self) { day in
                let rules = byDay[day]!
                HStack(alignment: .top, spacing: 12) {
                    Text(rules[0].dayName)
                        .font(.caption.bold())
                        .frame(width: 72, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(rules) { rule in
                            Text("\(adminFormatTime(rule.startTime)) – \(adminFormatTime(rule.endTime))")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Text(String(format: "%.1fh", rules.reduce(0) { $0 + $1.durationHours }))
                        .font(.caption2.bold())
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(16)
        .glassCard()
    }

    // MARK: Historical Templates

    @ViewBuilder
    private func historicalCard(_ others: [DoctorWeeklyTemplate]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Previous Requests")
                .font(.caption.bold())
                .foregroundStyle(.secondary)

            ForEach(others.prefix(3)) { template in
                HStack {
                    Image(systemName: template.status.icon)
                        .foregroundStyle(template.status.color)
                        .font(.caption)
                    Text(template.status.displayName)
                        .font(.caption.bold())
                        .foregroundStyle(template.status.color)
                    Spacer()
                    Text(relDate(template.createdAt))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(template.status.color.opacity(0.07))
                }
            }
        }
        .padding(16)
        .glassCard()
    }

    // MARK: Slot Activity Card

    @ViewBuilder
    private var slotActivityCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Slot Activity — Next 14 Days", systemImage: "calendar.day.timeline.left")
                .font(.subheadline.bold())

            HStack(spacing: 10) {
                slotPill(count: vm.slots.filter { $0.status == .available }.count, label: "Available", color: .green)
                slotPill(count: vm.slots.filter { $0.status == .booked }.count,    label: "Booked",    color: .blue)
                slotPill(count: vm.slots.filter { $0.status == .blocked }.count,   label: "Blocked",   color: .red)
            }
        }
        .padding(16)
        .glassCard()
    }

    @ViewBuilder
    private func slotPill(count: Int, label: String, color: Color) -> some View {
        VStack(spacing: 4) {
            Text("\(count)")
                .font(.title3.bold().monospacedDigit())
                .foregroundStyle(color)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background { RoundedRectangle(cornerRadius: 10).fill(color.opacity(0.08)) }
    }

    private func relDate(_ date: Date) -> String {
        RelativeDateTimeFormatter().localizedString(for: date, relativeTo: Date())
    }
}

// MARK: - Minimum Hours Editor Sheet

struct MinHoursEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    let currentHours: Int
    let doctorId: UUID
    @ObservedObject var vm: AdminScheduleViewModel

    @State private var hours: Int

    private let accentColor: Color = .teal

    init(currentHours: Int, doctorId: UUID, vm: AdminScheduleViewModel) {
        self.currentHours = currentHours
        self.doctorId = doctorId
        self.vm = vm
        _hours = State(initialValue: currentHours)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 32) {
                Spacer()

                VStack(spacing: 8) {
                    Text("\(hours)")
                        .font(.system(size: 72, weight: .bold, design: .rounded))
                        .foregroundStyle(accentColor.gradient)
                    Text("hours / week minimum")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Stepper("", value: $hours, in: 4...80, step: 2)
                    .labelsHidden()
                    .padding(.horizontal, 80)

                Text("Doctors will see a warning when blocking slots would put them below this threshold.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)

                Spacer()

                Button {
                    Task {
                        await vm.updateMinHours(hours, doctorId: doctorId)
                        dismiss()
                    }
                } label: {
                    HStack(spacing: 8) {
                        if vm.isSaving {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: "checkmark.circle.fill")
                        }
                        Text("Save")
                            .font(.headline.bold())
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(accentColor)
                .controlSize(.large)
                .padding(.horizontal, 24)
                .disabled(vm.isSaving)
                .padding(.bottom, 32)
            }
            .navigationTitle("Minimum Hours")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(.red)
                }
            }
        }
    }
}

// MARK: - Template Review Sheet

struct TemplateReviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    let template: DoctorWeeklyTemplate
    @ObservedObject var vm: AdminScheduleViewModel
    let doctorId: UUID

    @State private var adminNotes: String = ""
    @State private var pendingAction: ReviewAction? = nil
    @State private var showConfirm = false

    private let accentColor: Color = .teal

    enum ReviewAction { case approve, reject, returnForEdit }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {

                    // Header
                    VStack(spacing: 8) {
                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.system(size: 44))
                            .foregroundStyle(accentColor.gradient)

                        HStack(spacing: 8) {
                            Image(systemName: template.status.icon)
                                .foregroundStyle(template.status.color)
                            Text(template.status.displayName)
                                .font(.caption.bold())
                                .foregroundStyle(template.status.color)
                            Text("·")
                                .foregroundStyle(.tertiary)
                            Text(String(format: "%.1fh/week", template.computedWeeklyHours))
                                .font(.caption.bold())
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background { Capsule().fill(template.status.color.opacity(0.10)) }
                    }
                    .padding(.top, 10)

                    // Slot rules
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("Slot Rules")
                                .font(.subheadline.bold())
                            Spacer()
                            Text("\(template.slotRules.count) slots")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        let byDay = Dictionary(grouping: template.slotRules) { $0.dayOfWeek }
                        ForEach(Array(byDay.keys.sorted()), id: \.self) { day in
                            let rules = byDay[day]!
                            VStack(alignment: .leading, spacing: 6) {
                                Text(rules[0].dayName)
                                    .font(.caption.bold())
                                    .foregroundStyle(.secondary)
                                ForEach(rules) { rule in
                                    HStack {
                                        Image(systemName: "clock")
                                            .font(.caption2)
                                            .foregroundStyle(.teal)
                                        Text("\(adminFormatTime(rule.startTime)) – \(adminFormatTime(rule.endTime))")
                                            .font(.subheadline.monospacedDigit())
                                        Spacer()
                                        Text(String(format: "%.1fh", rule.durationHours))
                                            .font(.caption.bold())
                                            .foregroundStyle(.secondary)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background { RoundedRectangle(cornerRadius: 8).fill(Color.teal.opacity(0.06)) }
                                }
                            }
                        }
                    }
                    .padding(16)
                    .glassCard()
                    .padding(.horizontal, 20)

                    // Effective from
                    if let effectiveFrom = template.effectiveFrom {
                        HStack {
                            Label("Effective from", systemImage: "calendar")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(effectiveFrom, format: .dateTime.day().month(.wide).year())
                                .font(.caption.bold())
                        }
                        .padding(14)
                        .glassCard()
                        .padding(.horizontal, 20)
                    }

                    // Existing admin notes
                    if let notes = template.adminNotes, !notes.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("Previous Admin Notes", systemImage: "note.text")
                                .font(.caption.bold())
                                .foregroundStyle(.secondary)
                            Text(notes)
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                        }
                        .padding(14)
                        .glassCard()
                        .padding(.horizontal, 20)
                    }

                    // Admin notes input
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Admin Notes (optional)")
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                        TextEditor(text: $adminNotes)
                            .frame(minHeight: 90)
                            .padding(10)
                            .background { RoundedRectangle(cornerRadius: 12).fill(Color(.systemGray6)) }
                    }
                    .padding(.horizontal, 20)

                    // Action buttons
                    VStack(spacing: 10) {
                        Button {
                            pendingAction = .approve
                            showConfirm = true
                        } label: {
                            Label("Approve & Generate Slots", systemImage: "checkmark.circle.fill")
                                .font(.headline.bold())
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.green)
                        .controlSize(.large)
                        .disabled(vm.isSaving)

                        Button {
                            pendingAction = .returnForEdit
                            showConfirm = true
                        } label: {
                            Label("Return for Edit", systemImage: "arrow.uturn.backward.circle.fill")
                                .font(.headline.bold())
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(.blue)
                        .controlSize(.large)
                        .disabled(vm.isSaving)

                        Button {
                            pendingAction = .reject
                            showConfirm = true
                        } label: {
                            Label("Reject", systemImage: "xmark.circle.fill")
                                .font(.headline.bold())
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(.red)
                        .controlSize(.large)
                        .disabled(vm.isSaving)
                    }
                    .padding(.horizontal, 20)

                    if let err = vm.errorMessage {
                        Text(err).font(.caption).foregroundStyle(.red).padding(.horizontal, 20)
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
            .navigationTitle("Review Schedule")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(.red)
                }
                if vm.isSaving {
                    ToolbarItem(placement: .topBarTrailing) {
                        ProgressView()
                    }
                }
            }
            .alert(alertTitle, isPresented: $showConfirm) {
                Button(alertConfirmLabel, role: pendingAction == .reject ? .destructive : .none) {
                    Task { await performAction() }
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text(alertMessage)
            }
        }
    }

    private var alertTitle: String {
        switch pendingAction {
        case .approve:       return "Approve Schedule?"
        case .reject:        return "Reject Schedule?"
        case .returnForEdit: return "Return for Edits?"
        case nil:            return ""
        }
    }

    private var alertConfirmLabel: String {
        switch pendingAction {
        case .approve:       return "Approve"
        case .reject:        return "Reject"
        case .returnForEdit: return "Return"
        case nil:            return "OK"
        }
    }

    private var alertMessage: String {
        switch pendingAction {
        case .approve:
            return "This will approve the template and generate concrete slots for the next 8 weeks."
        case .reject:
            return "The doctor will be notified that their schedule was rejected."
        case .returnForEdit:
            return "The doctor will be asked to revise their schedule based on your notes."
        case nil:
            return ""
        }
    }

    private func performAction() async {
        switch pendingAction {
        case .approve:       await vm.approveTemplate(template)
        case .reject:        await vm.rejectTemplate(template, notes: adminNotes)
        case .returnForEdit: await vm.returnTemplate(template, notes: adminNotes)
        case nil:            break
        }
        if vm.errorMessage == nil { dismiss() }
    }
}
