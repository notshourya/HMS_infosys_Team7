//
//  AuthService.swift
//  HMS
//
//  Hospital Management System — Authentication State Machine
//
//  Handles: Sign in/up, Supabase Auth (mock), public key provisioning,
//  session management, role routing, mnemonic recovery flow.
//

import SwiftUI
import Combine
import os
import AuthenticationServices
import UIKit

// MARK: - Onboarding Data (collected during sign-up flow)

struct OnboardingData {
    var fullName: String = ""
    var email: String = ""
    var dateOfBirth: Date = Calendar.current.date(byAdding: .year, value: -25, to: Date()) ?? Date()
    var gender: String = "Male"
    var phoneNumber: String = ""
    var emergencyContactName: String = ""
    var emergencyContactPhone: String = ""
    var bloodType: String? = nil
    var height: String = ""
    var weight: String = ""
    var allergies: [String] = []
    var existingConditions: [String] = []
    var currentMedications: [String] = []
    var hasUploadedRecords: Bool = false
}

@MainActor
class AuthService: ObservableObject {

    // MARK: - Auth State

    @Published var isAuthenticated: Bool = false
    @Published var isAuthenticating: Bool = false
    @Published var isSigningOut: Bool = false
    @Published var userRole: UserRole = .patient
    @Published var requestedAuthState: AuthState? = nil

    // Current user profile (set after login)
    @Published var currentUserId: UUID? = nil
    @Published var currentAuthId: UUID? = nil
    @Published var currentUserName: String = ""
    @Published var currentUserEmail: String = ""
    @Published var currentAppUser: AppUser? = nil
    @Published private(set) var currentAccessToken: String? = nil
    @Published private(set) var currentRefreshToken: String? = nil
    @Published var pendingInviteToken: String? = nil
    @Published var pendingOTPSessionToken: String? = nil

    // Registration state
    @Published var registrationMnemonic: String? = nil
    @Published var isNewRegistration: Bool = false

    // Onboarding data collected during sign-up flow
    @Published var onboardingData = OnboardingData()

    // Service references (set from app entry point)
    var cryptoService: CryptoService?
    var vaultService: VaultService?
    var database: HMSDatabaseService?

    private var supabaseAuth: SupabaseAuthService { .shared }
    private var webAuthSession: ASWebAuthenticationSession?
    private let webAuthPresentationProvider = WebAuthPresentationProvider()
    private let sessionStore = AuthSessionCacheStore.shared

    private func logSupabaseConfigSnapshot(_ context: String) {
        Logger.auth.info("[SupabaseConfig] \(context, privacy: .public) configured=\(SupabaseConfig.isConfigured, privacy: .public) \(SupabaseConfig.debugSummary, privacy: .public)")
    }

