//
//  SupabaseAuthService.swift
//  HMS
//
//  Minimal Supabase Auth REST client used by AuthService.
//  Uses GoTrue endpoint: /auth/v1/token?grant_type=password
//

import Foundation
import os

struct SupabaseAuthSession: Sendable {
    let userId: UUID
    let email: String
    let fullName: String?
    let accessToken: String
    let refreshToken: String?
}

struct StaffEmployeeSession: Sendable {
    let authId: UUID
    let profileId: UUID?
    let email: String?
    let fullName: String?
    let role: String?
    let employeeCode: String?
    let accessToken: String
    let refreshToken: String?
    let isActive: Bool?
}

// MARK: - Public DTOs (Extension Trick for Swift 6 Concurrency)

nonisolated struct SupabaseOAuthUser: Sendable {
    let id: String
    let email: String?
    let userMetadata: SupabaseOAuthUserMetadata?
}

nonisolated extension SupabaseOAuthUser: Decodable {
    enum CodingKeys: String, CodingKey {
        case id
        case email
        case userMetadata = "user_metadata"
    }
}

nonisolated struct SupabaseOAuthUserMetadata: Sendable {
    let fullName: String?
    let name: String?
}

nonisolated extension SupabaseOAuthUserMetadata: Decodable {
    enum CodingKeys: String, CodingKey {
        case fullName = "full_name"
        case name
    }
}

nonisolated struct SupabaseProfileRecord: Sendable {
    let id: UUID
    let email: String?
    let role: String?
    let fullName: String?
    let isOnboarded: Bool?
    let isActive: Bool?

    enum CodingKeys: String, CodingKey {
        case id
        case email
        case role
        case fullName = "full_name"
        case isOnboarded = "is_onboarded"
        case isActive = "is_active"
    }
}
nonisolated extension SupabaseProfileRecord: Decodable {}

enum SupabaseAuthClientError: Error, LocalizedError {
    case notConfigured
    case invalidOAuthRedirect
    case invalidResponse
    case unauthorized
    case accountDisabled
    case accountNotProvisioned
    case decodeFailed
    case network(String)
    case otpRequired(sessionToken: String)

    nonisolated var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Supabase is not configured. Add SUPABASE_URL and SUPABASE_ANON_KEY in LocalSecrets.xcconfig."
        case .invalidOAuthRedirect:
            return "Supabase OAuth redirect URL is missing or invalid."
        case .invalidResponse:
            return "Supabase returned an invalid response."
        case .unauthorized:
            return "Invalid email or password."
        case .accountDisabled:
            return "Your account is disabled."
        case .accountNotProvisioned:
            return "Your staff account is not provisioned yet."
        case .decodeFailed:
            return "Failed to decode Supabase auth response."
        case .network(let message):
            return message
        case .otpRequired:
            return "OTP verification required."
        }
    }
}

// MARK: - Main Actor Service

