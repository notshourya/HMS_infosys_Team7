//
//  AdminStaffManagementView.swift
//  HMS_Team7
//
//  Unified Staff & Department management for admin.
//  Departments → staff per department → staff detail.
//

import SwiftUI
import Combine
import UniformTypeIdentifiers



struct AppError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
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
    var specialization: String?

    var supportsAdminShiftScheduling: Bool {
        role == .nurse || role == .labStaff || role == .pharmacyStaff
    }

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
    case success(employeeCode: String, emailSent: Bool, inviteLink: String)
    case failure(String)
}

struct BulkProvisionResult {
    struct SucceededItem { let email: String; let employeeCode: String; let role: String }
    struct FailedItem { let email: String; let reason: String }
    let succeeded: [SucceededItem]
    let failed: [FailedItem]
}

struct DepartmentDraft {
    var name: String
    var description: String
    var departmentType: DepartmentType
    var symptomKeywords: [String]
}

struct WardDraft {
    var wardName: String
    var bedNumber: String
}

// MARK: - View Model

@MainActor
class StaffManagementViewModel: ObservableObject {
    struct AppointmentSummary {
        var assigned: Int = 0
        var completed: Int = 0
        var upcoming: Int = 0
    }

    @Published var staff: [StaffRow] = []
    @Published var departments: [Department] = []
    @Published var appointmentSummary = AppointmentSummary()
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
        async let appointmentFetch = fetchAppointmentSummary()
        let (s, d, a) = await (staffFetch, deptFetch, appointmentFetch)
        staff = s
        departments = d
        appointmentSummary = a
        isLoading = false
    }

    func reload() async {
        guard !accessToken.isEmpty else { return }
        await authService?.refreshSession()
        if let fresh = authService?.currentAccessToken { self.accessToken = fresh }
        await load(accessToken: accessToken)
    }

    func updateToken(_ token: String) {
        self.accessToken = token
    }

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
        struct RoleDeptRow: Decodable {
            let user_id: UUID
            let department_id: UUID?
        }
        struct DoctorAccountRow: Decodable {
            let user_id: UUID
            let department_id: UUID?
            let specialization: String?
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
        let drReq  = makeReq("rest/v1/doctor_accounts",   queryItems: [URLQueryItem(name: "select", value: "user_id,department_id,specialization")])
        let nrReq  = makeReq("rest/v1/nurse_accounts",    queryItems: [URLQueryItem(name: "select", value: "user_id,department_id")])
        let lrReq  = makeReq("rest/v1/lab_accounts",      queryItems: [URLQueryItem(name: "select", value: "user_id,department_id")])
        let prReq  = makeReq("rest/v1/pharmacy_accounts", queryItems: [URLQueryItem(name: "select", value: "user_id,department_id")])

        async let profilesFetch       = URLSession.shared.data(for: pReq)
        async let staffAccountsFetch  = URLSession.shared.data(for: saReq)
        async let doctorFetch         = URLSession.shared.data(for: drReq)
        async let nurseDeptFetch      = URLSession.shared.data(for: nrReq)
        async let labDeptFetch        = URLSession.shared.data(for: lrReq)
        async let pharmDeptFetch      = URLSession.shared.data(for: prReq)

        let profiles: [ProfileRow]
        if let (pData, _) = try? await profilesFetch {
            profiles = (try? JSONDecoder().decode([ProfileRow].self, from: pData)) ?? []
        } else { profiles = [] }

        let staffAccounts: [StaffAccountRow]
        if let (saData, _) = try? await staffAccountsFetch {
            staffAccounts = (try? JSONDecoder().decode([StaffAccountRow].self, from: saData)) ?? []
        } else { staffAccounts = [] }

        let doctorRows: [DoctorAccountRow]
        if let (data, _) = try? await doctorFetch {
            doctorRows = (try? JSONDecoder().decode([DoctorAccountRow].self, from: data)) ?? []
        } else { doctorRows = [] }

        func deptMap(_ fetch: (Data, URLResponse)?) -> [UUID: UUID?] {
            guard let (data, _) = fetch,
                  let rows = try? JSONDecoder().decode([RoleDeptRow].self, from: data) else { return [:] }
            return Dictionary(uniqueKeysWithValues: rows.map { ($0.user_id, $0.department_id) })
        }

        let doctorDepts = Dictionary(uniqueKeysWithValues: doctorRows.map { ($0.user_id, $0.department_id) })
        let doctorSpec  = Dictionary(uniqueKeysWithValues: doctorRows.map { ($0.user_id, $0.specialization) })
        let nurseDepts   = deptMap(try? await nurseDeptFetch)
        let labDepts     = deptMap(try? await labDeptFetch)
        let pharmDepts   = deptMap(try? await pharmDeptFetch)

        let saMap = Dictionary(grouping: staffAccounts, by: \.user_id).compactMapValues(\.first)

        return profiles.compactMap { row -> StaffRow? in
            guard let role = UserRole(rawValue: row.role), role != .patient, role != .admin else { return nil }
            let account = saMap[row.id]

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
                licenseNo: account?.license_no,
                specialization: role == .doctor ? (doctorSpec[row.id] ?? nil) : nil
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

    // MARK: Fetch Appointment Summary

    private func fetchAppointmentSummary() async -> AppointmentSummary {
        guard let base = SupabaseConfig.url else { return AppointmentSummary() }

        struct AppointmentRow: Decodable {
            let starts_at: String
            let status: String
        }

        var comps = URLComponents(url: base.appendingPathComponent("rest/v1/appointments"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [
            URLQueryItem(name: "select", value: "starts_at,status"),
            URLQueryItem(name: "doctor_id", value: "not.is.null"),
        ]

        var req = URLRequest(url: comps.url!)
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let rows = try? JSONDecoder().decode([AppointmentRow].self, from: data) else {
            return AppointmentSummary()
        }

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let fallback = ISO8601DateFormatter()
        fallback.formatOptions = [.withInternetDateTime]

        let now = Date()
        let upcomingStatuses = Set(["booked", "pending", "confirmed", "follow_up_pending"])

        let completed = rows.filter { $0.status == "completed" }.count
        let upcoming = rows.filter { row in
            guard upcomingStatuses.contains(row.status) else { return false }
            guard let date = iso.date(from: row.starts_at) ?? fallback.date(from: row.starts_at) else { return false }
            return date >= now
        }.count

        return AppointmentSummary(
            assigned: rows.count,
            completed: completed,
            upcoming: upcoming
        )
    }

    // MARK: Update Department

    func updateDepartment(id: UUID, draft: DepartmentDraft) async -> String? {
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return "Department name is required." }
        guard let base = SupabaseConfig.url else { return "Not configured" }
        let token = await freshToken()

        var comps = URLComponents(
            url: base.appendingPathComponent("rest/v1/departments"),
            resolvingAgainstBaseURL: false
        )!
        comps.queryItems = [URLQueryItem(name: "id", value: "eq.\(id.uuidString.lowercased())")]
        var req = URLRequest(url: comps.url!)
        req.httpMethod = "PATCH"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("return=representation", forHTTPHeaderField: "Prefer")

        let trimmedDesc = draft.description.trimmingCharacters(in: .whitespacesAndNewlines)
        var body: [String: Any] = [
            "name": name,
            "department_type": draft.departmentType.rawValue,
            "symptom_keywords": draft.symptomKeywords,
            "updated_at": ISO8601DateFormatter().string(from: Date()),
        ]
        if !trimmedDesc.isEmpty { body["description"] = trimmedDesc } else { body["description"] = NSNull() }
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        guard let (_, resp) = try? await URLSession.shared.data(for: req) else { return "Network error" }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else { return "Server error (\(status))" }

        if let idx = departments.firstIndex(where: { $0.id == id }) {
            departments[idx].name = name
            departments[idx].description = trimmedDesc.isEmpty ? nil : trimmedDesc
            departments[idx].departmentType = draft.departmentType
            departments[idx].symptomKeywords = draft.symptomKeywords
        }
        return nil
    }

    // MARK: Create Department

    func createDepartment(draft: DepartmentDraft) async -> String? {
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return "Department name is required." }
        let trimmedDesc = draft.description.trimmingCharacters(in: .whitespacesAndNewlines)
        let now = Date()
        var department = Department(
            id: UUID(),
            name: name,
            description: trimmedDesc.isEmpty ? nil : trimmedDesc,
            departmentType: draft.departmentType,
            isActive: true,
            symptomKeywords: draft.symptomKeywords,
            createdAt: now,
            updatedAt: now
        )
        let token = await freshToken()
        do {
            department = try await SupabaseAuthService.shared.createDepartment(accessToken: token, department: department)
            departments.append(department)
            departments.sort { $0.name < $1.name }
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    // MARK: Create Ward/Bed

    func createWard(draft: WardDraft) async -> String? {
        let wardName = draft.wardName.trimmingCharacters(in: .whitespacesAndNewlines)
        let bedNumber = draft.bedNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wardName.isEmpty else { return "Ward name is required." }
        guard !bedNumber.isEmpty else { return "Bed number is required." }
        guard let base = SupabaseConfig.url else { return "Not configured" }

        let token = await freshToken()
        let url = base.appendingPathComponent("rest/v1/beds")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("return=representation", forHTTPHeaderField: "Prefer")

        // `room` is populated from bed number to satisfy schemas where room may be required.
        let body: [String: Any] = [
            "ward": wardName,
            "bed_number": bedNumber,
            "room": bedNumber,
            "status": "available",
            "notes": "Added via Admin Staff Management"
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200...299).contains(status) else {
                if let payload = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    let message = (payload["message"] as? String)
                        ?? (payload["error"] as? String)
                        ?? (payload["hint"] as? String)
                    if let message, !message.isEmpty { return message }
                }
                if let raw = String(data: data, encoding: .utf8), !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return raw
                }
                return "Server error (\(status))"
            }
            return nil
        } catch {
            return "Network error"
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
        let status = http?.statusCode ?? 0
        if !(200...299).contains(status) {
            if let json = try? JSONDecoder().decode([String: String].self, from: data) {
                if let msg = json["error"] ?? json["message"] { return .failure(msg) }
            }
            if let raw = String(data: data, encoding: .utf8), !raw.isEmpty {
                return .failure(raw)
            }
            return .failure("Server error (HTTP \(status))")
        }
        struct Resp: Decodable {
            struct S: Decodable { let employee_code: String; let email_sent: Bool?; let invite_link: String? }
            struct F: Decodable { let email: String; let reason: String }
            let succeeded: [S]?
            let failed: [F]?
            let error: String?
        }
        if let r = try? JSONDecoder().decode(Resp.self, from: data) {
            if let e = r.error { return .failure(humanizeServerError(e, status: http?.statusCode)) }
            if let s = r.succeeded?.first {
                return .success(employeeCode: s.employee_code, emailSent: s.email_sent ?? false, inviteLink: s.invite_link ?? "")
            }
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
        guard let (data, resp) = try? await URLSession.shared.data(for: req) else {
            return BulkProvisionResult(
                succeeded: [],
                failed: payloads.map { BulkProvisionResult.FailedItem(email: $0.email, reason: "Network error") }
            )
        }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if !(200...299).contains(status) {
            let msg: String
            if let json = try? JSONDecoder().decode([String: String].self, from: data) {
                msg = json["error"] ?? json["message"] ?? "Server error (HTTP \(status))"
            } else if let raw = String(data: data, encoding: .utf8), !raw.isEmpty {
                msg = raw
            } else {
                msg = "Server error (HTTP \(status))"
            }
            return BulkProvisionResult(
                succeeded: [],
                failed: payloads.map { BulkProvisionResult.FailedItem(email: $0.email, reason: msg) }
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

    // MARK: Remove Staff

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
        guard let (data, resp) = try? await URLSession.shared.data(for: req) else { return "Network error" }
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

        guard let (data, resp) = try? await URLSession.shared.data(for: req) else { return "Network error" }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if !(200...299).contains(status) {
            struct Err: Decodable { let error: String? }
            let msg = (try? JSONDecoder().decode(Err.self, from: data))?.error ?? "Server error (\(status))"
            return msg
        }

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
                licenseNo: licenseNo.isEmpty ? nil : licenseNo,
                specialization: specialization.isEmpty ? nil : specialization
            )
        }
        return nil
    }

    // MARK: - Staff Shifts (new table)
    
    
    private func staffShiftDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        let dateOnlyFormatter = DateFormatter()
        dateOnlyFormatter.dateFormat = "yyyy-MM-dd"
        dateOnlyFormatter.timeZone = TimeZone(secondsFromGMT: 0)

        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let dateString = try container.decode(String.self)

            // Try date‑only format (for shift_date)
            if let date = dateOnlyFormatter.date(from: dateString) {
                return date
            }

            // Try ISO8601 with fractional seconds
            let isoFormatter = ISO8601DateFormatter()
            isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = isoFormatter.date(from: dateString) {
                return date
            }

            // Try ISO8601 without fractional seconds
            isoFormatter.formatOptions = [.withInternetDateTime]
            if let date = isoFormatter.date(from: dateString) {
                return date
            }

            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid date format: \(dateString)"
            )
        }
        return decoder
    }

    /// Fetch all shifts for a given staff member, ordered by date then start time.
    func fetchShifts(staffId: UUID) async throws -> [StaffShift] {
        guard let base = SupabaseConfig.url else { return [] }
        let token = await freshToken()
        var comps = URLComponents(
            url: base.appendingPathComponent("rest/v1/staff_shifts"),
            resolvingAgainstBaseURL: false
        )!
        comps.queryItems = [
            URLQueryItem(name: "staff_id", value: "eq.\(staffId.uuidString.lowercased())"),
            URLQueryItem(name: "order",    value: "shift_date.asc,start_time.asc"),
        ]
        var req = URLRequest(url: comps.url!)
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)",      forHTTPHeaderField: "Authorization")
        req.setValue("application/json",      forHTTPHeaderField: "Accept")

        let (data, _) = try await URLSession.shared.data(for: req)

        // Debug: print raw JSON
        if let raw = String(data: data, encoding: .utf8) {
            print("🔍 fetchShifts raw: \(raw)")
        }

        do {
            let shifts = try staffShiftDecoder().decode([StaffShift].self, from: data)
            print("✅ Decoded \(shifts.count) shifts")
            return shifts
        } catch {
            print("❌ Decoding error: \(error)")
            return []
        }
    }

    /// Insert a new shift row and return the created StaffShift.
    func addShift(
        staffId: UUID,
        date: Date,
        startTime: String,
        endTime: String,
        notes: String?
    ) async -> Result<Void, Error> {   // Return Void on success

        guard let base = SupabaseConfig.url else {
            return .failure(AppError(message: "Not configured"))
        }

        let token = await freshToken()
        let url = base.appendingPathComponent("rest/v1/staff_shifts")

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("return=representation", forHTTPHeaderField: "Prefer")

        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        df.timeZone = TimeZone.current

        var body: [String: Any] = [
            "staff_id": staffId.uuidString.lowercased(),
            "shift_date": df.string(from: date),
            "start_time": startTime,
            "end_time": endTime
        ]
        if let n = notes, !n.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            body["notes"] = n.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0

            guard (200...299).contains(status) else {
                let errorMsg = (try? JSONDecoder().decode([String: String].self, from: data))?["message"]
                    ?? "Server error (\(status))"
                return .failure(AppError(message: errorMsg))
            }

            // Success – ignore response body
            return .success(())

        } catch {
            return .failure(error)
        }
    }
    func updateShift(id: UUID, staffId: UUID, date: Date, startTime: String, endTime: String, notes: String?) async -> Result<Void, Error> {
        guard let base = SupabaseConfig.url else { return .failure(AppError(message: "Not configured")) }
        let token = await freshToken()
        // Construct URL with filter by id
        var comps = URLComponents(url: base.appendingPathComponent("rest/v1/staff_shifts"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [URLQueryItem(name: "id", value: "eq.\(id.uuidString.lowercased())")]
        var req = URLRequest(url: comps.url!)
        req.httpMethod = "PATCH"
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("return=representation", forHTTPHeaderField: "Prefer") // optional, to get updated object back

        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        df.timeZone = TimeZone.current

        var body: [String: Any] = [
            "shift_date": df.string(from: date),
            "start_time": startTime,
            "end_time": endTime
        ]
        if let n = notes, !n.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            body["notes"] = n
        } else {
            body["notes"] = NSNull() // explicitly set to null if empty
        }
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200...299).contains(status) else {
                let errorMsg = (try? JSONDecoder().decode([String: String].self, from: data))?["message"] ?? "Server error (\(status))"
                return .failure(AppError(message: errorMsg))
            }
            return .success(())
        } catch {
            return .failure(error)
        }
    }
    /// Delete a shift row by its UUID.
    func deleteShift(id: UUID) async -> String? {
        guard let base = SupabaseConfig.url else { return "Not configured" }
        let token = await freshToken()
        var comps = URLComponents(
            url: base.appendingPathComponent("rest/v1/staff_shifts"),
            resolvingAgainstBaseURL: false
        )!
        comps.queryItems = [
            URLQueryItem(name: "id", value: "eq.\(id.uuidString.lowercased())")
        ]
        var req = URLRequest(url: comps.url!)
        req.httpMethod = "DELETE"
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)",      forHTTPHeaderField: "Authorization")
        req.setValue("application/json",      forHTTPHeaderField: "Accept")
        guard let (_, resp) = try? await URLSession.shared.data(for: req) else {
            return "Network error"
        }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else { return "Server error (\(status))" }
        return nil
    }

    // MARK: - Helpers

    private func humanizeServerError(_ error: String, status: Int?) -> String {
        switch error {
        case "forbidden": return "Access denied. Your account may not have admin privileges."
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
        default:
            if reason.hasPrefix("invite_failed:") {
                return reason.replacingOccurrences(of: "invite_failed: ", with: "Invite error: ")
            }
            return reason.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }
}

