//
//  AdminStaffManagementView.swift
//  HMS
//
//  Hospital Management System — Admin Staff Management
//

import SwiftUI
import Combine
import UniformTypeIdentifiers

// MARK: - Staff Row Model

struct StaffRow: Identifiable {
    let id: UUID
    let email: String
    let fullName: String
    let role: UserRole
    let isActive: Bool
    var employeeCode: String?
    var departmentId: UUID?
    var designation: String?
    var licenseNo: String?

    var initials: String {
        let parts = fullName.split(separator: " ")
        let first = parts.first?.prefix(1) ?? ""
        let last = parts.count > 1 ? parts.last!.prefix(1) : ""
        return "\(first)\(last)".uppercased()
    }
}

// MARK: - Provision Models

struct StaffProvisionPayload {
    var fullName: String
    var email: String
    var role: UserRole
    var designation: String
    var departmentId: UUID?
    var licenseNo: String
    var specialization: String

    var dict: [String: Any] {
        var d: [String: Any] = [
            "full_name": fullName,
            "email": email,
            "role": role.rawValue,
            "designation": designation,
        ]
        if let dept = departmentId { d["department_id"] = dept.uuidString }
        if !licenseNo.isEmpty { d["license_no"] = licenseNo }
        if !specialization.isEmpty { d["specialization"] = specialization }
        return d
    }
}

enum ProvisionResult {
    case success(employeeCode: String, emailSent: Bool)
    case failure(String)
}

struct BulkProvisionResult {
    struct SucceededItem { let email: String; let employeeCode: String; let role: String }
    struct FailedItem { let email: String; let reason: String }
    let succeeded: [SucceededItem]
    let failed: [FailedItem]
}

// MARK: - View Model

@MainActor
class StaffManagementViewModel: ObservableObject {
    @Published var staff: [StaffRow] = []
    @Published var departments: [Department] = []
    @Published var isLoading = false
    @Published var errorMessage: String?

    private var accessToken: String = ""
    weak var authService: AuthService?

    func load(accessToken: String) async {
        self.accessToken = accessToken
        isLoading = true
        errorMessage = nil
        async let staffFetch = fetchStaff()
        async let deptFetch = fetchDepartments()
        let (s, d) = await (staffFetch, deptFetch)
        staff = s
        departments = d
        isLoading = false
    }

    func reload() async {
        guard !accessToken.isEmpty else { return }
        // Refresh token before reloading to avoid stale JWT
        await authService?.refreshSession()
        if let fresh = authService?.currentAccessToken { self.accessToken = fresh }
        await load(accessToken: accessToken)
    }

    func updateToken(_ token: String) {
        self.accessToken = token
    }

    /// Returns a fresh access token, refreshing the session if needed.
    private func freshToken() async -> String {
        await authService?.refreshSession()
        if let fresh = authService?.currentAccessToken, !fresh.isEmpty {
            self.accessToken = fresh
        }
        return accessToken
    }

    // MARK: Fetch Staff