actor SupabaseAuthService {
    static let shared = SupabaseAuthService()

    private init() {}

    private func edgeFunctionURL(named functionName: String) throws -> URL {
        guard let baseURL = SupabaseConfig.url, !SupabaseConfig.anonKey.isEmpty else {
            throw SupabaseAuthClientError.notConfigured
        }
        return baseURL
            .appendingPathComponent("functions")
            .appendingPathComponent("v1")
            .appendingPathComponent(functionName)
    }

    func signInWithPassword(email: String, password: String) async throws -> SupabaseAuthSession {
        guard let baseURL = SupabaseConfig.url, !SupabaseConfig.anonKey.isEmpty else {
            Logger.auth.error("[SupabaseAuthService] signInWithPassword not configured. \(SupabaseConfig.debugSummary, privacy: .public)")
            throw SupabaseAuthClientError.notConfigured
        }

        let endpoint = baseURL
            .appendingPathComponent("auth")
            .appendingPathComponent("v1")
            .appendingPathComponent("token")

        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "grant_type", value: "password")]

        guard let url = components?.url else {
            throw SupabaseAuthClientError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SupabaseConfig.anonKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(SignInPayload(email: email, password: password))

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw SupabaseAuthClientError.network(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw SupabaseAuthClientError.invalidResponse
        }

        if http.statusCode == 400 || http.statusCode == 401 {
            throw SupabaseAuthClientError.unauthorized
        }

        guard (200...299).contains(http.statusCode) else {
            let message = (try? JSONDecoder().decode(SupabaseErrorResponse.self, from: data).errorDescription)
                ?? "Supabase auth failed (HTTP \(http.statusCode))."
            throw SupabaseAuthClientError.network(message)
        }

        let decoded: TokenResponse
        do {
            decoded = try JSONDecoder().decode(TokenResponse.self, from: data)
        } catch {
            throw SupabaseAuthClientError.decodeFailed
        }

        guard let userId = UUID(uuidString: decoded.user.id) else {
            throw SupabaseAuthClientError.invalidResponse
        }

        return SupabaseAuthSession(
            userId: userId,
            email: decoded.user.email,
            fullName: nil,
            accessToken: decoded.accessToken,
            refreshToken: decoded.refreshToken
        )
    }

    func signInStaff(employeeCode: String, password: String) async throws -> StaffEmployeeSession {
        let endpoint = try edgeFunctionURL(named: "staff-login")

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SupabaseConfig.anonKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(StaffLoginFunctionPayload(
            employeeCode: employeeCode,
            password: password
        ))

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw SupabaseAuthClientError.network(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw SupabaseAuthClientError.invalidResponse
        }

        if http.statusCode == 403 {
            let backendError = (try? JSONDecoder().decode(SupabaseErrorResponse.self, from: data).errorDescription.lowercased()) ?? ""
            if backendError.contains("account_disabled") {
                throw SupabaseAuthClientError.accountDisabled
            }
            if backendError.contains("account_not_provisioned") {
                throw SupabaseAuthClientError.accountNotProvisioned
            }
            throw SupabaseAuthClientError.unauthorized
        }

        if http.statusCode == 400 || http.statusCode == 401 {
            throw SupabaseAuthClientError.unauthorized
        }

        guard (200...299).contains(http.statusCode) else {
            if http.statusCode == 404 {
                throw SupabaseAuthClientError.network("staff-login function is not deployed.")
            }
            let message = (try? JSONDecoder().decode(SupabaseErrorResponse.self, from: data).errorDescription)
                ?? String(data: data, encoding: .utf8)
                ?? "Staff sign-in failed (HTTP \(http.statusCode))."
            throw SupabaseAuthClientError.network(message)
        }

        let decoded: StaffLoginFunctionResponse
        do {
            decoded = try JSONDecoder().decode(StaffLoginFunctionResponse.self, from: data)
        } catch {
            Logger.auth.error("[SupabaseAuthService] staff-login decode failed: \(error.localizedDescription, privacy: .public)")
            throw SupabaseAuthClientError.decodeFailed
        }

        // OTP required — credentials were correct, 2FA step needed
        if decoded.otpRequired == true, let sessionToken = decoded.sessionToken {
            throw SupabaseAuthClientError.otpRequired(sessionToken: sessionToken)
        }

        guard let authId = decoded.authId else {
            throw SupabaseAuthClientError.invalidResponse
        }
        guard let accessToken = decoded.accessToken, !accessToken.isEmpty else {
            throw SupabaseAuthClientError.invalidResponse
        }

        return StaffEmployeeSession(
            authId: authId,
            profileId: decoded.profileId,
            email: decoded.email,
            fullName: decoded.fullName,
            role: decoded.role,
            employeeCode: decoded.employeeCode,
            accessToken: accessToken,
            refreshToken: decoded.refreshToken,
            isActive: decoded.isActive
        )
    }

    func verifyStaffOTP(sessionToken: String, code: String) async throws -> StaffEmployeeSession {
        let endpoint = try edgeFunctionURL(named: "staff-verify-otp")

        struct Payload: Encodable {
            let session_token: String
            let otp_code: String
        }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SupabaseConfig.anonKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(Payload(session_token: sessionToken, otp_code: code))

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw SupabaseAuthClientError.network(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw SupabaseAuthClientError.invalidResponse
        }
        if http.statusCode == 401 {
            throw SupabaseAuthClientError.unauthorized
        }
        guard (200...299).contains(http.statusCode) else {
            throw SupabaseAuthClientError.network("OTP verification failed (HTTP \(http.statusCode)).")
        }

        let decoded: StaffLoginFunctionResponse
        do {
            decoded = try JSONDecoder().decode(StaffLoginFunctionResponse.self, from: data)
        } catch {
            throw SupabaseAuthClientError.decodeFailed
        }

        guard let authId = decoded.authId,
              let accessToken = decoded.accessToken, !accessToken.isEmpty else {
            throw SupabaseAuthClientError.invalidResponse
        }

        return StaffEmployeeSession(
            authId: authId,
            profileId: decoded.profileId,
            email: decoded.email,
            fullName: decoded.fullName,
            role: decoded.role,
            employeeCode: decoded.employeeCode,
            accessToken: accessToken,
            refreshToken: decoded.refreshToken,
            isActive: decoded.isActive
        )
    }

    func requestStaffPasswordReset(employeeCode: String, redirectTo: URL) async throws {
        let endpoint = try edgeFunctionURL(named: "staff-forgot-password")

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SupabaseConfig.anonKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(StaffForgotPasswordPayload(
            employeeCode: employeeCode,
            redirectTo: redirectTo.absoluteString
        ))

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw SupabaseAuthClientError.invalidResponse
        }

        guard (200...299).contains(http.statusCode) else {
            if http.statusCode == 404 {
                throw SupabaseAuthClientError.network("staff-forgot-password function is not deployed.")
            }
            let message = (try? JSONDecoder().decode(SupabaseErrorResponse.self, from: data).errorDescription)
                ?? String(data: data, encoding: .utf8)
                ?? "Password reset request failed (HTTP \(http.statusCode))."
            throw SupabaseAuthClientError.network(message)
        }
    }

    func refreshTokens(refreshToken: String) async throws -> (accessToken: String, newRefreshToken: String?) {
        guard let baseURL = SupabaseConfig.url, !SupabaseConfig.anonKey.isEmpty else {
            throw SupabaseAuthClientError.notConfigured
        }

        var components = URLComponents(
            url: baseURL.appendingPathComponent("auth").appendingPathComponent("v1").appendingPathComponent("token"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [URLQueryItem(name: "grant_type", value: "refresh_token")]
        guard let url = components?.url else { throw SupabaseAuthClientError.invalidResponse }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SupabaseConfig.anonKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(["refresh_token": refreshToken])

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw SupabaseAuthClientError.unauthorized
        }

        let decoded = try JSONDecoder().decode(TokenResponse.self, from: data)
        return (decoded.accessToken, decoded.refreshToken)
    }

    func signOut(accessToken: String, scope: String = "local") async throws {
        guard let baseURL = SupabaseConfig.url, !SupabaseConfig.anonKey.isEmpty else {
            throw SupabaseAuthClientError.notConfigured
        }

        let endpoint = baseURL
            .appendingPathComponent("auth")
            .appendingPathComponent("v1")
            .appendingPathComponent("logout")

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(SignOutPayload(scope: scope))

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw SupabaseAuthClientError.invalidResponse
        }

        guard (200...299).contains(http.statusCode) else {
            let message = String(data: data, encoding: .utf8) ?? "<non-utf8>"
            Logger.auth.error("[SupabaseAuthService] /auth/v1/logout failed HTTP \(http.statusCode, privacy: .public). body=\(message, privacy: .public)")
            throw SupabaseAuthClientError.network("Failed to logout from Supabase (HTTP \(http.statusCode)).")
        }

        Logger.auth.info("[SupabaseAuthService] Supabase logout succeeded.")
    }

    func googleAuthorizeURL(redirectTo: URL) throws -> URL {
            guard let baseURL = SupabaseConfig.url, !SupabaseConfig.anonKey.isEmpty else {
                // FIX: Use a Task to safely hop to the Main Actor just for the log
                Task { @MainActor in
                    Logger.auth.error("[SupabaseAuthService] googleAuthorizeURL not configured. \(SupabaseConfig.debugSummary, privacy: .public)")
                }
                throw SupabaseAuthClientError.notConfigured
            }

            let endpoint = baseURL
                .appendingPathComponent("auth")
                .appendingPathComponent("v1")
                .appendingPathComponent("authorize")

            var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
            components?.queryItems = [
                URLQueryItem(name: "provider", value: "google"),
                URLQueryItem(name: "redirect_to", value: redirectTo.absoluteString),
                URLQueryItem(name: "flow_type", value: "implicit"),
                URLQueryItem(name: "prompt", value: "select_account"),
                URLQueryItem(name: "scope", value: "email profile")
            ]

            guard let url = components?.url else {
                throw SupabaseAuthClientError.invalidResponse
            }
            return url
        }
    
    func completeOAuthSignIn(from callbackURL: URL) async throws -> SupabaseAuthSession {
        let params = parseOAuthParams(from: callbackURL)
        guard let accessToken = params["access_token"], !accessToken.isEmpty else {
            Logger.auth.error("[SupabaseAuthService] OAuth callback missing access_token.")
            throw SupabaseAuthClientError.invalidResponse
        }
        Logger.auth.info("[SupabaseAuthService] OAuth callback parsed. tokenLen=\(accessToken.count, privacy: .public)")

        let user = try await fetchCurrentUser(accessToken: accessToken)
        guard let userId = UUID(uuidString: user.id) else {
            Logger.auth.error("[SupabaseAuthService] OAuth user id is not a UUID: \(user.id, privacy: .public)")
            throw SupabaseAuthClientError.invalidResponse
        }

        return SupabaseAuthSession(
            userId: userId,
            email: user.email ?? "",
            fullName: user.userMetadata?.fullName ?? user.userMetadata?.name,
            accessToken: accessToken,
            refreshToken: params["refresh_token"]
        )
    }

    func fetchCurrentUser(accessToken: String) async throws -> SupabaseOAuthUser {
        guard let baseURL = SupabaseConfig.url, !SupabaseConfig.anonKey.isEmpty else {
            Logger.auth.error("[SupabaseAuthService] fetchCurrentUser not configured. \(SupabaseConfig.debugSummary, privacy: .public)")
            throw SupabaseAuthClientError.notConfigured
        }

        let endpoint = baseURL
            .appendingPathComponent("auth")
            .appendingPathComponent("v1")
            .appendingPathComponent("user")

        var request = URLRequest(url: endpoint)
        request.httpMethod = "GET"
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            Logger.auth.error("[SupabaseAuthService] /auth/v1/user invalid response type.")
            throw SupabaseAuthClientError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            let message = String(data: data, encoding: .utf8) ?? "<non-utf8>"
            Logger.auth.error("[SupabaseAuthService] /auth/v1/user failed HTTP \(http.statusCode, privacy: .public). body=\(message, privacy: .public)")
            throw SupabaseAuthClientError.unauthorized
        }
        do {
            return try JSONDecoder().decode(SupabaseOAuthUser.self, from: data)
        } catch {
            throw SupabaseAuthClientError.decodeFailed
        }
    }

    func fetchProfile(accessToken: String, authId: UUID) async throws -> SupabaseProfileRecord? {
        guard let baseURL = SupabaseConfig.url, !SupabaseConfig.anonKey.isEmpty else {
            Logger.auth.error("[SupabaseAuthService] fetchProfile not configured. \(SupabaseConfig.debugSummary, privacy: .public)")
            throw SupabaseAuthClientError.notConfigured
        }

        var components = URLComponents(
            url: baseURL.appendingPathComponent("rest").appendingPathComponent("v1").appendingPathComponent("profiles"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [
            URLQueryItem(name: "id", value: "eq.\(authId.uuidString.lowercased())"),
            URLQueryItem(name: "select", value: "id,email,role,full_name,is_onboarded,is_active"),
            URLQueryItem(name: "limit", value: "1")
        ]

        guard let url = components?.url else {
            throw SupabaseAuthClientError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            Logger.auth.error("[SupabaseAuthService] /rest/v1/profiles invalid response type.")
            throw SupabaseAuthClientError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            if http.statusCode == 404 { return nil }
            let message = String(data: data, encoding: .utf8) ?? "<non-utf8>"
            Logger.auth.error("[SupabaseAuthService] /rest/v1/profiles failed HTTP \(http.statusCode, privacy: .public). body=\(message, privacy: .public)")
            throw SupabaseAuthClientError.network("Failed to fetch profile (HTTP \(http.statusCode)).")
        }

        do {
            let profiles = try JSONDecoder().decode([SupabaseProfileRecord].self, from: data)
            Logger.auth.info("[SupabaseAuthService] /rest/v1/profiles success. matched=\(profiles.count, privacy: .public)")
            return profiles.first
        } catch {
            Logger.auth.error("[SupabaseAuthService] /rest/v1/profiles decode failed: \(error.localizedDescription, privacy: .public)")
            throw SupabaseAuthClientError.decodeFailed
        }
    }

    func createPatientProfile(
        accessToken: String,
        authId: UUID,
        email: String,
        fullName: String?
    ) async throws -> SupabaseProfileRecord {
        guard let baseURL = SupabaseConfig.url, !SupabaseConfig.anonKey.isEmpty else {
            throw SupabaseAuthClientError.notConfigured
        }

        var components = URLComponents(
            url: baseURL.appendingPathComponent("rest").appendingPathComponent("v1").appendingPathComponent("profiles"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [
            URLQueryItem(name: "on_conflict", value: "id"),
            URLQueryItem(name: "select", value: "id,email,role,full_name,is_onboarded")
        ]

        guard let url = components?.url else {
            throw SupabaseAuthClientError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("resolution=merge-duplicates,return=representation", forHTTPHeaderField: "Prefer")

        let payload = CreateProfilePayload(
            id: authId.uuidString.lowercased(),
            email: email,
            role: "patient",
            fullName: fullName,
            phone: nil,
            isOnboarded: false,
            isActive: true
        )
        request.httpBody = try JSONEncoder().encode(payload)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            let body = String(data: data, encoding: .utf8) ?? "<non-utf8>"
            Logger.auth.error("[SupabaseAuthService] createPatientProfile failed HTTP \(status, privacy: .public). body=\(body, privacy: .public)")
            throw SupabaseAuthClientError.network("Failed to create patient profile.")
        }

        if let asArray = try? JSONDecoder().decode([SupabaseProfileRecord].self, from: data),
           let first = asArray.first {
            return first
        }
        if let asObject = try? JSONDecoder().decode(SupabaseProfileRecord.self, from: data) {
            return asObject
        }

        throw SupabaseAuthClientError.decodeFailed
    }

    func fetchDepartments(accessToken: String) async throws -> [Department] {
        guard let baseURL = SupabaseConfig.url, !SupabaseConfig.anonKey.isEmpty else {
            throw SupabaseAuthClientError.notConfigured
        }

        var components = URLComponents(
            url: baseURL
                .appendingPathComponent("rest")
                .appendingPathComponent("v1")
                .appendingPathComponent("departments"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [
            URLQueryItem(name: "select", value: "id,name,description,department_type,is_active,symptom_keywords,created_at,updated_at"),
            URLQueryItem(name: "order", value: "name.asc")
        ]

        guard let url = components?.url else {
            throw SupabaseAuthClientError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw SupabaseAuthClientError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            let message = String(data: data, encoding: .utf8) ?? "Failed to fetch departments (HTTP \(http.statusCode))."
            throw SupabaseAuthClientError.network(message)
        }

        do {
            let decoder = Self.supabaseJSONDecoder()
            return try decoder.decode([Department].self, from: data)
        } catch {
            throw SupabaseAuthClientError.decodeFailed
        }
    }

    func createDepartment(accessToken: String, department: Department) async throws -> Department {
        guard let baseURL = SupabaseConfig.url, !SupabaseConfig.anonKey.isEmpty else {
            throw SupabaseAuthClientError.notConfigured
        }

        var components = URLComponents(
            url: baseURL
                .appendingPathComponent("rest")
                .appendingPathComponent("v1")
                .appendingPathComponent("departments"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [
            URLQueryItem(name: "select", value: "id,name,description,department_type,is_active,symptom_keywords,created_at,updated_at")
        ]

        guard let url = components?.url else {
            throw SupabaseAuthClientError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("return=representation", forHTTPHeaderField: "Prefer")
        request.httpBody = try JSONEncoder().encode(SupabaseDepartmentInsertPayload(from: department))

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw SupabaseAuthClientError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            let message = String(data: data, encoding: .utf8) ?? "Failed to create department (HTTP \(http.statusCode))."
            throw SupabaseAuthClientError.network(message)
        }

        do {
            let decoder = Self.supabaseJSONDecoder()
            if let created = try decoder.decode([Department].self, from: data).first {
                return created
            }
            if let created = try? decoder.decode(Department.self, from: data) {
                return created
            }
            throw SupabaseAuthClientError.decodeFailed
        } catch let error as SupabaseAuthClientError {
            throw error
        } catch {
            throw SupabaseAuthClientError.decodeFailed
        }
    }

    func ensurePatientAccount(accessToken: String, authId: UUID) async throws {
        guard let baseURL = SupabaseConfig.url, !SupabaseConfig.anonKey.isEmpty else {
            throw SupabaseAuthClientError.notConfigured
        }

        var components = URLComponents(
            url: baseURL.appendingPathComponent("rest").appendingPathComponent("v1").appendingPathComponent("patient_accounts"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [URLQueryItem(name: "on_conflict", value: "user_id")]

        guard let url = components?.url else {
            throw SupabaseAuthClientError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("resolution=merge-duplicates", forHTTPHeaderField: "Prefer")
        request.httpBody = try JSONEncoder().encode(
            CreatePatientAccountPayload(
                userId: authId.uuidString.lowercased(),
                dob: nil,
                gender: nil,
                emergencyContact: nil
            )
        )

        let (_, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            Logger.auth.error("[SupabaseAuthService] ensurePatientAccount failed HTTP \(status, privacy: .public).")
            throw SupabaseAuthClientError.network("Failed to create patient account.")
        }
    }

    func submitPatientOnboarding(
        accessToken: String,
        authId: UUID,
        email: String,
        data: OnboardingData
    ) async throws {
        try await upsertProfileOnboarding(accessToken: accessToken, authId: authId, email: email, data: data)
        try await upsertPatientAccountOnboarding(accessToken: accessToken, authId: authId, data: data)
    }

    private func upsertProfileOnboarding(
        accessToken: String,
        authId: UUID,
        email: String,
        data: OnboardingData
    ) async throws {
        guard let baseURL = SupabaseConfig.url, !SupabaseConfig.anonKey.isEmpty else {
            throw SupabaseAuthClientError.notConfigured
        }

        var components = URLComponents(
            url: baseURL.appendingPathComponent("rest").appendingPathComponent("v1").appendingPathComponent("profiles"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [
            URLQueryItem(name: "on_conflict", value: "id"),
            URLQueryItem(name: "select", value: "id")
        ]

        guard let url = components?.url else {
            throw SupabaseAuthClientError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("resolution=merge-duplicates,return=representation", forHTTPHeaderField: "Prefer")
        request.httpBody = try JSONEncoder().encode(CreateProfilePayload(
            id: authId.uuidString.lowercased(),
            email: email,
            role: "patient",
            fullName: data.fullName,
            phone: data.phoneNumber.isEmpty ? nil : data.phoneNumber,
            isOnboarded: true,
            isActive: true
        ))

        let (_, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            Logger.auth.error("[SupabaseAuthService] upsertProfileOnboarding failed HTTP \(status, privacy: .public).")
            throw SupabaseAuthClientError.network("Failed to update patient profile.")
        }
    }

    private func upsertPatientAccountOnboarding(
        accessToken: String,
        authId: UUID,
        data: OnboardingData
    ) async throws {
        guard let baseURL = SupabaseConfig.url, !SupabaseConfig.anonKey.isEmpty else {
            throw SupabaseAuthClientError.notConfigured
        }

        var components = URLComponents(
            url: baseURL.appendingPathComponent("rest").appendingPathComponent("v1").appendingPathComponent("patient_accounts"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [URLQueryItem(name: "on_conflict", value: "user_id")]

        guard let url = components?.url else {
            throw SupabaseAuthClientError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("resolution=merge-duplicates", forHTTPHeaderField: "Prefer")

        // Rich payload with full onboarding fields.
        let emergencyCombined = [data.emergencyContactName, data.emergencyContactPhone]
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .joined(separator: " | ")
        let richPayload = RichPatientAccountPayload(
            userId: authId.uuidString.lowercased(),
            dob: Self.dateOnlyString(from: data.dateOfBirth),
            gender: data.gender,
            emergencyContact: emergencyCombined.isEmpty ? nil : emergencyCombined,
            emergencyContactName: data.emergencyContactName.isEmpty ? nil : data.emergencyContactName,
            emergencyContactPhone: data.emergencyContactPhone.isEmpty ? nil : data.emergencyContactPhone,
            bloodType: data.bloodType,
            heightCm: Double(data.height),
            weightKg: Double(data.weight),
            allergies: data.allergies,
            existingConditions: data.existingConditions,
            currentMedications: data.currentMedications,
            hasUploadedRecords: data.hasUploadedRecords
        )

        request.httpBody = try JSONEncoder().encode(richPayload)
        var (responseData, response) = try await URLSession.shared.data(for: request)
        var status = (response as? HTTPURLResponse)?.statusCode ?? -1

        // Fallback for minimal schemas that do not yet have extended columns.
        if !(200...299).contains(status) {
            Logger.auth.warning("[SupabaseAuthService] Rich onboarding payload failed (HTTP \(status, privacy: .public)); retrying with minimal patient_accounts schema.")
            let minimalPayload = CreatePatientAccountPayload(
                userId: authId.uuidString.lowercased(),
                dob: Self.dateOnlyString(from: data.dateOfBirth),
                gender: data.gender,
                emergencyContact: emergencyCombined.isEmpty ? nil : emergencyCombined
            )
            request.httpBody = try JSONEncoder().encode(minimalPayload)
            (responseData, response) = try await URLSession.shared.data(for: request)
            status = (response as? HTTPURLResponse)?.statusCode ?? -1
        }

        guard (200...299).contains(status) else {
            let body = String(data: responseData, encoding: .utf8) ?? "<non-utf8>"
            Logger.auth.error("[SupabaseAuthService] upsertPatientAccountOnboarding failed HTTP \(status, privacy: .public). body=\(body, privacy: .public)")
            throw SupabaseAuthClientError.network("Failed to update patient onboarding details.")
        }
    }

    private static func dateOnlyString(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private static func supabaseJSONDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            let formatterWithFractional = ISO8601DateFormatter()
            formatterWithFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let formatterBasic = ISO8601DateFormatter()
            formatterBasic.formatOptions = [.withInternetDateTime]
            if let date = formatterWithFractional.date(from: raw) ?? formatterBasic.date(from: raw) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid ISO8601 date: \(raw)")
        }
        return decoder
    }

    private func parseOAuthParams(from callbackURL: URL) -> [String: String] {
        var merged: [String: String] = [:]

        if let components = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false),
           let queryItems = components.queryItems {
            for item in queryItems {
                if let value = item.value {
                    merged[item.name] = value
                }
            }
        }

        if let fragment = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?.fragment {
            let pairs = fragment.split(separator: "&")
            for pair in pairs {
                let pieces = pair.split(separator: "=", maxSplits: 1).map(String.init)
                guard let key = pieces.first else { continue }
                let value = pieces.count > 1 ? pieces[1].removingPercentEncoding ?? pieces[1] : ""
                merged[key] = value
            }
        }

        return merged
    }

    /// Exchanges a PKCE auth code (from invite/reset deep link) for an access token.
    func exchangePKCECode(_ code: String) async throws -> String {
        guard let baseURL = SupabaseConfig.url, !SupabaseConfig.anonKey.isEmpty else {
            throw SupabaseAuthClientError.notConfigured
        }
        let endpoint = baseURL
            .appendingPathComponent("auth")
            .appendingPathComponent("v1")
            .appendingPathComponent("token")

        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "grant_type", value: "pkce")]
        guard let url = components?.url else {
            throw SupabaseAuthClientError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SupabaseConfig.anonKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(["auth_code": code, "code_verifier": ""])

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw SupabaseAuthClientError.network(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw SupabaseAuthClientError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            let msg = (try? JSONDecoder().decode(SupabaseErrorResponse.self, from: data).errorDescription)
                ?? "PKCE exchange failed (HTTP \(http.statusCode))"
            throw SupabaseAuthClientError.network(msg)
        }

        struct TokenResp: Decodable { let access_token: String }
        let decoded = try JSONDecoder().decode(TokenResp.self, from: data)
        return decoded.access_token
    }

    /// Verifies an invite/recovery token_hash (from a custom email template deep link).
    /// Returns the access_token for the newly verified session.
    /// Use this instead of PKCE exchange for server-initiated invite flows where no
    /// code_verifier exists on the client.
    func verifyTokenHash(_ tokenHash: String, type: String = "invite") async throws -> String {
        guard let baseURL = SupabaseConfig.url, !SupabaseConfig.anonKey.isEmpty else {
            throw SupabaseAuthClientError.notConfigured
        }
        let endpoint = baseURL
            .appendingPathComponent("auth")
            .appendingPathComponent("v1")
            .appendingPathComponent("verify")

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.httpBody = try JSONEncoder().encode(["type": type, "token_hash": tokenHash])

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw SupabaseAuthClientError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            let msg = (try? JSONDecoder().decode(SupabaseErrorResponse.self, from: data).errorDescription)
                ?? "Token verification failed (HTTP \(http.statusCode))"
            throw SupabaseAuthClientError.network(msg)
        }

        struct VerifyResp: Decodable { let access_token: String }
        let decoded = try JSONDecoder().decode(VerifyResp.self, from: data)
        return decoded.access_token
    }

    /// Updates the authenticated user's password. Used by the invite deep-link handler.
    func updatePassword(accessToken: String, newPassword: String) async throws {
        guard let baseURL = SupabaseConfig.url, !SupabaseConfig.anonKey.isEmpty else {
            throw SupabaseAuthClientError.notConfigured
        }

        let endpoint = baseURL
            .appendingPathComponent("auth")
            .appendingPathComponent("v1")
            .appendingPathComponent("user")

        var request = URLRequest(url: endpoint)
        request.httpMethod = "PUT"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(["password": newPassword])

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw SupabaseAuthClientError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? "<non-utf8>"
            Logger.auth.error("[SupabaseAuthService] updatePassword failed HTTP \(http.statusCode, privacy: .public). body=\(body, privacy: .public)")
            throw SupabaseAuthClientError.network("Failed to update password (HTTP \(http.statusCode)).")
        }
    }
    
    // MARK: - Private DTOs (Nested inside the Actor)

    private struct SignInPayload: Encodable {
        let email: String
        let password: String
    }

    private struct SignOutPayload: Encodable {
        let scope: String
    }

    private struct StaffLoginFunctionPayload: Encodable {
        let employeeCode: String
        let password: String

        enum CodingKeys: String, CodingKey {
            case employeeCode = "employee_code"
            case password
        }
    }

    private struct StaffForgotPasswordPayload: Encodable {
        let employeeCode: String
        let redirectTo: String

        enum CodingKeys: String, CodingKey {
            case employeeCode = "employee_code"
            case redirectTo = "redirect_to"
        }
    }

    private struct SupabaseDepartmentInsertPayload: Encodable {
        let id: UUID
        let name: String
        let description: String?
        let departmentType: DepartmentType
        let isActive: Bool
        let symptomKeywords: [String]

        init(from department: Department) {
            self.id = department.id
            self.name = department.name
            self.description = department.description
            self.departmentType = department.departmentType
            self.isActive = department.isActive
            self.symptomKeywords = department.symptomKeywords
        }

        enum CodingKeys: String, CodingKey {
            case id
            case name
            case description
            case departmentType = "department_type"
            case isActive = "is_active"
            case symptomKeywords = "symptom_keywords"
        }
    }

    private struct StaffLoginFunctionResponse: Decodable {
        let accessToken: String?
        let refreshToken: String?
        let authId: UUID?
        let profileId: UUID?
        let email: String?
        let fullName: String?
        let role: String?
        let employeeCode: String?
        let isActive: Bool?
        let otpRequired: Bool?
        let sessionToken: String?

        enum CodingKeys: String, CodingKey {
            case accessToken = "access_token"
            case refreshToken = "refresh_token"
            case authId = "auth_id"
            case userId = "user_id"
            case id
            case profileId = "profile_id"
            case email
            case fullName = "full_name"
            case role
            case employeeCode = "employee_code"
            case isActive = "is_active"
            case otpRequired = "otp_required"
            case sessionToken = "session_token"
        }

        nonisolated init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            accessToken = try container.decodeIfPresent(String.self, forKey: .accessToken)
            refreshToken = try container.decodeIfPresent(String.self, forKey: .refreshToken)
            email = try container.decodeIfPresent(String.self, forKey: .email)
            fullName = try container.decodeIfPresent(String.self, forKey: .fullName)
            role = try container.decodeIfPresent(String.self, forKey: .role)
            employeeCode = try container.decodeIfPresent(String.self, forKey: .employeeCode)
            isActive = try container.decodeIfPresent(Bool.self, forKey: .isActive)
            otpRequired = try container.decodeIfPresent(Bool.self, forKey: .otpRequired)
            sessionToken = try container.decodeIfPresent(String.self, forKey: .sessionToken)

            let authIdRaw = try container.decodeIfPresent(String.self, forKey: .authId)
                ?? (try container.decodeIfPresent(String.self, forKey: .userId))
                ?? (try container.decodeIfPresent(String.self, forKey: .id))
            if let authIdRaw {
                authId = UUID(uuidString: authIdRaw)
            } else {
                authId = nil
            }

            if let profileRaw = try container.decodeIfPresent(String.self, forKey: .profileId) {
                profileId = UUID(uuidString: profileRaw)
            } else {
                profileId = nil
            }
        }
    }

    private struct TokenResponse: Decodable {
        let accessToken: String
        let refreshToken: String?
        let user: UserResponse

        enum CodingKeys: String, CodingKey {
            case accessToken = "access_token"
            case refreshToken = "refresh_token"
            case user
        }
    }

    private struct UserResponse: Decodable {
        let id: String
        let email: String
    }

    private struct SupabaseErrorResponse: Decodable {
        let message: String?
        let error: String?

        nonisolated var errorDescription: String {
            message ?? error ?? "Supabase auth request failed."
        }
    }

    private struct CreateProfilePayload: Encodable {
        let id: String
        let email: String
        let role: String
        let fullName: String?
        let phone: String?
        let isOnboarded: Bool
        let isActive: Bool

        enum CodingKeys: String, CodingKey {
            case id
            case email
            case role
            case fullName = "full_name"
            case phone
            case isOnboarded = "is_onboarded"
            case isActive = "is_active"
        }
    }

    private struct CreatePatientAccountPayload: Encodable {
        let userId: String
        let dob: String?
        let gender: String?
        let emergencyContact: String?

        enum CodingKeys: String, CodingKey {
            case userId = "user_id"
            case dob
            case gender
            case emergencyContact = "emergency_contact"
        }
    }

    private struct RichPatientAccountPayload: Encodable {
        let userId: String
        let dob: String?
        let gender: String?
        let emergencyContact: String?
        let emergencyContactName: String?
        let emergencyContactPhone: String?
        let bloodType: String?
        let heightCm: Double?
        let weightKg: Double?
        let allergies: [String]
        let existingConditions: [String]
        let currentMedications: [String]
        let hasUploadedRecords: Bool

        enum CodingKeys: String, CodingKey {
            case userId = "user_id"
            case dob
            case gender
            case emergencyContact = "emergency_contact"
            case emergencyContactName = "emergency_contact_name"
            case emergencyContactPhone = "emergency_contact_phone"
            case bloodType = "blood_type"
            case heightCm = "height_cm"
            case weightKg = "weight_kg"
            case allergies
            case existingConditions = "existing_conditions"
            case currentMedications = "current_medications"
            case hasUploadedRecords = "has_uploaded_records"
        }
    }
}