// MARK: - Main View (Departments)

struct AdminStaffManagementView: View {
    @EnvironmentObject var auth: AuthService

    let embedsInNavigationStack: Bool

    @StateObject private var vm = StaffManagementViewModel()
    @State private var searchText = ""
    @State private var selectedType: DepartmentType = .medical
    @State private var showAddDepartment = false
    @State private var showAddStaff = false
    @State private var showAddWard = false
    @State private var showCSVUpload = false

    private let accentColor: Color = .teal

    private var filteredDepartments: [Department] {
        var list = vm.departments.filter { $0.departmentType == selectedType && $0.isActive }
        if !searchText.isEmpty {
            list = list.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
        }
        return list.sorted { $0.name < $1.name }
    }

    private func staffCount(for dept: Department) -> Int {
        vm.staff.filter { $0.departmentId == dept.id }.count
    }

    private var totalDoctors: Int { vm.staff.filter { $0.role == .doctor }.count }
    private var totalNurses: Int { vm.staff.filter { $0.role == .nurse }.count }
    private var totalOther: Int { vm.staff.filter { $0.role != .doctor && $0.role != .nurse }.count }

    init(embedsInNavigationStack: Bool = true) {
        self.embedsInNavigationStack = embedsInNavigationStack
    }

    var body: some View {
        Group {
            if embedsInNavigationStack {
                NavigationStack {
                    content
                }
            } else {
                content
            }
        }
    }