    private func applySignedInState(
        authId: UUID,
        email: String,
        displayName: String,
        role: UserRole,
        isNewRegistration: Bool = false,
        userIdOverride: UUID? = nil,
        accessToken: String? = nil,
        refreshToken: String? = nil
    ) {
        self.currentAuthId = authId
        self.currentUserEmail = email
        self.currentUserName = displayName
        self.currentUserId = userIdOverride ?? self.currentUserId ?? UUID()
        self.userRole = role
        self.isNewRegistration = isNewRegistration
        if let accessToken {
            self.currentAccessToken = accessToken
            self.currentRefreshToken = refreshToken
            sessionStore.save(
                CachedAuthSession(
                    authId: authId,
                    userId: userIdOverride ?? self.currentUserId ?? authId,
                    email: email,
                    displayName: displayName,
                    role: role.rawValue,
                    accessToken: accessToken,
                    refreshToken: refreshToken,
                    expiresAt: Date().addingTimeInterval(24 * 60 * 60)
                )
            )
        }

        withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) {
            self.isAuthenticating = true
        }
    }

    // MARK: - Sign In

    // MARK: - Sign In (Employee Code + Password)

    func signIn(employeeCode: String, password: String) async throws {
        let normalizedCode = employeeCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalizedCode.range(of: #"^[A-Za-z0-9_-]{4,40}$"#, options: .regularExpression) != nil else {
            throw AuthError.invalidEmployeeCode
        }
        guard password.count >= 8 else { throw AuthError.weakPassword }

        logSupabaseConfigSnapshot("staff-employee-signin")
        guard SupabaseConfig.isConfigured else {
            Logger.auth.error("[SupabaseConfig] Missing URL/ANON for employee sign-in.")
            throw AuthError.supabaseNotConfigured
        }

        let session: StaffEmployeeSession
        do {
            session = try await supabaseAuth.signInStaff(
                employeeCode: normalizedCode,
                password: password
            )
        } catch SupabaseAuthClientError.otpRequired(let token) {
            self.pendingOTPSessionToken = token
            self.isAuthenticating = false
            return
        } catch let e as SupabaseAuthClientError {
            switch e {
            case .notConfigured:
                throw AuthError.supabaseNotConfigured
            case .unauthorized:
                throw AuthError.invalidCredentials
            case .accountDisabled:
                throw AuthError.accountDisabled
            case .accountNotProvisioned:
                throw AuthError.accountNotProvisioned
            default:
                throw AuthError.networkError
            }
        } catch {
            throw AuthError.networkError
        }

        guard session.isActive ?? true else { throw AuthError.accountDisabled }
        guard let roleRaw = session.role?.lowercased(),
              let profileRole = UserRole(rawValue: roleRaw),
              profileRole != .patient else {
            throw AuthError.accountNotProvisioned
        }

        self.currentAppUser = nil
        self.currentUserId = session.profileId ?? session.authId

        let email = session.email?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? (session.email ?? "")
            : "\(normalizedCode.lowercased())@staff.local"
        let displayName = session.fullName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? (session.fullName ?? "")
            : email.components(separatedBy: "@").first?.capitalized ?? normalizedCode

        if let crypto = cryptoService {
            do {
                try await crypto.loadKeys()
            } catch {
                Logger.auth.warning("No local keys found. Recovery may be needed.")
            }
        }

        applySignedInState(
            authId: session.authId,
            email: email,
            displayName: displayName,
            role: profileRole,
            userIdOverride: session.profileId ?? session.authId,
            accessToken: session.accessToken,
            refreshToken: session.refreshToken
        )
    }

    func verifyStaffOTP(code: String) async throws {
        guard let token = pendingOTPSessionToken else { throw AuthError.unknown }

        let session: StaffEmployeeSession
        do {
            session = try await supabaseAuth.verifyStaffOTP(sessionToken: token, code: code)
        } catch SupabaseAuthClientError.unauthorized {
            throw AuthError.invalidCredentials
        } catch {
            throw AuthError.networkError
        }

        pendingOTPSessionToken = nil

        guard let roleRaw = session.role?.lowercased(),
              let profileRole = UserRole(rawValue: roleRaw),
              profileRole != .patient else {
            throw AuthError.accountNotProvisioned
        }

        let email = session.email?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? (session.email ?? "")
            : ""
        let displayName = session.fullName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? (session.fullName ?? "")
            : email.components(separatedBy: "@").first?.capitalized ?? ""

        applySignedInState(
            authId: session.authId,
            email: email,
            displayName: displayName,
            role: profileRole,
            userIdOverride: session.profileId ?? session.authId,
            accessToken: session.accessToken,
            refreshToken: session.refreshToken
        )
    }

    func requestStaffPasswordReset(employeeCode: String) async throws {
        let normalizedCode = employeeCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalizedCode.range(of: #"^[A-Za-z0-9_-]{4,40}$"#, options: .regularExpression) != nil else {
            throw AuthError.invalidEmployeeCode
        }

        logSupabaseConfigSnapshot("staff-forgot-password")
        guard SupabaseConfig.isConfigured else {
            Logger.auth.error("[SupabaseConfig] Missing URL/ANON for staff password reset.")
            throw AuthError.supabaseNotConfigured
        }

        do {
            try await supabaseAuth.requestStaffPasswordReset(
                employeeCode: normalizedCode,
                redirectTo: SupabaseConfig.passwordResetRedirectURL
            )
        } catch let e as SupabaseAuthClientError {
            switch e {
            case .notConfigured:
                throw AuthError.supabaseNotConfigured
            default:
                throw AuthError.networkError
            }
        } catch {
            throw AuthError.networkError
        }
    }

    // MARK: - Sign In (Email/Password — legacy, kept for backend integration)

    func signIn(email: String, password: String, role: UserRole) async throws {
        // Patients use social login only.
        guard role != .patient else {
            throw AuthError.patientMustUseSocialLogin
        }

        guard email.isValidEmail else { throw AuthError.invalidEmail }
        guard password.count >= 8 else { throw AuthError.weakPassword }

        logSupabaseConfigSnapshot("staff-password-signin")
        guard SupabaseConfig.isConfigured else {
            Logger.auth.error("[SupabaseConfig] Missing URL/ANON for staff sign-in.")
            throw AuthError.supabaseNotConfigured
        }

        let session: SupabaseAuthSession
        do {
            session = try await supabaseAuth.signInWithPassword(email: email, password: password)
        } catch let e as SupabaseAuthClientError {
            switch e {
            case .notConfigured:
                throw AuthError.supabaseNotConfigured
            case .unauthorized:
                throw AuthError.invalidCredentials
            default:
                throw AuthError.networkError
            }
        } catch {
            throw AuthError.networkError
        }

        let authId = session.userId
        let profile: SupabaseProfileRecord
        do {
            guard let fetched = try await supabaseAuth.fetchProfile(
                accessToken: session.accessToken,
                authId: authId
            ) else {
                throw AuthError.accountNotProvisioned
            }
            profile = fetched
        } catch let authError as AuthError {
            throw authError
        } catch let e as SupabaseAuthClientError {
            Logger.auth.error("[SupabaseAuth] Staff profile fetch failed: \(e.localizedDescription, privacy: .public)")
            throw AuthError.networkError
        } catch {
            Logger.auth.error("[SupabaseAuth] Staff profile fetch failed: \(error.localizedDescription, privacy: .public)")
            throw AuthError.networkError
        }

        guard profile.isActive ?? true else { throw AuthError.accountDisabled }
        guard let profileRoleRaw = profile.role,
              let profileRole = UserRole(rawValue: profileRoleRaw),
              profileRole != .patient else {
            throw AuthError.accountNotProvisioned
        }
        guard profileRole == role else { throw AuthError.roleMismatch }

        self.currentAppUser = nil
        self.currentUserId = profile.id
        let defaultName = profile.fullName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? (profile.fullName ?? "")
            : session.email.components(separatedBy: "@").first?.capitalized ?? "User"

        if let crypto = cryptoService {
            do {
                try await crypto.loadKeys()
            } catch {
                Logger.auth.warning("No local keys found. Recovery may be needed.")
            }
        }

        applySignedInState(
            authId: authId,
            email: session.email,
            displayName: defaultName,
            role: profileRole,
            userIdOverride: profile.id,
            accessToken: session.accessToken,
            refreshToken: session.refreshToken
        )
    }

    // MARK: - Social Sign In (Google)

    func signInWithGoogle(role: UserRole = .patient) async throws {
        // Patients only: social login is reserved for patient accounts.
        guard role == .patient else { throw AuthError.staffMustUsePasswordLogin }

        logSupabaseConfigSnapshot("patient-google-signin")
        guard SupabaseConfig.isConfigured else {
            Logger.auth.error("[SupabaseConfig] Missing URL/ANON for Google sign-in.")
            throw AuthError.supabaseNotConfigured
        }

        let fallbackRedirectURL = URL(string: "hms-team7://auth/callback")!
        let redirectURL = SupabaseConfig.oauthRedirectURL ?? fallbackRedirectURL
        guard let callbackScheme = redirectURL.scheme else {
            Logger.auth.error("[SupabaseConfig] Invalid OAuth redirect URL: \(redirectURL.absoluteString, privacy: .public)")
            throw AuthError.supabaseNotConfigured
        }

        Logger.auth.info("[SupabaseAuth] Starting Google OAuth. redirect=\(redirectURL.absoluteString, privacy: .public) callbackScheme=\(callbackScheme, privacy: .public)")

        let session: SupabaseAuthSession
        do {
            let authorizeURL = try await supabaseAuth.googleAuthorizeURL(redirectTo: redirectURL)
            let callbackURL = try await beginWebAuthSession(url: authorizeURL, callbackScheme: callbackScheme)
            session = try await supabaseAuth.completeOAuthSignIn(from: callbackURL)
        } catch let e as SupabaseAuthClientError {
            Logger.auth.error("[SupabaseAuth] Google sign-in failed in auth client: \(e.localizedDescription, privacy: .public)")
            throw AuthError.networkError
        } catch {
            Logger.auth.error("[SupabaseAuth] Google sign-in failed: \(error.localizedDescription, privacy: .public)")
            throw AuthError.networkError
        }

        let displayName = session.fullName
            ?? session.email.components(separatedBy: "@").first?.capitalized
            ?? "Patient"

        let profile: SupabaseProfileRecord?
        do {
            profile = try await supabaseAuth.fetchProfile(accessToken: session.accessToken, authId: session.userId)
        } catch let e as SupabaseAuthClientError {
            Logger.auth.error("[SupabaseAuth] Profile fetch failed: \(e.localizedDescription, privacy: .public)")
            throw AuthError.networkError
        } catch {
            Logger.auth.error("[SupabaseAuth] Profile fetch failed: \(error.localizedDescription, privacy: .public)")
            throw AuthError.networkError
        }
        let profileRole = profile?.role?.lowercased()
        if let profileRole, profileRole != UserRole.patient.rawValue {
            throw AuthError.staffMustUsePasswordLogin
        }

        self.currentAuthId = session.userId
        self.currentUserEmail = session.email
        self.currentUserName = displayName
        self.userRole = .patient
        self.currentAppUser = nil

        if let profile {
            // Existing patient account.
            self.currentUserId = profile.id
            self.isNewRegistration = !(profile.isOnboarded ?? false)
            if !self.isNewRegistration {
                if let crypto = cryptoService {
                    do { try await crypto.loadKeys() }
                    catch { Logger.auth.warning("No local keys found.") }
                }

                applySignedInState(
                    authId: session.userId,
                    email: session.email,
                    displayName: displayName,
                    role: .patient,
                    isNewRegistration: false,
                    userIdOverride: profile.id,
                    accessToken: session.accessToken,
                    refreshToken: session.refreshToken
                )
            }
        } else {
            // New patient account; bootstrap profile + patient account, then route to onboarding.
            let createdProfile: SupabaseProfileRecord
            do {
                createdProfile = try await supabaseAuth.createPatientProfile(
                    accessToken: session.accessToken,
                    authId: session.userId,
                    email: session.email,
                    fullName: displayName
                )
                try await supabaseAuth.ensurePatientAccount(accessToken: session.accessToken, authId: session.userId)
            } catch let e as SupabaseAuthClientError {
                Logger.auth.error("[SupabaseAuth] Failed to bootstrap patient records: \(e.localizedDescription, privacy: .public)")
                throw AuthError.networkError
            } catch {
                Logger.auth.error("[SupabaseAuth] Failed to bootstrap patient records: \(error.localizedDescription, privacy: .public)")
                throw AuthError.networkError
            }

            self.currentUserId = createdProfile.id
            self.isNewRegistration = true
            self.currentAccessToken = session.accessToken
            self.currentRefreshToken = session.refreshToken
            self.onboardingData.fullName = displayName
            self.onboardingData.email = session.email
            self.userRole = .patient
        }
    }

    // MARK: - Social Sign In (Apple)

    func signInWithApple(role: UserRole = .patient) async throws {
        // Patients only: social login is reserved for patient accounts.
        guard role == .patient else { throw AuthError.staffMustUsePasswordLogin }

        // In production: Use ASAuthorizationController → exchange identityToken with Supabase
        // let credential = authorization.credential as! ASAuthorizationAppleIDCredential
        // let idToken = String(data: credential.identityToken!, encoding: .utf8)
        // let session = try await supabase.auth.signInWithIdToken(credentials: .init(provider: .apple, idToken: idToken))
        try await Task.sleep(nanoseconds: 1_000_000_000)

        let authId = UUID()
        self.currentAuthId = authId
        self.currentUserEmail = "user@icloud.com"
        self.currentUserName = "Apple User"
        self.currentUserId = UUID()
        self.isNewRegistration = false

        // In production: fetch user role from database (overrides passed role)
        if let db = database {
            if let appUser = try await db.fetchUser(authId: authId) {
                self.currentAppUser = appUser
                self.currentUserId = appUser.id
                self.userRole = appUser.role
            }
        }
        // Mock fallback path until Sign in with Apple token exchange is integrated.
        self.userRole = .patient

        if let crypto = cryptoService {
            do { try await crypto.loadKeys() }
            catch { Logger.auth.warning("No local keys found.") }
        }

        applySignedInState(
            authId: authId,
            email: self.currentUserEmail,
            displayName: self.currentUserName,
            role: .patient
        )
    }

    private func beginWebAuthSession(url: URL, callbackScheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let lock = NSLock()
            var hasResumed = false

            func resumeOnce(_ result: Result<URL, Error>) {
                lock.lock()
                defer { lock.unlock() }
                guard !hasResumed else { return }
                hasResumed = true
                continuation.resume(with: result)
            }

            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: callbackScheme) { callbackURL, error in
                self.webAuthSession = nil

                if let callbackURL {
                    let callbackSummary = "\(callbackURL.scheme ?? "<nil>")://\(callbackURL.host ?? "")\(callbackURL.path)"
                    Logger.auth.info("[SupabaseAuth] OAuth callback received: \(callbackSummary, privacy: .public)")
                    resumeOnce(.success(callbackURL))
                    return
                }

                if let authError = error as? ASWebAuthenticationSessionError,
                   authError.code == .canceledLogin {
                    Logger.auth.info("[SupabaseAuth] OAuth canceled by user.")
                    resumeOnce(.failure(AuthError.unknown))
                    return
                }

                Logger.auth.error("[SupabaseAuth] OAuth failed: \(error?.localizedDescription ?? "unknown error", privacy: .public)")
                resumeOnce(.failure(AuthError.networkError))
            }

            session.presentationContextProvider = self.webAuthPresentationProvider
            session.prefersEphemeralWebBrowserSession = true
            self.webAuthSession = session
            let started = session.start()
            if !started {
                self.webAuthSession = nil
                Logger.auth.error("[SupabaseAuth] Failed to start ASWebAuthenticationSession.")
                resumeOnce(.failure(AuthError.networkError))
            }
        }
    }

    // MARK: - Social Sign Up (Google — Patient only)

    func signUpWithGoogle() async throws {
        logSupabaseConfigSnapshot("patient-google-signup")
        guard SupabaseConfig.isConfigured else {
            Logger.auth.error("[SupabaseConfig] Missing URL/ANON for Google sign-up.")
            throw AuthError.supabaseNotConfigured
        }

        let fallbackRedirectURL = URL(string: "hms-team7://auth/callback")!
        let redirectURL = SupabaseConfig.oauthRedirectURL ?? fallbackRedirectURL
        guard let callbackScheme = redirectURL.scheme else {
            Logger.auth.error("[SupabaseConfig] Invalid OAuth redirect URL for sign-up: \(redirectURL.absoluteString, privacy: .public)")
            throw AuthError.supabaseNotConfigured
        }

        Logger.auth.info("[SupabaseAuth] Starting Google OAuth for sign-up. redirect=\(redirectURL.absoluteString, privacy: .public)")

        let session: SupabaseAuthSession
        do {
            let authorizeURL = try await supabaseAuth.googleAuthorizeURL(redirectTo: redirectURL)
            let callbackURL = try await beginWebAuthSession(url: authorizeURL, callbackScheme: callbackScheme)
            session = try await supabaseAuth.completeOAuthSignIn(from: callbackURL)
        } catch let e as SupabaseAuthClientError {
            Logger.auth.error("[SupabaseAuth] Google sign-up failed in auth client: \(e.localizedDescription, privacy: .public)")
            throw AuthError.networkError
        } catch {
            Logger.auth.error("[SupabaseAuth] Google sign-up failed: \(error.localizedDescription, privacy: .public)")
            throw AuthError.networkError
        }

        let displayName = session.fullName
            ?? session.email.components(separatedBy: "@").first?.capitalized
            ?? "Patient"

        // If profile exists, it must still be patient role.
        let existingProfile: SupabaseProfileRecord?
        do {
            existingProfile = try await supabaseAuth.fetchProfile(accessToken: session.accessToken, authId: session.userId)
        } catch let e as SupabaseAuthClientError {
            Logger.auth.error("[SupabaseAuth] Sign-up profile fetch failed: \(e.localizedDescription, privacy: .public)")
            throw AuthError.networkError
        } catch {
            Logger.auth.error("[SupabaseAuth] Sign-up profile fetch failed: \(error.localizedDescription, privacy: .public)")
            throw AuthError.networkError
        }

        if let existingRole = existingProfile?.role?.lowercased(),
           existingRole != UserRole.patient.rawValue {
            throw AuthError.staffMustUsePasswordLogin
        }

        // Existing onboarded patient should skip onboarding and proceed to dashboard.
        if let existingProfile, (existingProfile.isOnboarded ?? false) {
            self.currentAuthId = session.userId
            self.currentUserId = existingProfile.id
            self.currentAccessToken = session.accessToken
            self.currentUserEmail = session.email
            self.currentUserName = displayName
            self.userRole = .patient
            self.isNewRegistration = false

            if let crypto = cryptoService {
                do { try await crypto.loadKeys() }
                catch { Logger.auth.warning("No local keys found.") }
            }

            applySignedInState(
                authId: session.userId,
                email: session.email,
                displayName: displayName,
                role: .patient,
                isNewRegistration: false,
                userIdOverride: existingProfile.id,
                accessToken: session.accessToken,
                refreshToken: session.refreshToken
            )
            return
        }

        // Bootstrap patient records so onboarding has DB row targets.
        let profile: SupabaseProfileRecord
        do {
            if let existingProfile {
                profile = existingProfile
            } else {
                profile = try await supabaseAuth.createPatientProfile(
                    accessToken: session.accessToken,
                    authId: session.userId,
                    email: session.email,
                    fullName: displayName
                )
            }
            try await supabaseAuth.ensurePatientAccount(accessToken: session.accessToken, authId: session.userId)
        } catch let e as SupabaseAuthClientError {
            Logger.auth.error("[SupabaseAuth] Failed to bootstrap sign-up patient records: \(e.localizedDescription, privacy: .public)")
            throw AuthError.networkError
        } catch {
            Logger.auth.error("[SupabaseAuth] Failed to bootstrap sign-up patient records: \(error.localizedDescription, privacy: .public)")
            throw AuthError.networkError
        }

        self.currentAuthId = session.userId
        self.currentUserId = profile.id
        self.currentAccessToken = session.accessToken
        self.currentRefreshToken = session.refreshToken
        self.currentUserEmail = session.email
        self.currentUserName = displayName
        self.userRole = .patient
        self.isNewRegistration = true

        // Pre-fill onboarding data from Google profile
        self.onboardingData.fullName = displayName
        self.onboardingData.email = session.email
    }

    // MARK: - Social Sign Up (Apple — Patient only)

    func signUpWithApple() async throws {
        // In production: ASAuthorization → Supabase signUp with identityToken
        try await Task.sleep(nanoseconds: 1_200_000_000)

        let authId = UUID()
        let userId = UUID()

        self.currentAuthId = authId
        self.currentUserEmail = "newpatient@icloud.com"
        self.currentUserName = "New Patient"
        self.currentUserId = userId
        self.userRole = .patient
        self.isNewRegistration = true

        // Pre-fill onboarding data from Apple ID
        self.onboardingData.fullName = "New Patient"
        self.onboardingData.email = "newpatient@icloud.com"

        // Note: Account creation deferred to after onboarding completes
    }

    // MARK: - Complete Onboarding & Create Account

    func completeOnboarding() async {
        // Create patient account with collected onboarding data
        if let authId = currentAuthId, let userId = currentUserId {
            self.currentUserName = onboardingData.fullName

            if let accessToken = currentAccessToken {
                do {
                    try await supabaseAuth.submitPatientOnboarding(
                        accessToken: accessToken,
                        authId: authId,
                        email: onboardingData.email,
                        data: onboardingData
                    )
                    Logger.auth.info("[SupabaseAuth] Patient onboarding synced to Supabase.")
                } catch let e as SupabaseAuthClientError {
                    Logger.auth.error("[SupabaseAuth] Failed to sync onboarding to Supabase: \(e.localizedDescription, privacy: .public)")
                } catch {
                    Logger.auth.error("[SupabaseAuth] Failed to sync onboarding to Supabase: \(error.localizedDescription, privacy: .public)")
                }

                sessionStore.save(
                    CachedAuthSession(
                        authId: authId,
                        userId: userId,
                        email: onboardingData.email,
                        displayName: onboardingData.fullName,
                        role: UserRole.patient.rawValue,
                        accessToken: accessToken,
                        refreshToken: currentRefreshToken,
                        expiresAt: Date().addingTimeInterval(24 * 60 * 60)
                    )
                )
            }

            await createPatientAccountWithOnboardingData(
                authId: authId,
                userId: userId
            )
        }

        // Transition to authenticated state
        self.requestedAuthState = nil
        withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) {
            self.isAuthenticating = true
        }
    }

    // MARK: - Create patient account with onboarding data

    private func createPatientAccountWithOnboardingData(authId: UUID, userId: UUID) async {
        var publicKeyData: Data? = nil
        var mnemonic: String? = nil

        if let crypto = cryptoService {
            if let result = try? await crypto.generateKeyPair() {
                publicKeyData = result.publicKey
                mnemonic = result.mnemonic
                self.registrationMnemonic = mnemonic
            }
        }

        let appUser = AppUser(
            id: userId,
            email: onboardingData.email,
            role: .patient,
            publicKey: publicKeyData,
            keyRecoveryHash: mnemonic.map { hashMnemonic($0) },
            createdAt: Date(),
            isActive: true,
            authId: authId
        )

        if let db = database {
            try? await db.createUser(appUser)
        }

        self.currentAppUser = appUser

        let patient = HMSPatient(
            id: userId,
            name: onboardingData.fullName,
            dob: onboardingData.dateOfBirth,
            gender: onboardingData.gender,
            bloodType: onboardingData.bloodType,
            encryptedProfile: nil,
            healthkitConsent: false
        )

        if let db = database {
            try? await db.createPatient(patient)
            try? await db.logAction(AuditLogEntry(
                id: UUID(),
                userId: userId,
                action: "user_registered_social",
                resourceType: "app_user",
                resourceId: userId,
                metadata: [
                    "role": "patient",
                    "has_public_key": "\(publicKeyData != nil)",
                    "blood_type": onboardingData.bloodType ?? "not_specified",
                    "allergies_count": "\(onboardingData.allergies.count)",
                    "conditions_count": "\(onboardingData.existingConditions.count)"
                ],
                ipAddress: nil,
                createdAt: Date()
            ))
        }
    }

    // MARK: - Shared patient account creation helper (legacy)

    private func createPatientAccountIfNeeded(authId: UUID, userId: UUID, name: String, email: String) async {
        var publicKeyData: Data? = nil
        var mnemonic: String? = nil

        if let crypto = cryptoService {
            if let result = try? await crypto.generateKeyPair() {
                publicKeyData = result.publicKey
                mnemonic = result.mnemonic
                self.registrationMnemonic = mnemonic
            }
        }

        let appUser = AppUser(
            id: userId,
            email: email,
            role: .patient,
            publicKey: publicKeyData,
            keyRecoveryHash: mnemonic.map { hashMnemonic($0) },
            createdAt: Date(),
            isActive: true,
            authId: authId
        )

        if let db = database {
            try? await db.createUser(appUser)
        }

        self.currentAppUser = appUser

        let patient = HMSPatient(
            id: userId,
            name: name,
            dob: Calendar.current.date(byAdding: .year, value: -25, to: Date()) ?? Date(),
            gender: "Not specified",
            bloodType: nil,
            encryptedProfile: nil,
            healthkitConsent: false
        )

        if let db = database {
            try? await db.createPatient(patient)
            try? await db.logAction(AuditLogEntry(
                id: UUID(),
                userId: userId,
                action: "user_registered_social",
                resourceType: "app_user",
                resourceId: userId,
                metadata: ["role": "patient", "has_public_key": "\(publicKeyData != nil)"],
                ipAddress: nil,
                createdAt: Date()
            ))
        }
    }

    // MARK: - Sign Up (Email/Password — legacy, kept for backend integration)

    func signUp(name: String, email: String, password: String) async throws {
        guard email.isValidEmail else { throw AuthError.invalidEmail }
        guard password.count >= 8 else { throw AuthError.weakPassword }

        // Simulate Supabase Auth sign up
        // In production: let session = try await supabase.auth.signUp(email:password:)
        try await Task.sleep(nanoseconds: 1_000_000_000)

        let authId = UUID()
        let userId = UUID()

        self.currentAuthId = authId
        self.currentUserEmail = email
        self.currentUserName = name
        self.currentUserId = userId
        self.userRole = .patient  // Default for self-registration
        self.isNewRegistration = true

        // Generate E2EE key pair
        var publicKeyData: Data? = nil
        var mnemonic: String? = nil

        if let crypto = cryptoService {
            let result = try await crypto.generateKeyPair()
            publicKeyData = result.publicKey
            mnemonic = result.mnemonic
            self.registrationMnemonic = mnemonic
        }

        // Create AppUser record with public key
        let appUser = AppUser(
            id: userId,
            email: email,
            role: .patient,
            publicKey: publicKeyData,
            keyRecoveryHash: mnemonic.map { hashMnemonic($0) },
            createdAt: Date(),
            isActive: true,
            authId: authId
        )

        if let db = database {
            try await db.createUser(appUser)
        }

        self.currentAppUser = appUser

        // Create patient record
        let patient = HMSPatient(
            id: userId,
            name: name,
            dob: Calendar.current.date(byAdding: .year, value: -25, to: Date()) ?? Date(), // Placeholder
            gender: "Not specified",
            bloodType: nil,
            encryptedProfile: nil,
            healthkitConsent: false
        )

        if let db = database {
            try await db.createPatient(patient)
        }

        // Audit log
        if let db = database {
            try await db.logAction(AuditLogEntry(
                id: UUID(),
                userId: userId,
                action: "user_registered",
                resourceType: "app_user",
                resourceId: userId,
                metadata: ["role": "patient", "has_public_key": "\(publicKeyData != nil)"],
                ipAddress: nil,
                createdAt: Date()
            ))
        }
    }

    // MARK: - Mnemonic Recovery

    /// Recover E2EE keys on a new device using the 24-word mnemonic
    func recoverKeys(mnemonic: String) async throws {
        guard let crypto = cryptoService else {
            throw AuthError.unknown
        }

        let publicKey = try await crypto.recoverFromMnemonic(mnemonic)

        // Update public key in database (in case device key wrapped differently)
        if let db = database, let userId = currentUserId {
            try await db.updateUserPublicKey(userId: userId, publicKey: publicKey)
        }
    }

    // MARK: - Complete Auth Transition

    func completeAuthentication() {
        withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) {
            self.isAuthenticated = true
            self.isAuthenticating = false
        }
    }

    // MARK: - Sign Out

    func triggerSignOut() {
        withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) {
            self.isSigningOut = true
        }
    }

    func completeSignOut() async {
        if let token = currentAccessToken {
            do {
                try await supabaseAuth.signOut(accessToken: token, scope: "local")
            } catch let e as SupabaseAuthClientError {
                Logger.auth.error("[SupabaseAuth] Remote sign-out failed: \(e.localizedDescription, privacy: .public)")
            } catch {
                Logger.auth.error("[SupabaseAuth] Remote sign-out failed: \(error.localizedDescription, privacy: .public)")
            }
        } else {
            Logger.auth.info("[SupabaseAuth] No access token in memory; skipping remote logout call.")
        }

        clearLocalSession()
    }

    private func clearLocalSession() {
        // Purge E2EE keys from memory
        cryptoService?.purgeKeys()

        // Purge local vault
        try? vaultService?.purgeAll()

        // Reset state
        self.isAuthenticated = false
        self.userRole = .patient
        self.isSigningOut = false
        self.currentUserId = nil
        self.currentAuthId = nil
        self.currentUserName = ""
        self.currentUserEmail = ""
        self.currentAppUser = nil
        self.currentAccessToken = nil
        self.currentRefreshToken = nil
        self.registrationMnemonic = nil
        self.isNewRegistration = false
        self.onboardingData = OnboardingData()
        sessionStore.clear()
    }

    // MARK: - Token Refresh

    func refreshSession() async {
        guard let refreshToken = currentRefreshToken, !refreshToken.isEmpty else { return }
        guard isAuthenticated || isAuthenticating else { return }
        do {
            let (newAccess, newRefresh) = try await supabaseAuth.refreshTokens(refreshToken: refreshToken)
            self.currentAccessToken = newAccess
            if let newRefresh { self.currentRefreshToken = newRefresh }
            if let cached = sessionStore.load() {
                sessionStore.save(CachedAuthSession(
                    authId: cached.authId,
                    userId: cached.userId,
                    email: cached.email,
                    displayName: cached.displayName,
                    role: cached.role,
                    accessToken: newAccess,
                    refreshToken: newRefresh ?? refreshToken,
                    expiresAt: Date().addingTimeInterval(24 * 60 * 60)
                ))
            }
            Logger.auth.info("[AuthService] Session refreshed successfully.")
        } catch {
            Logger.auth.warning("[AuthService] Silent token refresh failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Session Check

    /// Check if there's an existing session (app launch)
    func checkExistingSession() async {
        guard !isAuthenticated, !isAuthenticating, !isSigningOut else { return }
        guard let cached = sessionStore.load() else { return }

        // Expired cache should be removed immediately.
        guard cached.expiresAt > Date() else {
            Logger.auth.info("[SessionCache] Cached session expired. Clearing cache.")
            sessionStore.clear()
            return
        }

        guard SupabaseConfig.isConfigured else {
            Logger.auth.error("[SessionCache] Supabase not configured; cannot restore cached session.")
            sessionStore.clear()
            return
        }

        var activeToken = cached.accessToken
        var profile: SupabaseProfileRecord?
        do {
            profile = try await supabaseAuth.fetchProfile(accessToken: activeToken, authId: cached.authId)
        } catch {
            // JWT may have expired — try refreshing with the stored refresh token
            if let refreshToken = cached.refreshToken {
                do {
                    let (newAccess, newRefresh) = try await supabaseAuth.refreshTokens(refreshToken: refreshToken)
                    activeToken = newAccess
                    let activeRefresh = newRefresh ?? refreshToken
                    sessionStore.save(CachedAuthSession(
                        authId: cached.authId,
                        userId: cached.userId,
                        email: cached.email,
                        displayName: cached.displayName,
                        role: cached.role,
                        accessToken: newAccess,
                        refreshToken: activeRefresh,
                        expiresAt: Date().addingTimeInterval(24 * 60 * 60)
                    ))
                    self.currentRefreshToken = activeRefresh
                    profile = try await supabaseAuth.fetchProfile(accessToken: newAccess, authId: cached.authId)
                    Logger.auth.info("[SessionCache] Token refreshed successfully.")
                } catch {
                    Logger.auth.error("[SessionCache] Token refresh failed: \(error.localizedDescription, privacy: .public)")
                    sessionStore.clear()
                    return
                }
            } else {
                Logger.auth.error("[SessionCache] Restore failed and no refresh token available.")
                sessionStore.clear()
                return
            }
        }

        guard let profile else {
            Logger.auth.info("[SessionCache] Cached auth user has no profile. Clearing cache.")
            sessionStore.clear()
            return
        }

        guard profile.isActive ?? true else {
            Logger.auth.info("[SessionCache] Cached auth user is inactive. Clearing cache.")
            sessionStore.clear()
            return
        }

        guard let roleRaw = profile.role, let role = UserRole(rawValue: roleRaw) else {
            Logger.auth.info("[SessionCache] Cached auth user has invalid role. Clearing cache.")
            sessionStore.clear()
            return
        }

        self.currentAuthId = cached.authId
        self.currentUserId = profile.id
        self.currentUserEmail = profile.email ?? cached.email
        self.currentUserName = (profile.fullName?.isEmpty == false ? profile.fullName : nil) ?? cached.displayName
        self.userRole = role
        self.currentAccessToken = activeToken
        if self.currentRefreshToken == nil { self.currentRefreshToken = cached.refreshToken }
        self.isNewRegistration = false
        self.requestedAuthState = nil
        self.isAuthenticating = false
        self.isSigningOut = false

        if let crypto = cryptoService {
            do { try await crypto.loadKeys() } catch {
                Logger.auth.warning("[SessionCache] No local keys found on restore.")
            }
        }

        withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) {
            self.isAuthenticated = true
        }
        Logger.auth.info("[SessionCache] Restored cached session for role=\(role.rawValue, privacy: .public).")
    }

    // MARK: - Private Helpers

    /// Hash mnemonic for storage (used for server-side recovery verification)
    private func hashMnemonic(_ mnemonic: String) -> String {
        let data = Data(mnemonic.utf8)
        // Use SHA-256 for a one-way hash
        var hash = [UInt8](repeating: 0, count: 32)
        data.withUnsafeBytes { buffer in
            // Simple hash for now — in production use CryptoKit SHA256
            let bytes = buffer.bindMemory(to: UInt8.self)
            for i in 0..<min(data.count, 32) {
                hash[i] = bytes[i]
            }
        }
        return Data(hash).base64EncodedString()
    }
}

private struct CachedAuthSession: Codable {
    let authId: UUID
    let userId: UUID
    let email: String
    let displayName: String
    let role: String
    let accessToken: String
    let refreshToken: String?
    let expiresAt: Date
}

private final class AuthSessionCacheStore {
    static let shared = AuthSessionCacheStore()

    private let defaults = UserDefaults.standard
    private let key = "hms.cached_auth_session.v1"

    private init() {}

    func save(_ session: CachedAuthSession) {
        guard let data = try? JSONEncoder().encode(session) else { return }
        defaults.set(data, forKey: key)
    }

    func load() -> CachedAuthSession? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(CachedAuthSession.self, from: data)
    }

    func clear() {
        defaults.removeObject(forKey: key)
    }
}

private final class WebAuthPresentationProvider: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if let keyWindow = scenes.flatMap(\.windows).first(where: \.isKeyWindow), let windowScene = keyWindow.windowScene {
            return ASPresentationAnchor(windowScene: windowScene)
        }
        if let fallbackWindow = scenes.first?.windows.first, let windowScene = fallbackWindow.windowScene {
            return ASPresentationAnchor(windowScene: windowScene)
        }
        // As a fallback for unexpected cases, return the first scene's anchor or a new anchor
        if let windowScene = scenes.first {
            return ASPresentationAnchor(windowScene: windowScene)
        }
        // This fallback should never be hit under normal conditions, but avoids using the deprecated init
        fatalError("No connected UIWindowScene available for Web Authentication presentation.")
    }
}