    private func fetchStaff() async -> [StaffRow] {
        guard let base = SupabaseConfig.url else { return [] }

        struct ProfileRow: Decodable {
            let id: UUID
            let email: String
            let role: String
            let full_name: String?
            let is_active: Bool?
        }
        struct StaffAccountRow: Decodable {
            let user_id: UUID
            let employee_code: String?
            let department_id: UUID?
            let designation: String?
            let license_no: String?
        }
        // Role-specific tables just need user_id + department_id override
        struct RoleDeptRow: Decodable {
            let user_id: UUID
            let department_id: UUID?
        }

        func makeReq(_ path: String, queryItems: [URLQueryItem]) -> URLRequest {
            var comps = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
            comps.queryItems = queryItems
            var req = URLRequest(url: comps.url!)
            req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
            req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            return req
        }

        let pReq = makeReq("rest/v1/profiles", queryItems: [
            URLQueryItem(name: "role", value: "in.(doctor,nurse,lab_staff,pharmacy_staff)"),
            URLQueryItem(name: "is_active", value: "eq.true"),
            URLQueryItem(name: "select", value: "id,email,role,full_name,is_active"),
            URLQueryItem(name: "order", value: "full_name.asc"),
        ])
        let saReq = makeReq("rest/v1/staff_accounts", queryItems: [
            URLQueryItem(name: "select", value: "user_id,employee_code,department_id,designation,license_no"),
        ])
        // Fetch department_id from each role-specific table (authoritative after refactor)
        let drReq  = makeReq("rest/v1/doctor_accounts",   queryItems: [URLQueryItem(name: "select", value: "user_id,department_id")])
        let nrReq  = makeReq("rest/v1/nurse_accounts",    queryItems: [URLQueryItem(name: "select", value: "user_id,department_id")])
        let lrReq  = makeReq("rest/v1/lab_accounts",      queryItems: [URLQueryItem(name: "select", value: "user_id,department_id")])
        let prReq  = makeReq("rest/v1/pharmacy_accounts", queryItems: [URLQueryItem(name: "select", value: "user_id,department_id")])

        async let profilesFetch       = URLSession.shared.data(for: pReq)
        async let staffAccountsFetch  = URLSession.shared.data(for: saReq)
        async let doctorDeptFetch     = URLSession.shared.data(for: drReq)
        async let nurseDeptFetch      = URLSession.shared.data(for: nrReq)
        async let labDeptFetch        = URLSession.shared.data(for: lrReq)
        async let pharmDeptFetch      = URLSession.shared.data(for: prReq)

        let profiles: [ProfileRow]
        if let (pData, _) = try? await profilesFetch {
            profiles = (try? JSONDecoder().decode([ProfileRow].self, from: pData)) ?? []
        } else {
            profiles = []
        }

        let staffAccounts: [StaffAccountRow]
        if let (saData, _) = try? await staffAccountsFetch {
            staffAccounts = (try? JSONDecoder().decode([StaffAccountRow].self, from: saData)) ?? []
        } else {
            staffAccounts = []
        }

        func deptMap(_ fetch: (Data, URLResponse)?) -> [UUID: UUID?] {
            guard let (data, _) = fetch,
                  let rows = try? JSONDecoder().decode([RoleDeptRow].self, from: data) else { return [:] }
            return Dictionary(uniqueKeysWithValues: rows.map { ($0.user_id, $0.department_id) })
        }

        let doctorDepts  = deptMap(try? await doctorDeptFetch)
        let nurseDepts   = deptMap(try? await nurseDeptFetch)
        let labDepts     = deptMap(try? await labDeptFetch)
        let pharmDepts   = deptMap(try? await pharmDeptFetch)

        let saMap = Dictionary(grouping: staffAccounts, by: \.user_id).compactMapValues(\.first)

        return profiles.compactMap { row -> StaffRow? in
            guard let role = UserRole(rawValue: row.role), role != .patient, role != .admin else { return nil }
            let account = saMap[row.id]

            // Prefer role-specific table for department_id (authoritative after entity refactor).
            // Fall back to staff_accounts for backward compatibility.
            let roleDeptId: UUID?
            switch role {
            case .doctor:         roleDeptId = doctorDepts[row.id] ?? account?.department_id
            case .nurse:          roleDeptId = nurseDepts[row.id]  ?? account?.department_id
            case .labStaff:       roleDeptId = labDepts[row.id]    ?? account?.department_id
            case .pharmacyStaff:  roleDeptId = pharmDepts[row.id]  ?? account?.department_id
            default:              roleDeptId = account?.department_id
            }

            return StaffRow(
                id: row.id,
                email: row.email,
                fullName: row.full_name ?? row.email,
                role: role,
                isActive: row.is_active ?? true,
                employeeCode: account?.employee_code,
                departmentId: roleDeptId,
                designation: account?.designation,
                licenseNo: account?.license_no
            )
        }
    }

    // MARK: Fetch Departments

    private func fetchDepartments() async -> [Department] {
        guard let base = SupabaseConfig.url else { return [] }
        var comps = URLComponents(url: base.appendingPathComponent("rest/v1/departments"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [
            URLQueryItem(name: "select", value: "id,name,department_type,is_active"),
            URLQueryItem(name: "is_active", value: "eq.true"),
            URLQueryItem(name: "order", value: "name.asc"),
        ]
        var req = URLRequest(url: comps.url!)
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        guard let (data, _) = try? await URLSession.shared.data(for: req) else { return [] }

        struct SimpleDept: Decodable {
            let id: UUID
            let name: String
            let department_type: String?
            let is_active: Bool?
        }
        guard let rows = try? JSONDecoder().decode([SimpleDept].self, from: data) else { return [] }
        return rows.map { row in
            Department(
                id: row.id,
                name: row.name,
                description: nil,
                departmentType: DepartmentType(rawValue: row.department_type ?? "") ?? .medical,
                isActive: row.is_active ?? true,
                symptomKeywords: [],
                createdAt: Date(),
                updatedAt: Date()
            )
        }
    }

    // MARK: Provision Single

    func provision(_ payload: StaffProvisionPayload) async -> ProvisionResult {
        guard let base = SupabaseConfig.url else { return .failure("Not configured") }
        let token = await freshToken()
        let url = base.appendingPathComponent("functions/v1/staff-provision")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["staff": [payload.dict]])
        guard let (data, resp) = try? await URLSession.shared.data(for: req) else { return .failure("Network error") }
        let http = resp as? HTTPURLResponse
        struct Resp: Decodable {
            struct S: Decodable { let email: String; let employee_code: String; let email_sent: Bool? }
            struct F: Decodable { let email: String; let reason: String }
            let succeeded: [S]?
            let failed: [F]?
            let error: String?
        }
        if let r = try? JSONDecoder().decode(Resp.self, from: data) {
            if let e = r.error { return .failure(humanizeServerError(e, status: http?.statusCode)) }
            if let s = r.succeeded?.first { return .success(employeeCode: s.employee_code, emailSent: s.email_sent ?? false) }
            if let f = r.failed?.first { return .failure(humanizeReason(f.reason)) }
        }
        return .failure("Server error (HTTP \(http?.statusCode ?? 0))")
    }

    // MARK: Provision Bulk

    func provisionBulk(_ payloads: [StaffProvisionPayload]) async -> BulkProvisionResult {
        guard let base = SupabaseConfig.url else {
            return BulkProvisionResult(
                succeeded: [],
                failed: payloads.map { BulkProvisionResult.FailedItem(email: $0.email, reason: "Not configured") }
            )
        }
        let token = await freshToken()
        let url = base.appendingPathComponent("functions/v1/staff-provision")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["staff": payloads.map(\.dict)])
        guard let (data, _) = try? await URLSession.shared.data(for: req) else {
            return BulkProvisionResult(
                succeeded: [],
                failed: payloads.map { BulkProvisionResult.FailedItem(email: $0.email, reason: "Network error") }
            )
        }
        struct Resp: Decodable {
            struct S: Decodable { let email: String; let employee_code: String; let role: String }
            struct F: Decodable { let email: String; let reason: String }
            let succeeded: [S]?
            let failed: [F]?
            let error: String?
        }
        if let r = try? JSONDecoder().decode(Resp.self, from: data) {
            if let e = r.error {
                let msg = humanizeServerError(e, status: nil)
                return BulkProvisionResult(
                    succeeded: [],
                    failed: payloads.map { BulkProvisionResult.FailedItem(email: $0.email, reason: msg) }
                )
            }
            return BulkProvisionResult(
                succeeded: (r.succeeded ?? []).map { BulkProvisionResult.SucceededItem(email: $0.email, employeeCode: $0.employee_code, role: $0.role) },
                failed: (r.failed ?? []).map { BulkProvisionResult.FailedItem(email: $0.email, reason: humanizeReason($0.reason)) }
            )
        }
        return BulkProvisionResult(succeeded: [], failed: [])
    }