    private var content: some View {
            ScrollView {
                VStack(spacing: 12) {
                    Picker("Type", selection: $selectedType) {
                        Text("Medical").tag(DepartmentType.medical)
                        Text("Supporting").tag(DepartmentType.staff)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 20)
                    .padding(.top, 6)

//                    ScrollView(.horizontal, showsIndicators: false) {
//                        HStack(spacing: 12) {
//                            DashboardStatPill(icon: "calendar.badge.clock", label: "Assigned", value: "\(vm.appointmentSummary.assigned)", color: .orange)
//                            DashboardStatPill(icon: "checkmark.seal.fill", label: "Completed", value: "\(vm.appointmentSummary.completed)", color: .green)
//                            DashboardStatPill(icon: "clock.arrow.circlepath", label: "Upcoming", value: "\(vm.appointmentSummary.upcoming)", color: .blue)
//                        }
//                        .padding(.horizontal, 20)
//                    }

                    // Stats strip
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            StaffStatPill(icon: "person.3.fill", label: "Total Staff", value: vm.staff.count, color: accentColor)
                            StaffStatPill(icon: "stethoscope", label: "Doctors", value: totalDoctors, color: .teal)
                            StaffStatPill(icon: "cross.case.fill", label: "Nurses", value: totalNurses, color: .blue)
                            StaffStatPill(icon: "flask.fill", label: "Other", value: totalOther, color: .orange)
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 4)
                    }

                    if vm.isLoading {
                        ProgressView().padding(.top, 60)
                    } else if filteredDepartments.isEmpty {
                        EmptyStateView(
                            icon: "building.2.crop.circle",
                            title: "No Departments",
                            message: searchText.isEmpty
                                ? "Add a department using the + menu."
                                : "No departments match '\(searchText)'."
                        )
                        .padding(.top, 20)
                    } else {
                        ForEach(Array(filteredDepartments.enumerated()), id: \.element.id) { index, dept in
                            NavigationLink {
                                DepartmentStaffView(department: dept, vm: vm)
                            } label: {
                                DepartmentCard(
                                    dept: dept,
                                    staffCount: staffCount(for: dept)
                                )
                            }
                            .buttonStyle(.plain)
                            .animateOnAppear(delay: Double(index) * 0.05)
                        }
                    }

                    Spacer(minLength: 40)
                }
            }
            .background {
                RadialGradient(
                    colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                    center: .top, startRadius: 10, endRadius: 1000
                )
                .ignoresSafeArea()
            }
            .navigationTitle("Staff Management")
            .searchable(text: $searchText, prompt: "Search departments")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { showAddDepartment = true } label: {
                            Label("Add Department", systemImage: "building.2.fill")
                        }
                        Button { showAddStaff = true } label: {
                            Label("Add Staff", systemImage: "person.badge.plus")
                        }
                        Button { showAddWard = true } label: {
                            Label("Add Ward", systemImage: "bed.double.fill")
                        }
                        Button { showCSVUpload = true } label: {
                            Label("Upload CSV", systemImage: "doc.badge.plus")
                        }
                    } label: {
                        Image(systemName: "plus")
                            .foregroundStyle(accentColor.gradient)
                    }
                }
            }
            .sheet(isPresented: $showAddDepartment) {
                AddDepartmentSheet(defaultType: selectedType, vm: vm)
            }
            .sheet(isPresented: $showAddStaff) {
                AddStaffSheet(vm: vm) { Task { await vm.reload() } }
            }
            .sheet(isPresented: $showAddWard) {
                AddWardSheet(vm: vm) { Task { await vm.reload() } }
            }
            .sheet(isPresented: $showCSVUpload) {
                CSVUploadSheet(vm: vm) { Task { await vm.reload() } }
            }
            .task {
                vm.authService = auth
                guard let token = auth.currentAccessToken else { return }
                await vm.load(accessToken: token)
            }
            .onChange(of: auth.currentAccessToken) { _, newToken in
                if let token = newToken { vm.updateToken(token) }
            }
            .refreshable { await vm.reload() }
    }
}

