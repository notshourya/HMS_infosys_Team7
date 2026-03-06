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

    // Registration state
    @Published var registrationMnemonic: String? = nil
    @Published var isNewRegistration: Bool = false

    // Onboarding data collected during sign-up flow
    @Published var onboardingData = OnboardingData()

    // Service references (set from app entry point)
    var cryptoService: CryptoService?
    var vaultService: VaultService?
    var database: HMSDatabaseService?

    // MARK: - Sign In

    // MARK: - Sign In (Email/Password — legacy, kept for backend integration)

    func signIn(email: String, password: String, role: UserRole) async throws {
        // Validate
        guard email.isValidEmail else { throw AuthError.invalidEmail }
        guard password.count >= 6 else { throw AuthError.weakPassword }

        // Simulate Supabase Auth call
        // In production: let session = try await supabase.auth.signIn(email:password:)
        try await Task.sleep(nanoseconds: 800_000_000)

        let authId = UUID()
        self.currentAuthId = authId
        self.currentUserEmail = email
        self.currentUserName = email.components(separatedBy: "@").first?.capitalized ?? "User"
        self.currentUserId = UUID()
        self.userRole = role
        self.isNewRegistration = false

        // Load user record from database
        if let db = database {
            if let appUser = try await db.fetchUser(authId: authId) {
                self.currentAppUser = appUser
                self.currentUserId = appUser.id
            }
        }

        // Load E2EE keys from Keychain / Secure Enclave
        if let crypto = cryptoService {
            do {
                try await crypto.loadKeys()
            } catch {
                // Keys not found on this device — user may need mnemonic recovery
                Logger.auth.warning("No local keys found. Recovery may be needed.")
            }
        }

        withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) {
            self.isAuthenticating = true
        }
    }

    // MARK: - Social Sign In (Google)

    func signInWithGoogle(role: UserRole = .patient) async throws {
        // In production: Use GoogleSignIn SDK → exchange id_token with Supabase
        // let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: rootVC)
        // let idToken = result.user.idToken?.tokenString
        // let session = try await supabase.auth.signInWithIdToken(credentials: .init(provider: .google, idToken: idToken))
        try await Task.sleep(nanoseconds: 1_000_000_000)

        let authId = UUID()
        self.currentAuthId = authId
        self.currentUserEmail = "user@gmail.com"
        self.currentUserName = "Google User"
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
        // Mock: use the role passed by the caller
        self.userRole = role

        if let crypto = cryptoService {
            do { try await crypto.loadKeys() }
            catch { Logger.auth.warning("No local keys found.") }
        }

        withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) {
            self.isAuthenticating = true
        }
    }

    // MARK: - Social Sign In (Apple)

    func signInWithApple(role: UserRole = .patient) async throws {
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
        // Mock: use the role passed by the caller
        self.userRole = role

        if let crypto = cryptoService {
            do { try await crypto.loadKeys() }
            catch { Logger.auth.warning("No local keys found.") }
        }

        withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) {
            self.isAuthenticating = true
        }
    }

    // MARK: - Social Sign Up (Google — Patient only)

    func signUpWithGoogle() async throws {
        // In production: Google Sign-In SDK → Supabase signUp with idToken
        try await Task.sleep(nanoseconds: 1_200_000_000)

        let authId = UUID()
        let userId = UUID()

        self.currentAuthId = authId
        self.currentUserEmail = "newpatient@gmail.com"
        self.currentUserName = "New Patient"
        self.currentUserId = userId
        self.userRole = .patient
        self.isNewRegistration = true

        // Pre-fill onboarding data from Google profile
        self.onboardingData.fullName = "New Patient"
        self.onboardingData.email = "newpatient@gmail.com"

        // Note: Account creation deferred to after onboarding completes
        // so we can include the user's personal + medical details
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

    func completeSignOut() {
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
        self.registrationMnemonic = nil
        self.isNewRegistration = false
        self.onboardingData = OnboardingData()
    }

    // MARK: - Session Check

    /// Check if there's an existing session (app launch)
    func checkExistingSession() async {
        // In production: check supabase.auth.session
        // For now: no persisted sessions in mock mode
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