    // MARK: Remove Staff (deactivate)

    func removeStaff(id: UUID) async -> String? {
        guard let base = SupabaseConfig.url else { return "Not configured" }
        let token = await freshToken()
        let url = base.appendingPathComponent("functions/v1/staff-manage")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: [
            "action": "remove",
            "user_id": id.uuidString.lowercased()
        ])
        guard let (data, resp) = try? await URLSession.shared.data(for: req) else {
            return "Network error"
        }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if !(200...299).contains(status) {
            struct Err: Decodable { let error: String? }
            let msg = (try? JSONDecoder().decode(Err.self, from: data))?.error ?? "Server error (\(status))"
            return msg
        }
        staff.removeAll { $0.id == id }
        return nil
    }

    // MARK: Update Staff

    func updateStaff(id: UUID, fullName: String, designation: String, licenseNo: String, specialization: String, departmentId: UUID?, role: UserRole) async -> String? {
        guard let base = SupabaseConfig.url else { return "Not configured" }
        let token = await freshToken()
        let url = base.appendingPathComponent("functions/v1/staff-manage")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")

        var payload: [String: Any] = [
            "action": "update",
            "user_id": id.uuidString.lowercased(),
            "role": role.rawValue,
            "full_name": fullName,
        ]
        if !designation.isEmpty { payload["designation"] = designation }
        if !licenseNo.isEmpty { payload["license_no"] = licenseNo }
        if !specialization.isEmpty { payload["specialization"] = specialization }
        if let deptId = departmentId { payload["department_id"] = deptId.uuidString.lowercased() }

        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)

        guard let (data, resp) = try? await URLSession.shared.data(for: req) else {
            return "Network error"
        }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if !(200...299).contains(status) {
            struct Err: Decodable { let error: String? }
            let msg = (try? JSONDecoder().decode(Err.self, from: data))?.error ?? "Server error (\(status))"
            return msg
        }

        // Optimistic local update
        if let idx = staff.firstIndex(where: { $0.id == id }) {
            staff[idx] = StaffRow(
                id: id,
                email: staff[idx].email,
                fullName: fullName,
                role: role,
                isActive: staff[idx].isActive,
                employeeCode: staff[idx].employeeCode,
                departmentId: departmentId,
                designation: designation.isEmpty ? nil : designation,
                licenseNo: licenseNo.isEmpty ? nil : licenseNo
            )
        }
        return nil
    }

    private func humanizeServerError(_ error: String, status: Int?) -> String {
        switch error {
        case "forbidden": return "Access denied. Your account may not have admin privileges in the system."
        case "unauthorized", "missing_authorization": return "Session expired. Please sign out and sign in again."
        case "server_not_configured": return "Server configuration error. Contact support."
        case "invalid_json": return "Invalid request format."
        case "empty_staff_payload": return "No staff data provided."
        default: return error.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    private func humanizeReason(_ reason: String) -> String {
        switch reason {
        case "email_already_exists": return "Email already registered"
        case "invalid_role": return "Invalid role"
        case "missing_required_fields": return "Missing required fields"
        case "employee_code_series_exhausted": return "Employee ID series full"
        case "user_creation_failed": return "Account creation failed"
        case "profile_upsert_failed": return "Profile creation failed"
        case "staff_account_upsert_failed": return "Staff account creation failed"
        case "role_assignment_upsert_failed": return "Role assignment failed"
        default: return reason.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }
}

// MARK: - Main View

struct AdminStaffManagementView: View {
    @EnvironmentObject var auth: AuthService

    @StateObject private var vm = StaffManagementViewModel()
    @State private var searchText = ""
    @State private var selectedRole: UserRole? = nil
    @State private var showAddStaff = false
    @State private var showCSVUpload = false
    @State private var staffToEdit: StaffRow? = nil
    @State private var staffToRemove: StaffRow? = nil
    @State private var removeError: String? = nil

    private let accentColor: Color = .red
    private let staffRoles: [UserRole] = [.doctor, .nurse, .labStaff, .pharmacyStaff, .admin]

    private var filteredStaff: [StaffRow] {
        var list = vm.staff
        if let role = selectedRole { list = list.filter { $0.role == role } }
        if !searchText.isEmpty {
            list = list.filter {
                $0.fullName.localizedCaseInsensitiveContains(searchText) ||
                $0.email.localizedCaseInsensitiveContains(searchText) ||
                ($0.employeeCode?.localizedCaseInsensitiveContains(searchText) ?? false)
            }
        }
        return list
    }

    private func count(for role: UserRole) -> Int {
        vm.staff.filter { $0.role == role }.count
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // Stats
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            DashboardStatPill(icon: "person.3.fill", label: "Total Staff", value: "\(vm.staff.count)", color: accentColor)
                            DashboardStatPill(icon: "stethoscope", label: "Doctors", value: "\(count(for: .doctor))", color: .teal)
                            DashboardStatPill(icon: "cross.vial.fill", label: "Nurses", value: "\(count(for: .nurse))", color: .mint)
                            DashboardStatPill(icon: "flask.fill", label: "Lab", value: "\(count(for: .labStaff))", color: .orange)
                            DashboardStatPill(icon: "cross.case.fill", label: "Pharmacy", value: "\(count(for: .pharmacyStaff))", color: .pink)
                        }
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0)

                    // Role filter chips
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            roleChip(nil, label: "All")
                            ForEach(staffRoles, id: \.self) { role in
                                roleChip(role, label: role.displayName)
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.05)

                    // Content
                    if vm.isLoading {
                        ProgressView()
                            .padding(.top, 60)
                    } else if let err = vm.errorMessage {
                        EmptyStateView(icon: "exclamationmark.triangle.fill", title: "Error", message: err)
                            .padding(.top, 20)
                    } else if filteredStaff.isEmpty {
                        EmptyStateView(
                            icon: "person.3.fill",
                            title: "No Staff Found",
                            message: searchText.isEmpty
                                ? "Add staff using the + button or upload a CSV."
                                : "No staff match '\(searchText)'."
                        )
                        .padding(.top, 20)
                    } else {
                        LazyVStack(spacing: 12) {
                            ForEach(Array(filteredStaff.enumerated()), id: \.element.id) { index, member in
                                staffCard(member)
                                    .animateOnAppear(delay: 0.1 + Double(index) * 0.03)
                                    .contextMenu {
                                        Button {
                                            staffToEdit = member
                                        } label: {
                                            Label("Edit", systemImage: "pencil")
                                        }
                                        Button(role: .destructive) {
                                            staffToRemove = member
                                        } label: {
                                            Label("Remove", systemImage: "person.badge.minus")
                                        }
                                    }
                            }
                        }
                        .padding(.horizontal, 20)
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
            .navigationTitle("Staff Management")
            .searchable(text: $searchText, prompt: "Search by name, ID or email")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            showAddStaff = true
                        } label: {
                            Label("Add Staff", systemImage: "person.badge.plus")
                        }
                        Button {
                            showCSVUpload = true
                        } label: {
                            Label("Upload CSV", systemImage: "doc.badge.plus")
                        }
                    } label: {
                        Image(systemName: "plus")
                            .foregroundStyle(accentColor.gradient)
                    }
                }
            }
            .sheet(isPresented: $showAddStaff) {
                AddStaffSheet(vm: vm) {
                    Task { await vm.reload() }
                }
            }
            .sheet(isPresented: $showCSVUpload) {
                CSVUploadSheet(vm: vm) {
                    Task { await vm.reload() }
                }
            }
            .sheet(item: $staffToEdit) { member in
                EditStaffSheet(vm: vm, member: member)
            }
            .alert("Remove Staff Member?", isPresented: Binding(
                get: { staffToRemove != nil },
                set: { if !$0 { staffToRemove = nil } }
            )) {
                Button("Cancel", role: .cancel) { staffToRemove = nil }
                Button("Remove", role: .destructive) {
                    guard let member = staffToRemove else { return }
                    staffToRemove = nil
                    Task {
                        if let err = await vm.removeStaff(id: member.id) {
                            removeError = err
                        }
                    }
                }
            } message: {
                if let member = staffToRemove {
                    Text("This will deactivate \(member.fullName)'s account. They will no longer be able to sign in.")
                }
            }
            .alert("Remove Failed", isPresented: Binding(
                get: { removeError != nil },
                set: { if !$0 { removeError = nil } }
            )) {
                Button("OK", role: .cancel) { removeError = nil }
            } message: {
                Text(removeError ?? "")
            }
            .task {
                vm.authService = auth
                guard let token = auth.currentAccessToken else { return }
                await vm.load(accessToken: token)
            }
            .onChange(of: auth.currentAccessToken) { _, newToken in
                if let token = newToken { vm.updateToken(token) }
            }
            .refreshable {
                await vm.reload()
            }
        }
    }

    @ViewBuilder
    private func roleChip(_ role: UserRole?, label: String) -> some View {
        let selected = selectedRole == role
        Button {
            withAnimation(.spring(response: 0.3)) { selectedRole = role }
        } label: {
            Text(label)
                .font(.caption.bold())
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .foregroundStyle(selected ? .white : .primary)
                .background {
                    if selected {
                        Capsule().glassEffect(.clear.tint(accentColor), in: .capsule)
                    } else {
                        Capsule().glassEffect(in: .capsule)
                    }
                }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func staffCard(_ member: StaffRow) -> some View {
        let deptName = vm.departments.first { $0.id == member.departmentId }?.name

        HStack(spacing: 14) {
            ProfileAvatarView(initials: member.initials, size: 50, color: member.role.color)

            VStack(alignment: .leading, spacing: 4) {
                Text(member.fullName)
                    .font(.headline)

                HStack(spacing: 6) {
                    Label(member.role.displayName, systemImage: member.role.icon)
                        .font(.caption.bold())
                        .foregroundStyle(member.role.color)

                    if let code = member.employeeCode {
                        Text("·").foregroundStyle(.tertiary)
                        Text("ID \(code)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }

                if let dept = deptName {
                    Text(dept)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                } else if let desig = member.designation {
                    Text(desig)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }

            Spacer()

            Image(systemName: member.role.icon)
                .font(.title3)
                .foregroundStyle(member.role.color.opacity(0.3))
        }
        .padding(14)
        .glassCard()
    }
}

// MARK: - Add Staff Sheet

struct AddStaffSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var vm: StaffManagementViewModel
    let onSuccess: () -> Void

    @State private var fullName = ""
    @State private var email = ""
    @State private var role: UserRole = .doctor
    @State private var designation = ""
    @State private var licenseNo = ""
    @State private var specialization = ""
    @State private var selectedDeptId: UUID? = nil
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var successCode: String?
    @State private var successEmailSent: Bool = false

    private let accentColor: Color = .red
    // Admin can only provision these roles (not admin — that's done by developers in backend)
    private let staffRoles: [UserRole] = [.doctor, .nurse, .labStaff, .pharmacyStaff]

    private var canSubmit: Bool {
        !fullName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !designation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if let code = successCode {
                        successView(code: code)
                    } else {
                        formContent
                    }
                }
                .padding(.top, 10)
                .padding(.bottom, 40)
            }
            .background {
                RadialGradient(
                    colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                    center: .top, startRadius: 10, endRadius: 1000
                )
                .ignoresSafeArea()
            }
            .navigationTitle("Add Staff")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private func successView(code: String) -> some View {
        VStack(spacing: 20) {
            Spacer(minLength: 40)

            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 64))
                .foregroundStyle(.green.gradient)

            VStack(spacing: 8) {
                Text("Staff Member Added")
                    .font(.title3.bold())
                Text("Employee ID: \(code)")
                    .font(.title2.bold().monospacedDigit())
                    .foregroundStyle(.primary)
                if successEmailSent {
                    Text("Login credentials have been emailed to \(email).")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .font(.subheadline)
                        Text("Email could not be sent. Share credentials manually.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
            }

            Button("Done") {
                onSuccess()
                dismiss()
            }
            .controlSize(.large)
            .buttonStyle(.glassProminent)
            .tint(accentColor)
            .padding(.horizontal, 30)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
    }

    @ViewBuilder
    private var formContent: some View {
        // Personal info
        VStack(spacing: 14) {
            FloatingTextField(icon: "person.fill", placeholder: "Full Name", text: $fullName, accentColor: accentColor)
            FloatingTextField(icon: "envelope.fill", placeholder: "Email", text: $email, accentColor: accentColor)
                .keyboardType(.emailAddress)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
        }
        .padding(16)
        .glassCard()
        .padding(.horizontal, 20)

        // Role picker
        VStack(alignment: .leading, spacing: 10) {
            Text("Role")
                .font(.caption.bold())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(staffRoles, id: \.self) { r in
                        Button {
                            withAnimation(.spring(response: 0.3)) {
                                role = r
                                licenseNo = ""
                                specialization = ""
                            }
                        } label: {
                            Label(r.displayName, systemImage: r.icon)
                                .font(.caption.bold())
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .foregroundStyle(role == r ? .white : r.color)
                                .background {
                                    if role == r {
                                        Capsule().glassEffect(.clear.tint(r.color), in: .capsule)
                                    } else {
                                        Capsule().glassEffect(in: .capsule)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.horizontal, 20)

        // Details
        VStack(spacing: 14) {
            FloatingTextField(icon: "briefcase.fill", placeholder: "Designation", text: $designation, accentColor: accentColor)

            // Department: only for doctors (nurses auto-assign to nursing, lab/pharmacy have no dept)
            if role == .doctor && !vm.departments.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Department")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    Picker("Department", selection: $selectedDeptId) {
                        Text("None").tag(UUID?.none)
                        ForEach(vm.departments.filter { $0.departmentType == .medical }) { dept in
                            Text(dept.name).tag(UUID?.some(dept.id))
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background { RoundedRectangle(cornerRadius: 12).glassEffect(in: .rect(cornerRadius: 12)) }
                }
            } else if role == .nurse {
                // Show which department nurses will be assigned to
                let nursingDept = vm.departments.first { $0.name.localizedCaseInsensitiveContains("nurs") }
                if let nursingDept {
                    HStack(spacing: 8) {
                        Image(systemName: "building.2.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("Will be assigned to \(nursingDept.name)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            FloatingTextField(icon: "checkmark.seal.fill", placeholder: "License No.", text: $licenseNo, accentColor: accentColor)

            if role == .doctor {
                FloatingTextField(icon: "stethoscope", placeholder: "Specialization", text: $specialization, accentColor: accentColor)
            }
        }
        .padding(16)
        .glassCard()
        .padding(.horizontal, 20)

        if let err = errorMessage {
            ErrorTextView(message: err)
                .padding(.horizontal, 20)
        }

        Button {
            Task { await submit() }
        } label: {
            HStack(spacing: 10) {
                if isLoading {
                    ProgressView().tint(.primary)
                } else {
                    Image(systemName: "person.badge.plus")
                        .font(.title3)
                        .foregroundStyle(accentColor.gradient)
                }
                Text("Add Staff Member")
                    .font(.headline.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
        }
        .controlSize(.large)
        .buttonStyle(.glassProminent)
        .tint(accentColor)
        .padding(.horizontal, 20)
        .disabled(!canSubmit || isLoading)
    }

    private func submit() async {
        errorMessage = nil
        isLoading = true

        // Auto-resolve department for nurses
        let resolvedDeptId: UUID?
        if role == .nurse {
            resolvedDeptId = vm.departments.first { $0.name.localizedCaseInsensitiveContains("nurs") }?.id
        } else if role == .doctor {
            resolvedDeptId = selectedDeptId
        } else {
            resolvedDeptId = nil
        }

        let payload = StaffProvisionPayload(
            fullName: fullName.trimmingCharacters(in: .whitespacesAndNewlines),
            email: email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
            role: role,
            designation: designation.trimmingCharacters(in: .whitespacesAndNewlines),
            departmentId: resolvedDeptId,
            licenseNo: licenseNo.trimmingCharacters(in: .whitespacesAndNewlines),
            specialization: specialization.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        let result = await vm.provision(payload)
        switch result {
        case .success(let code, let emailSent):
            successEmailSent = emailSent
            withAnimation { successCode = code }
        case .failure(let reason):
            errorMessage = reason
        }
        isLoading = false
    }
}

// MARK: - CSV Upload Sheet

struct CSVUploadSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var vm: StaffManagementViewModel
    let onSuccess: () -> Void

    @State private var showFilePicker = false
    @State private var parsedRows: [StaffProvisionPayload] = []
    @State private var parseError: String?
    @State private var isProvisioning = false
    @State private var result: BulkProvisionResult?

    private let accentColor: Color = .red

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if let result {
                        resultView(result)
                    } else if parsedRows.isEmpty {
                        uploadPromptView
                    } else {
                        previewView
                    }
                }
                .padding(.top, 16)
                .padding(.bottom, 40)
            }
            .background {
                RadialGradient(
                    colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                    center: .top, startRadius: 10, endRadius: 1000
                )
                .ignoresSafeArea()
            }
            .navigationTitle("CSV Upload")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
            }
            .fileImporter(
                isPresented: $showFilePicker,
                allowedContentTypes: [.commaSeparatedText]
            ) { result in
                handleFilePick(result)
            }
        }
    }

    @ViewBuilder
    private var uploadPromptView: some View {
        VStack(spacing: 24) {
            VStack(spacing: 12) {
                Image(systemName: "doc.badge.plus")
                    .font(.system(size: 52))
                    .foregroundStyle(accentColor.gradient)
                Text("Upload Staff CSV")
                    .font(.title3.bold())
                Text("Provision multiple staff members at once.\nEach row creates an account and emails credentials.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(30)
            .frame(maxWidth: .infinity)
            .glassCard()
            .padding(.horizontal, 20)

            VStack(alignment: .leading, spacing: 8) {
                Text("Required columns:")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Text("full_name, email, role, designation")
                    .font(.system(.caption, design: .monospaced))
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background { RoundedRectangle(cornerRadius: 8).glassEffect(in: .rect(cornerRadius: 8)) }

                Text("Optional columns:")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
                Text("department, license_no, specialization")
                    .font(.system(.caption, design: .monospaced))
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background { RoundedRectangle(cornerRadius: 8).glassEffect(in: .rect(cornerRadius: 8)) }

                Text("Valid roles: doctor, nurse, lab_staff, pharmacy_staff, admin")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 20)

            if let err = parseError {
                ErrorTextView(message: err)
                    .padding(.horizontal, 20)
            }

            Button {
                showFilePicker = true
            } label: {
                Label("Choose CSV File", systemImage: "folder")
                    .font(.headline.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .buttonStyle(.glassProminent)
            .tint(accentColor)
            .padding(.horizontal, 20)
        }
    }

    @ViewBuilder
    private var previewView: some View {
        VStack(spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(parsedRows.count) staff ready to provision")
                        .font(.headline)
                    Text("Review before confirming")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Change File") {
                    withAnimation { parsedRows = []; parseError = nil }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(accentColor)
            }
            .padding(.horizontal, 20)

            LazyVStack(spacing: 10) {
                ForEach(Array(parsedRows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 12) {
                        Image(systemName: row.role.icon)
                            .font(.title3)
                            .foregroundStyle(row.role.color)
                            .frame(width: 36)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.fullName)
                                .font(.subheadline.bold())
                            Text(row.email)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Text(row.role.displayName)
                            .font(.caption.bold())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .foregroundStyle(row.role.color)
                            .background { Capsule().glassEffect(in: .capsule) }
                    }
                    .padding(12)
                    .glassCard()
                    .padding(.horizontal, 20)
                }
            }

            Button {
                Task { await provisionAll() }
            } label: {
                HStack(spacing: 10) {
                    if isProvisioning {
                        ProgressView().tint(.primary)
                    } else {
                        Image(systemName: "person.3.fill")
                            .foregroundStyle(accentColor.gradient)
                    }
                    Text(isProvisioning ? "Provisioning…" : "Provision All (\(parsedRows.count))")
                        .font(.headline.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .buttonStyle(.glassProminent)
            .tint(accentColor)
            .padding(.horizontal, 20)
            .disabled(isProvisioning)
        }
    }

    @ViewBuilder
    private func resultView(_ res: BulkProvisionResult) -> some View {
        VStack(spacing: 20) {
            VStack(spacing: 10) {
                Image(systemName: res.failed.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 52))
                    .foregroundStyle(res.failed.isEmpty ? Color.green.gradient : Color.orange.gradient)
                Text("Provisioning Complete")
                    .font(.title3.bold())
                Text("\(res.succeeded.count) succeeded · \(res.failed.count) failed")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20)

            if !res.succeeded.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Succeeded (\(res.succeeded.count))")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 20)
                    LazyVStack(spacing: 8) {
                        ForEach(res.succeeded, id: \.email) { s in
                            HStack {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                                Text(s.email).font(.subheadline)
                                Spacer()
                                Text("ID \(s.employeeCode)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .padding(12)
                            .glassCard()
                            .padding(.horizontal, 20)
                        }
                    }
                }
            }

            if !res.failed.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Failed (\(res.failed.count))")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 20)
                    LazyVStack(spacing: 8) {
                        ForEach(res.failed, id: \.email) { f in
                            HStack(spacing: 10) {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(f.email).font(.subheadline)
                                    Text(f.reason).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .padding(12)
                            .glassCard()
                            .padding(.horizontal, 20)
                        }
                    }
                }
            }

            Button("Done") {
                if !res.succeeded.isEmpty { onSuccess() }
                dismiss()
            }
            .controlSize(.large)
            .buttonStyle(.glassProminent)
            .tint(accentColor)
            .padding(.horizontal, 20)
        }
    }

    private func handleFilePick(_ res: Result<URL, Error>) {
        parseError = nil
        parsedRows = []
        switch res {
        case .failure(let e):
            parseError = e.localizedDescription
        case .success(let url):
            guard url.startAccessingSecurityScopedResource() else {
                parseError = "Cannot access file. Please try again."
                return
            }
            defer { url.stopAccessingSecurityScopedResource() }
            do {
                let raw = try String(contentsOf: url, encoding: .utf8)
                let rows = try parseCSV(raw)
                if rows.isEmpty {
                    parseError = "No valid rows found in CSV."
                } else {
                    parsedRows = rows
                }
            } catch {
                parseError = error.localizedDescription
            }
        }
    }

    private func parseCSV(_ raw: String) throws -> [StaffProvisionPayload] {
        var lines = raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard let headerLine = lines.first else {
            throw NSError(domain: "CSV", code: 0, userInfo: [NSLocalizedDescriptionKey: "Empty file"])
        }
        lines.removeFirst()

        let cols = headerLine.lowercased()
            .components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }

        func idx(_ name: String) -> Int? { cols.firstIndex(of: name) }

        guard let nameIdx = idx("full_name"),
              let emailIdx = idx("email"),
              let roleIdx = idx("role"),
              let desigIdx = idx("designation") else {
            throw NSError(domain: "CSV", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "CSV must have columns: full_name, email, role, designation"
            ])
        }

        let deptIdx = idx("department")
        let licIdx = idx("license_no")
        let specIdx = idx("specialization")

        var rows: [StaffProvisionPayload] = []
        for line in lines {
            let parts = line.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            func val(_ i: Int?) -> String { i.flatMap { $0 < parts.count ? parts[$0] : nil } ?? "" }

            let roleStr = val(roleIdx).lowercased()
            guard let role = UserRole(rawValue: roleStr), role != .patient else { continue }

            let deptName = val(deptIdx)
            let deptId = deptName.isEmpty ? nil : vm.departments.first {
                $0.name.localizedCaseInsensitiveCompare(deptName) == .orderedSame
            }?.id

            rows.append(StaffProvisionPayload(
                fullName: val(nameIdx),
                email: val(emailIdx).lowercased(),
                role: role,
                designation: val(desigIdx),
                departmentId: deptId,
                licenseNo: val(licIdx),
                specialization: val(specIdx)
            ))
        }
        return rows
    }

    private func provisionAll() async {
        isProvisioning = true
        let r = await vm.provisionBulk(parsedRows)
        withAnimation { result = r }
        isProvisioning = false
    }
}

// MARK: - Edit Staff Sheet

struct EditStaffSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var vm: StaffManagementViewModel
    let member: StaffRow

    @State private var fullName: String
    @State private var designation: String
    @State private var licenseNo: String
    @State private var specialization: String
    @State private var selectedDeptId: UUID?
    @State private var isLoading = false
    @State private var errorMessage: String?

    private let accentColor: Color = .red

    init(vm: StaffManagementViewModel, member: StaffRow) {
        self.vm = vm
        self.member = member
        _fullName = State(initialValue: member.fullName)
        _designation = State(initialValue: member.designation ?? "")
        _licenseNo = State(initialValue: member.licenseNo ?? "")
        _specialization = State(initialValue: "")
        _selectedDeptId = State(initialValue: member.departmentId)
    }

    private var hasChanges: Bool {
        fullName.trimmingCharacters(in: .whitespacesAndNewlines) != member.fullName ||
        designation.trimmingCharacters(in: .whitespacesAndNewlines) != (member.designation ?? "") ||
        licenseNo.trimmingCharacters(in: .whitespacesAndNewlines) != (member.licenseNo ?? "") ||
        selectedDeptId != member.departmentId
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // Header
                    HStack(spacing: 14) {
                        ProfileAvatarView(initials: member.initials, size: 56, color: member.role.color)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(member.fullName)
                                .font(.headline)
                            Label(member.role.displayName, systemImage: member.role.icon)
                                .font(.caption.bold())
                                .foregroundStyle(member.role.color)
                            if let code = member.employeeCode {
                                Text("ID \(code)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                    }
                    .padding(16)
                    .glassCard()
                    .padding(.horizontal, 20)

                    // Editable fields
                    VStack(spacing: 14) {
                        FloatingTextField(icon: "person.fill", placeholder: "Full Name", text: $fullName, accentColor: accentColor)
                        FloatingTextField(icon: "briefcase.fill", placeholder: "Designation", text: $designation, accentColor: accentColor)

                        if member.role == .doctor, !vm.departments.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Department")
                                    .font(.caption.bold())
                                    .foregroundStyle(.secondary)
                                Picker("Department", selection: $selectedDeptId) {
                                    Text("None").tag(UUID?.none)
                                    ForEach(vm.departments.filter { $0.departmentType == .medical }) { dept in
                                        Text(dept.name).tag(UUID?.some(dept.id))
                                    }
                                }
                                .pickerStyle(.menu)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .background { RoundedRectangle(cornerRadius: 12).glassEffect(in: .rect(cornerRadius: 12)) }
                            }
                        }

                        if member.role != .admin {
                            FloatingTextField(icon: "checkmark.seal.fill", placeholder: "License No.", text: $licenseNo, accentColor: accentColor)
                        }

                        if member.role == .doctor {
                            FloatingTextField(icon: "stethoscope", placeholder: "Specialization", text: $specialization, accentColor: accentColor)
                        }
                    }
                    .padding(16)
                    .glassCard()
                    .padding(.horizontal, 20)

                    if let err = errorMessage {
                        ErrorTextView(message: err)
                            .padding(.horizontal, 20)
                    }

                    Button {
                        Task { await save() }
                    } label: {
                        HStack(spacing: 10) {
                            if isLoading {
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
                    .disabled(!hasChanges || isLoading || fullName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    Spacer(minLength: 40)
                }
                .padding(.top, 16)
            }
            .background {
                RadialGradient(
                    colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                    center: .top, startRadius: 10, endRadius: 1000
                )
                .ignoresSafeArea()
            }
            .navigationTitle("Edit Staff")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func save() async {
        errorMessage = nil
        isLoading = true
        let err = await vm.updateStaff(
            id: member.id,
            fullName: fullName.trimmingCharacters(in: .whitespacesAndNewlines),
            designation: designation.trimmingCharacters(in: .whitespacesAndNewlines),
            licenseNo: licenseNo.trimmingCharacters(in: .whitespacesAndNewlines),
            specialization: specialization.trimmingCharacters(in: .whitespacesAndNewlines),
            departmentId: selectedDeptId,
            role: member.role
        )
        isLoading = false
        if let err {
            errorMessage = err
        } else {
            dismiss()
        }
    }
}

#Preview {
    AdminStaffManagementView()
        .environmentObject(AuthService())
}