// MARK: - Department Card

private struct DepartmentCard: View {
    let dept: Department
    let staffCount: Int

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(Color.purple.opacity(0.12))
                    .frame(width: 50, height: 50)
                Image(systemName: dept.departmentType == .medical ? "cross.case.fill" : "person.3.fill")
                    .font(.title3)
                    .foregroundStyle(Color.purple.gradient)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(dept.name)
                    .font(.headline)
                    .foregroundStyle(.primary)
                Text("\(staffCount) staff member\(staffCount == 1 ? "" : "s")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(16)
        .glassCard()
        .padding(.horizontal, 20)
    }
}

// MARK: - Staff Stat Pill

private struct StaffStatPill: View {
    let icon: String
    let label: String
    let value: Int
    let color: Color

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.subheadline.bold())
                .foregroundStyle(color)

            Text("\(value)")
                .font(.headline.bold().monospacedDigit())
                .foregroundStyle(.primary)

            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.white.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color.white.opacity(0.15), lineWidth: 1)
        )
    }
}

// MARK: - Department Staff View

struct DepartmentStaffView: View {
    let department: Department
    @ObservedObject var vm: StaffManagementViewModel
    @State private var searchText = ""
    @State private var showEditDepartment = false

    private let accentColor: Color = .teal

    private var allDeptStaff: [StaffRow] { vm.staff.filter { $0.departmentId == department.id } }

    private var departmentStaff: [StaffRow] {
        guard !searchText.isEmpty else { return allDeptStaff }
        return allDeptStaff.filter {
            $0.fullName.localizedCaseInsensitiveContains(searchText) ||
            $0.email.localizedCaseInsensitiveContains(searchText) ||
            ($0.employeeCode?.localizedCaseInsensitiveContains(searchText) ?? false) ||
            $0.role.displayName.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if vm.isLoading {
                    ProgressView().padding(.top, 60)
                } else if departmentStaff.isEmpty {
                    EmptyStateView(
                        icon: "person.3.fill",
                        title: "No Staff",
                        message: searchText.isEmpty
                            ? "No staff assigned to \(department.name)."
                            : "No staff match '\(searchText)'."
                    )
                    .padding(.top, 20)
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(Array(departmentStaff.enumerated()), id: \.element.id) { index, member in
                            NavigationLink {
                                StaffDetailView(staffId: member.id, vm: vm)
                            } label: {
                                StaffListCard(member: member)
                            }
                            .buttonStyle(.plain)
                            .animateOnAppear(delay: Double(index) * 0.04)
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
        .navigationTitle(department.name)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: "Search staff")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showEditDepartment = true
                } label: {
                    Image(systemName: "square.and.pencil")
                        .foregroundStyle(accentColor.gradient)
                }
            }
        }
        .sheet(isPresented: $showEditDepartment) {
            // Use live dept from vm so changes are reflected immediately
            let liveDept = vm.departments.first { $0.id == department.id } ?? department
            EditDepartmentSheet(department: liveDept, vm: vm)
        }
    }
}

// MARK: - Edit Department Sheet

private struct EditDepartmentSheet: View {
    @Environment(\.dismiss) private var dismiss
    let department: Department
    @ObservedObject var vm: StaffManagementViewModel

    @State private var name: String
    @State private var description: String
    @State private var keywords: String
    @State private var departmentType: DepartmentType
    @State private var isLoading = false
    @State private var errorMessage: String?

    private let accentColor: Color = .teal

    init(department: Department, vm: StaffManagementViewModel) {
        self.department = department
        self.vm = vm
        _name = State(initialValue: department.name)
        _description = State(initialValue: department.description ?? "")
        _keywords = State(initialValue: department.symptomKeywords.joined(separator: ", "))
        _departmentType = State(initialValue: department.departmentType)
    }

    private var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    VStack(spacing: 16) {
                        FloatingTextField(icon: "building.2.fill", placeholder: "Department Name", text: $name, accentColor: accentColor)
                        FloatingTextField(icon: "text.alignleft", placeholder: "Description (optional)", text: $description, accentColor: accentColor)
                        FloatingTextField(icon: "tag.fill", placeholder: "Keywords (comma separated)", text: $keywords, accentColor: accentColor)

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Department Type")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Picker("Type", selection: $departmentType) {
                                Text("Medical").tag(DepartmentType.medical)
                                Text("Supporting").tag(DepartmentType.staff)
                            }
                            .pickerStyle(.segmented)
                        }
                    }
                    .padding(20)
                    .glassCard()
                    .padding(.horizontal, 20)

                    if let err = errorMessage {
                        ErrorTextView(message: err).padding(.horizontal, 20)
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
                    .disabled(!isValid || isLoading)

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
            .navigationTitle("Edit Department")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(.red)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await save() }
                    } label: {
                        if isLoading {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(accentColor.gradient)
                                .font(.title3)
                        }
                    }
                    .disabled(!isValid || isLoading)
                }
            }
        }
    }

    private func save() async {
        errorMessage = nil
        isLoading = true
        let parsedKeywords = keywords
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        let draft = DepartmentDraft(
            name: name,
            description: description,
            departmentType: departmentType,
            symptomKeywords: Array(Set(parsedKeywords)).sorted()
        )
        if let err = await vm.updateDepartment(id: department.id, draft: draft) {
            errorMessage = err
        } else {
            dismiss()
        }
        isLoading = false
    }
}

// MARK: - Staff List Card

private struct StaffListCard: View {
    let member: StaffRow

    var body: some View {
        HStack(spacing: 14) {
            ProfileAvatarView(initials: member.initials, size: 46, color: member.role.color)

            VStack(alignment: .leading, spacing: 4) {
                Text(member.fullName)
                    .font(.headline)
                    .foregroundStyle(.primary)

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

                if let desig = member.designation, !desig.isEmpty {
                    Text(desig)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(14)
        .glassCard()
    }
}

// MARK: - Staff Detail View

struct StaffDetailView: View {
    let staffId: UUID
    @ObservedObject var vm: StaffManagementViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var showEdit = false
    @State private var showDeleteConfirm = false
    @State private var deleteError: String?
    @State private var isDeleting = false
    @State private var detailTab: StaffDetailTab = .profile

    enum StaffDetailTab: String, CaseIterable {
        case profile  = "Profile"
        case schedule = "Schedule"
    }

    private let accentColor: Color = .teal

    private var staff: StaffRow? {
        vm.staff.first { $0.id == staffId }
    }

    private var department: Department? {
        guard let deptId = staff?.departmentId else { return nil }
        return vm.departments.first { $0.id == deptId }
    }

    private var showsDetailTabs: Bool {
        guard let member = staff else { return false }
        return member.role == .doctor || member.supportsAdminShiftScheduling
    }

    var body: some View {
        Group {
            if let member = staff {
                detailContent(member)
            } else {
                Color.clear.onAppear { dismiss() }
            }
        }
        .background {
            RadialGradient(
                colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                center: .top, startRadius: 10, endRadius: 1000
            )
            .ignoresSafeArea()
        }
    }

    @ViewBuilder
    private func detailContent(_ member: StaffRow) -> some View {
        ScrollView {
            VStack(spacing: 20) {
                // Header card
                VStack(spacing: 14) {
                    ProfileAvatarView(initials: member.initials, size: 80, color: member.role.color)

                    VStack(spacing: 6) {
                        Text(member.fullName)
                            .font(.title2.bold())

                        Label(member.role.displayName, systemImage: member.role.icon)
                            .font(.subheadline.bold())
                            .foregroundStyle(member.role.color)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background { Capsule().fill(member.role.color.opacity(0.12)) }

                        if let code = member.employeeCode {
                            Text("Employee ID: \(code)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 20)
                .padding(.bottom, 8)

                // Segmented tab picker for doctors + rest staff schedule
                if showsDetailTabs {
                    Picker("Detail", selection: $detailTab) {
                        ForEach(StaffDetailTab.allCases, id: \.self) { tab in
                            Text(tab.rawValue).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 20)
                }

                if member.role == .doctor && detailTab == .schedule {
                    // Schedule tab
                    DoctorScheduleAdminView(doctorId: member.id)
                        .padding(.horizontal, 20)
                } else if member.supportsAdminShiftScheduling && detailTab == .schedule {
                    StaffShiftScheduleAdminView(member: member, vm: vm)
                        .padding(.horizontal, 20)
                } else {
                    // Profile tab (default for all roles)
                    VStack(spacing: 0) {
                        detailRow(icon: "envelope.fill", label: "Email", value: member.email, color: .blue)

                        if let desig = member.designation, !desig.isEmpty {
                            Divider().padding(.leading, 56)
                            detailRow(icon: "briefcase.fill", label: "Designation", value: desig, color: accentColor)
                        }

                        if let lic = member.licenseNo, !lic.isEmpty {
                            Divider().padding(.leading, 56)
                            detailRow(icon: "checkmark.seal.fill", label: "License No.", value: lic, color: .green)
                        }

                        if let spec = member.specialization, !spec.isEmpty {
                            Divider().padding(.leading, 56)
                            detailRow(icon: "stethoscope", label: "Specialization", value: spec, color: .teal)
                        }

                        Divider().padding(.leading, 56)
                        detailRow(
                            icon: "building.2.fill",
                            label: "Department",
                            value: department?.name ?? "Unassigned",
                            color: .purple
                        )
                    }
                    .glassCard()
                    .padding(.horizontal, 20)
                }

                if let err = deleteError {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                }

                Spacer(minLength: 40)
            }
            .padding(.top, 16)
        }
        .navigationTitle(member.fullName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    showEdit = true
                } label: {
                    Image(systemName: "pencil")
                }

                Button(role: .destructive) {
                    showDeleteConfirm = true
                } label: {
                    if isDeleting {
                        ProgressView()
                    } else {
                        Image(systemName: "trash")
                            .foregroundStyle(.red)
                    }
                }
                .disabled(isDeleting)
            }
        }
        .sheet(isPresented: $showEdit) {
            EditStaffSheet(vm: vm, member: member)
        }
        .alert("Remove Staff Member?", isPresented: $showDeleteConfirm) {
            Button("Cancel", role: .cancel) { }
            Button("Remove", role: .destructive) {
                Task { await deleteStaff(member) }
            }
        } message: {
            Text("This will deactivate \(member.fullName)'s account. They will no longer be able to sign in.")
        }
    }

    @ViewBuilder
    private func detailRow(icon: String, label: String, value: String, color: Color) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.body)
                .foregroundStyle(color)
                .frame(width: 24)
                .padding(.leading, 16)

            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.body)
            }

            Spacer()
        }
        .padding(.vertical, 12)
        .padding(.trailing, 16)
    }

    private func deleteStaff(_ member: StaffRow) async {
        isDeleting = true
        if let err = await vm.removeStaff(id: member.id) {
            deleteError = err
            isDeleting = false
        }
        // vm.staff no longer has this member → computed staff becomes nil → onAppear dismiss
    }
}

// MARK: - Add Department Sheet

private struct AddDepartmentSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var vm: StaffManagementViewModel

    @State private var name = ""
    @State private var description = ""
    @State private var keywords = ""
    @State private var departmentType: DepartmentType
    @State private var isLoading = false
    @State private var errorMessage: String?

    private let accentColor: Color = .teal

    init(defaultType: DepartmentType, vm: StaffManagementViewModel) {
        _departmentType = State(initialValue: defaultType)
        self.vm = vm
    }

    private var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    VStack(spacing: 16) {
                        FloatingTextField(icon: "building.2.fill", placeholder: "Department Name", text: $name, accentColor: accentColor)
                        FloatingTextField(icon: "text.alignleft", placeholder: "Description (optional)", text: $description, accentColor: accentColor)
                        FloatingTextField(icon: "tag.fill", placeholder: "Keywords (comma separated)", text: $keywords, accentColor: accentColor)

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Department Type")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Picker("Type", selection: $departmentType) {
                                Text("Medical").tag(DepartmentType.medical)
                                Text("Supporting").tag(DepartmentType.staff)
                            }
                            .pickerStyle(.segmented)
                        }
                    }
                    .padding(20)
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
                                Image(systemName: "plus.circle.fill")
                                    .foregroundStyle(accentColor.gradient)
                            }
                            Text("Create Department")
                                .font(.headline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glassProminent)
                    .tint(accentColor)
                    .padding(.horizontal, 20)
                    .disabled(!isValid || isLoading)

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
            .navigationTitle("Add Department")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(.red)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await save() }
                    } label: {
                        if isLoading {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(accentColor.gradient)
                                .font(.title3)
                        }
                    }
                    .disabled(!isValid || isLoading)
                }
            }
        }
    }

    private func save() async {
        errorMessage = nil
        isLoading = true
        let parsedKeywords = keywords
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        let draft = DepartmentDraft(
            name: name,
            description: description,
            departmentType: departmentType,
            symptomKeywords: Array(Set(parsedKeywords)).sorted()
        )
        if let err = await vm.createDepartment(draft: draft) {
            errorMessage = err
        } else {
            dismiss()
        }
        isLoading = false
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
    @State private var successInviteLink: String = ""

    private let accentColor: Color = .teal
    private let staffRoles: [UserRole] = [.doctor, .nurse, .labStaff, .pharmacyStaff]

    // Auto-assigned department for non-doctor roles
    private var autoAssignedDept: Department? {
        switch role {
        case .nurse:
            return vm.departments.first { $0.name.localizedCaseInsensitiveContains("nurs") }
        case .labStaff:
            return vm.departments.first { $0.name.localizedCaseInsensitiveContains("lab") }
        case .pharmacyStaff:
            return vm.departments.first {
                $0.name.localizedCaseInsensitiveContains("pharma") ||
                $0.name.localizedCaseInsensitiveContains("pharmacy")
            }
        default:
            return nil
        }
    }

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
                        .foregroundStyle(.red)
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
                if successEmailSent {
                    Label("Invite email sent", systemImage: "envelope.fill")
                        .font(.subheadline).foregroundStyle(.secondary)
                } else {
                    Label("Email couldn't be sent — share the link below", systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline).foregroundStyle(.orange).multilineTextAlignment(.center)
                }
            }
            if !successInviteLink.isEmpty {
                VStack(spacing: 10) {
                    Text(successInviteLink)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background { RoundedRectangle(cornerRadius: 10).glassEffect(in: .rect(cornerRadius: 10)) }
                    Button {
                        UIPasteboard.general.string = successInviteLink
                    } label: {
                        Label("Copy Invite Link", systemImage: "doc.on.doc")
                            .font(.subheadline.bold()).frame(maxWidth: .infinity)
                    }
                    .controlSize(.large).buttonStyle(.glassProminent).tint(.blue)
                }
                .padding(.horizontal, 20)
            }
            Button("Done") { onSuccess(); dismiss() }
                .controlSize(.large).buttonStyle(.glassProminent).tint(accentColor)
                .padding(.horizontal, 30)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
    }

    @ViewBuilder
    private var formContent: some View {
        // Basic info
        VStack(spacing: 14) {
            FloatingTextField(icon: "person.fill", placeholder: "Full Name", text: $fullName, accentColor: accentColor)
            FloatingTextField(icon: "envelope.fill", placeholder: "Email", text: $email, accentColor: accentColor)
                .keyboardType(.emailAddress).autocorrectionDisabled().textInputAutocapitalization(.never)
        }
        .padding(16).glassCard().padding(.horizontal, 20)

        // Role selection — pill chips
        VStack(alignment: .leading, spacing: 10) {
            Text("Role").font(.caption.bold()).foregroundStyle(.secondary).padding(.horizontal, 4)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(staffRoles, id: \.self) { r in
                    Button {
                        withAnimation(.spring(response: 0.3)) { role = r; licenseNo = ""; specialization = "" }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: r.icon)
                                .font(.subheadline.bold())
                                .foregroundStyle(role == r ? .white : r.color)
                            Text(r.displayName)
                                .font(.subheadline.bold())
                                .foregroundStyle(role == r ? .white : .primary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .background {
                            Capsule()
                                .fill(role == r ? r.color : r.color.opacity(0.10))
                                .overlay(
                                    Capsule()
                                        .strokeBorder(role == r ? r.color : r.color.opacity(0.25), lineWidth: 1.5)
                                )
                                .glassEffect(in: .capsule)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 20)

        // Details
        VStack(spacing: 14) {
            FloatingTextField(icon: "briefcase.fill", placeholder: "Designation", text: $designation, accentColor: accentColor)

            if role == .doctor {
                // Doctor: let admin choose any medical department
                let medicalDepts = vm.departments.filter { $0.departmentType == .medical }
                if !medicalDepts.isEmpty {
                    Menu {
                        Button("None") { selectedDeptId = nil }
                        ForEach(medicalDepts) { dept in
                            Button(dept.name) { selectedDeptId = dept.id }
                        }
                    } label: {
                        HStack(spacing: 16) {
                            ZStack {
                                Circle()
                                    .fill(accentColor.opacity(0.08))
                                    .frame(width: 44, height: 44)
                                Image(systemName: "building.2.fill")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundColor(accentColor.opacity(0.7))
                            }
                            Text(vm.departments.first { $0.id == selectedDeptId }?.name ?? "Department")
                                .font(.system(size: 17))
                                .foregroundColor(selectedDeptId == nil ? .secondary : .primary)
                            Spacer()
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer().frame(width: 8)
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 16)
                        .glassEffect(in: .capsule)
                    }
                    .buttonStyle(.plain)
                }
            } else if let autoDept = autoAssignedDept {
                // Other roles: show read-only auto-assigned department
                HStack(spacing: 16) {
                    ZStack {
                        Circle()
                            .fill(accentColor.opacity(0.08))
                            .frame(width: 44, height: 44)
                        Image(systemName: "building.2.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(accentColor.opacity(0.7))
                    }
                    Text(autoDept.name)
                        .font(.system(size: 17))
                        .foregroundColor(.primary)
                    Spacer()
                    Image(systemName: "lock.fill")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    Spacer().frame(width: 8)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 16)
                .glassEffect(in: .capsule)
            }

            FloatingTextField(icon: "checkmark.seal.fill", placeholder: "License No. (optional)", text: $licenseNo, accentColor: accentColor)
            if role == .doctor {
                FloatingTextField(icon: "stethoscope", placeholder: "Specialization", text: $specialization, accentColor: accentColor)
            }
        }
        .padding(16).glassCard().padding(.horizontal, 20)

        if let err = errorMessage {
            ErrorTextView(message: err).padding(.horizontal, 20)
        }

        Button { Task { await submit() } } label: {
            HStack(spacing: 10) {
                if isLoading { ProgressView().tint(.primary) }
                else { Image(systemName: "person.badge.plus").font(.title3).foregroundStyle(accentColor.gradient) }
                Text("Add Staff Member").font(.headline.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
        }
        .controlSize(.large).buttonStyle(.glassProminent).tint(accentColor)
        .padding(.horizontal, 20).disabled(!canSubmit || isLoading)
    }

    private func submit() async {
        errorMessage = nil
        isLoading = true
        let resolvedDeptId: UUID? = role == .doctor ? selectedDeptId : autoAssignedDept?.id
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
        case .success(let code, let emailSent, let link):
            successEmailSent = emailSent
            successInviteLink = link
            withAnimation { successCode = code }
        case .failure(let reason):
            errorMessage = reason
        }
        isLoading = false
    }
}

// MARK: - Add Ward Sheet

private struct AddWardSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var vm: StaffManagementViewModel
    let onSuccess: () -> Void

    @State private var wardName = ""
    @State private var bedNumber = ""
    @State private var isLoading = false
    @State private var errorMessage: String?

    private let accentColor: Color = .teal

    private var isValid: Bool {
        !wardName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !bedNumber.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    VStack(spacing: 16) {
                        FloatingTextField(
                            icon: "building.2.fill",
                            placeholder: "Ward Name",
                            text: $wardName,
                            accentColor: accentColor
                        )
                        FloatingTextField(
                            icon: "bed.double.fill",
                            placeholder: "Bed Number",
                            text: $bedNumber,
                            accentColor: accentColor
                        )
                    }
                    .padding(20)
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
                                Image(systemName: "plus.circle.fill")
                                    .foregroundStyle(accentColor.gradient)
                            }
                            Text("Create Ward")
                                .font(.headline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glassProminent)
                    .tint(accentColor)
                    .padding(.horizontal, 20)
                    .disabled(!isValid || isLoading)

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
            .navigationTitle("Add Ward")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(.red)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await save() }
                    } label: {
                        if isLoading {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(accentColor.gradient)
                                .font(.title3)
                        }
                    }
                    .disabled(!isValid || isLoading)
                }
            }
        }
    }

    private func save() async {
        errorMessage = nil
        isLoading = true
        let draft = WardDraft(wardName: wardName, bedNumber: bedNumber)
        if let err = await vm.createWard(draft: draft) {
            errorMessage = err
            isLoading = false
            return
        }
        onSuccess()
        isLoading = false
        dismiss()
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

    private let accentColor: Color = .teal

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if let result { resultView(result) }
                    else if parsedRows.isEmpty { uploadPromptView }
                    else { previewView }
                }
                .padding(.top, 16).padding(.bottom, 40)
            }
            .background {
                RadialGradient(colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)], center: .top, startRadius: 10, endRadius: 1000).ignoresSafeArea()
            }
            .navigationTitle("CSV Upload").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() }.foregroundStyle(.red) } }
            .fileImporter(isPresented: $showFilePicker, allowedContentTypes: [.commaSeparatedText]) { handleFilePick($0) }
        }
    }

    @ViewBuilder private var uploadPromptView: some View {
        VStack(spacing: 24) {
            VStack(spacing: 12) {
                Image(systemName: "doc.badge.plus").font(.system(size: 52)).foregroundStyle(accentColor.gradient)
                Text("Upload Staff CSV").font(.title3.bold())
                Text("Provision multiple staff members at once.\nEach row creates an account and emails credentials.")
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding(30).frame(maxWidth: .infinity).glassCard().padding(.horizontal, 20)

            VStack(alignment: .leading, spacing: 8) {
                Text("Required columns:").font(.caption.bold()).foregroundStyle(.secondary)
                Text("full_name, email, role, designation")
                    .font(.system(.caption, design: .monospaced)).padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background { RoundedRectangle(cornerRadius: 8).glassEffect(in: .rect(cornerRadius: 8)) }
                Text("Optional columns:").font(.caption.bold()).foregroundStyle(.secondary).padding(.top, 4)
                Text("department, license_no, specialization")
                    .font(.system(.caption, design: .monospaced)).padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background { RoundedRectangle(cornerRadius: 8).glassEffect(in: .rect(cornerRadius: 8)) }
                Text("Valid roles: doctor, nurse, lab_staff, pharmacy_staff, admin").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 20)

            if let err = parseError { ErrorTextView(message: err).padding(.horizontal, 20) }

            Button { showFilePicker = true } label: {
                Label("Choose CSV File", systemImage: "folder").font(.headline.weight(.semibold)).frame(maxWidth: .infinity)
            }
            .controlSize(.large).buttonStyle(.glassProminent).tint(accentColor).padding(.horizontal, 20)
        }
    }

    @ViewBuilder private var previewView: some View {
        VStack(spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(parsedRows.count) staff ready to provision").font(.headline)
                    Text("Review before confirming").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Change File") { withAnimation { parsedRows = []; parseError = nil } }
                    .font(.caption.weight(.semibold)).foregroundStyle(accentColor)
            }
            .padding(.horizontal, 20)

            LazyVStack(spacing: 10) {
                ForEach(Array(parsedRows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 12) {
                        Image(systemName: row.role.icon).font(.title3).foregroundStyle(row.role.color).frame(width: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.fullName).font(.subheadline.bold())
                            Text(row.email).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(row.role.displayName).font(.caption.bold()).padding(.horizontal, 10).padding(.vertical, 4)
                            .foregroundStyle(row.role.color).background { Capsule().glassEffect(in: .capsule) }
                    }
                    .padding(12).glassCard().padding(.horizontal, 20)
                }
            }

            Button { Task { await provisionAll() } } label: {
                HStack(spacing: 10) {
                    if isProvisioning { ProgressView().tint(.primary) }
                    else { Image(systemName: "person.3.fill").foregroundStyle(accentColor.gradient) }
                    Text(isProvisioning ? "Provisioning…" : "Provision All (\(parsedRows.count))").font(.headline.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
            }
            .controlSize(.large).buttonStyle(.glassProminent).tint(accentColor).padding(.horizontal, 20).disabled(isProvisioning)
        }
    }

    @ViewBuilder private func resultView(_ res: BulkProvisionResult) -> some View {
        VStack(spacing: 20) {
            VStack(spacing: 10) {
                Image(systemName: res.failed.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 52)).foregroundStyle(res.failed.isEmpty ? Color.green.gradient : Color.orange.gradient)
                Text("Provisioning Complete").font(.title3.bold())
                Text("\(res.succeeded.count) succeeded · \(res.failed.count) failed").font(.subheadline).foregroundStyle(.secondary)
            }.padding(.horizontal, 20)

            if !res.succeeded.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Succeeded (\(res.succeeded.count))").font(.caption.bold()).foregroundStyle(.secondary).padding(.horizontal, 20)
                    LazyVStack(spacing: 8) {
                        ForEach(res.succeeded, id: \.email) { s in
                            HStack {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                                Text(s.email).font(.subheadline)
                                Spacer()
                                Text("ID \(s.employeeCode)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }.padding(12).glassCard().padding(.horizontal, 20)
                        }
                    }
                }
            }

            if !res.failed.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Failed (\(res.failed.count))").font(.caption.bold()).foregroundStyle(.secondary).padding(.horizontal, 20)
                    LazyVStack(spacing: 8) {
                        ForEach(res.failed, id: \.email) { f in
                            HStack(spacing: 10) {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(f.email).font(.subheadline)
                                    Text(f.reason).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                            }.padding(12).glassCard().padding(.horizontal, 20)
                        }
                    }
                }
            }

            Button("Done") { if !res.succeeded.isEmpty { onSuccess() }; dismiss() }
                .controlSize(.large).buttonStyle(.glassProminent).tint(accentColor).padding(.horizontal, 20)
        }
    }

    private func handleFilePick(_ res: Result<URL, Error>) {
        parseError = nil; parsedRows = []
        switch res {
        case .failure(let e): parseError = e.localizedDescription
        case .success(let url):
            guard url.startAccessingSecurityScopedResource() else { parseError = "Cannot access file."; return }
            defer { url.stopAccessingSecurityScopedResource() }
            do {
                let raw = try String(contentsOf: url, encoding: .utf8)
                let rows = try parseCSV(raw)
                if rows.isEmpty { parseError = "No valid rows found in CSV." }
                else { parsedRows = rows }
            } catch { parseError = error.localizedDescription }
        }
    }

    private func parseCSV(_ raw: String) throws -> [StaffProvisionPayload] {
        var lines = raw.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard let headerLine = lines.first else {
            throw NSError(domain: "CSV", code: 0, userInfo: [NSLocalizedDescriptionKey: "Empty file"])
        }
        lines.removeFirst()
        let cols = headerLine.lowercased().components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        func idx(_ name: String) -> Int? { cols.firstIndex(of: name) }
        guard let nameIdx = idx("full_name"), let emailIdx = idx("email"),
              let roleIdx = idx("role"), let desigIdx = idx("designation") else {
            throw NSError(domain: "CSV", code: 1, userInfo: [NSLocalizedDescriptionKey: "CSV must have: full_name, email, role, designation"])
        }
        let deptIdx = idx("department"); let licIdx = idx("license_no"); let specIdx = idx("specialization")
        var rows: [StaffProvisionPayload] = []
        for line in lines {
            let parts = line.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            func val(_ i: Int?) -> String { i.flatMap { $0 < parts.count ? parts[$0] : nil } ?? "" }
            let roleStr = val(roleIdx).lowercased()
            guard let role = UserRole(rawValue: roleStr), role != .patient else { continue }
            let deptName = val(deptIdx)
            let deptId = deptName.isEmpty ? nil : vm.departments.first { $0.name.localizedCaseInsensitiveCompare(deptName) == .orderedSame }?.id
            rows.append(StaffProvisionPayload(fullName: val(nameIdx), email: val(emailIdx).lowercased(), role: role,
                designation: val(desigIdx), departmentId: deptId, licenseNo: val(licIdx), specialization: val(specIdx)))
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

    private let accentColor: Color = .teal

    init(vm: StaffManagementViewModel, member: StaffRow) {
        self.vm = vm
        self.member = member
        _fullName = State(initialValue: member.fullName)
        _designation = State(initialValue: member.designation ?? "")
        _licenseNo = State(initialValue: member.licenseNo ?? "")
        _specialization = State(initialValue: member.specialization ?? "")
        _selectedDeptId = State(initialValue: member.departmentId)
    }

    private var hasChanges: Bool {
        fullName.trimmingCharacters(in: .whitespacesAndNewlines) != member.fullName ||
        designation.trimmingCharacters(in: .whitespacesAndNewlines) != (member.designation ?? "") ||
        licenseNo.trimmingCharacters(in: .whitespacesAndNewlines) != (member.licenseNo ?? "") ||
        specialization.trimmingCharacters(in: .whitespacesAndNewlines) != (member.specialization ?? "") ||
        selectedDeptId != member.departmentId
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    HStack(spacing: 14) {
                        ProfileAvatarView(initials: member.initials, size: 56, color: member.role.color)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(member.fullName).font(.headline)
                            Label(member.role.displayName, systemImage: member.role.icon).font(.caption.bold()).foregroundStyle(member.role.color)
                            if let code = member.employeeCode { Text("ID \(code)").font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                        }
                        Spacer()
                    }
                    .padding(16).glassCard().padding(.horizontal, 20)

                    VStack(spacing: 14) {
                        FloatingTextField(icon: "person.fill", placeholder: "Full Name", text: $fullName, accentColor: accentColor)
                        FloatingTextField(icon: "briefcase.fill", placeholder: "Designation", text: $designation, accentColor: accentColor)
                        if member.role == .doctor, !vm.departments.isEmpty {
                            Menu {
                                Button("None") { selectedDeptId = nil }
                                ForEach(vm.departments.filter { $0.departmentType == .medical }) { dept in
                                    Button(dept.name) { selectedDeptId = dept.id }
                                }
                            } label: {
                                HStack(spacing: 16) {
                                    ZStack {
                                        Circle()
                                            .fill(accentColor.opacity(0.08))
                                            .frame(width: 44, height: 44)
                                        Image(systemName: "building.2.fill")
                                            .font(.system(size: 18, weight: .semibold))
                                            .foregroundColor(accentColor.opacity(0.7))
                                    }
                                    Text(vm.departments.first { $0.id == selectedDeptId }?.name ?? "Department")
                                        .font(.system(size: 17))
                                        .foregroundColor(selectedDeptId == nil ? .secondary : .primary)
                                    Spacer()
                                    Image(systemName: "chevron.up.chevron.down")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Spacer().frame(width: 8)
                                }
                                .padding(.horizontal, 18)
                                .padding(.vertical, 16)
                                .glassEffect(in: .capsule)
                            }
                            .buttonStyle(.plain)
                        }
                        if member.role != .admin {
                            FloatingTextField(icon: "checkmark.seal.fill", placeholder: "License No.", text: $licenseNo, accentColor: accentColor)
                        }
                        if member.role == .doctor {
                            FloatingTextField(icon: "stethoscope", placeholder: "Specialization", text: $specialization, accentColor: accentColor)
                        }
                    }
                    .padding(16).glassCard().padding(.horizontal, 20)

                    if let err = errorMessage { ErrorTextView(message: err).padding(.horizontal, 20) }

                    Button { Task { await save() } } label: {
                        HStack(spacing: 10) {
                            if isLoading { ProgressView().tint(.primary) }
                            else { Image(systemName: "checkmark.circle.fill").foregroundStyle(accentColor.gradient) }
                            Text("Save Changes").font(.headline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large).buttonStyle(.glassProminent).tint(accentColor).padding(.horizontal, 20)
                    .disabled(!hasChanges || isLoading || fullName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    Spacer(minLength: 40)
                }
                .padding(.top, 16)
            }
            .background {
                RadialGradient(colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)], center: .top, startRadius: 10, endRadius: 1000).ignoresSafeArea()
            }
            .navigationTitle("Edit Staff").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() }.foregroundStyle(.red) } }
        }
    }

    private func save() async {
        errorMessage = nil; isLoading = true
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
        if let err { errorMessage = err } else { dismiss() }
    }
}

#Preview {
    AdminStaffManagementView()
        .environmentObject(AuthService())
}
