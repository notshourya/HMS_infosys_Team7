//
//  HMS_Team7App.swift
//  HMS_Team7
//
//  Hospital Management System
//

import SwiftUI
import SwiftData
import UserNotifications
#if canImport(StripePaymentSheet)
import StripePaymentSheet
#endif

final class HMSNotificationAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .badge])
    }
}

@main
struct HMS_Team7App: App {
    @UIApplicationDelegateAdaptor(HMSNotificationAppDelegate.self) private var appDelegate
    @StateObject private var auth = AuthService()
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var dataStore = HMSDataStore()
    @StateObject private var cryptoService: CryptoService
    @StateObject private var vaultService = VaultService()
    @StateObject private var healthKitService = HealthKitService()
    @StateObject private var visionService = VisionService()

    // Services initialized with the mock database
    @StateObject private var paymentService: PaymentService
    @StateObject private var reminderService: ReminderService
    @StateObject private var inventoryService: InventoryService
    @StateObject private var consentService: ConsentService
    @StateObject private var calendarService: CalendarService

    // Intelligence Layer services
    @StateObject private var mlInsightService = MLInsightService()
    @StateObject private var drugInteractionService: DrugInteractionService
    @StateObject private var summaryService: SummaryService

    // Phase 6 — Polish & Intents
    @StateObject private var pdfExportService = PDFExportService()

    @State private var deepLinkError: String? = nil

    /// Shared mock database instance
    private static let sharedDatabase: MockDatabaseService = MockDatabaseService()

    init() {
        let db = HMS_Team7App.sharedDatabase
        let crypto = CryptoService()
        let drugService = DrugInteractionService()

        _cryptoService = StateObject(wrappedValue: crypto)
        _drugInteractionService = StateObject(wrappedValue: drugService)
        _paymentService = StateObject(wrappedValue: PaymentService(database: db))
        _reminderService = StateObject(wrappedValue: ReminderService(database: db))
        _inventoryService = StateObject(wrappedValue: InventoryService(database: db))
        _consentService = StateObject(wrappedValue: ConsentService(database: db, cryptoService: crypto))
        _calendarService = StateObject(wrappedValue: CalendarService(database: db))
        _summaryService = StateObject(wrappedValue: SummaryService(drugInteractionService: drugService))

#if canImport(StripePaymentSheet)
        // Set the Stripe publishable key once at launch so PaymentSheet never crashes
        // due to a nil key at presentation time.
        if let key = StripeClientConfig.publishableKey, !key.isEmpty {
            STPAPIClient.shared.publishableKey = key
        } else {
            assertionFailure("STRIPE_PUBLISHABLE_KEY is missing from Info.plist. Add it before using PaymentSheet.")
        }
#endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(auth)
                .environmentObject(dataStore)
                .environmentObject(cryptoService)
                .environmentObject(vaultService)
                .environmentObject(paymentService)
                .environmentObject(reminderService)
                .environmentObject(inventoryService)
                .environmentObject(consentService)
                .environmentObject(healthKitService)
                .environmentObject(visionService)
                .environmentObject(calendarService)
                .environmentObject(mlInsightService)
                .environmentObject(drugInteractionService)
                .environmentObject(summaryService)
                .environmentObject(pdfExportService)
                .onAppear {
                    auth.cryptoService = cryptoService
                    auth.vaultService = vaultService
                    auth.database = HMS_Team7App.sharedDatabase
                    HMSIntentDataProvider.shared.configure(with: dataStore)
                    Task { await auth.checkExistingSession() }
                }
                .onOpenURL { url in
                    handleIncomingURL(url)
                }
                .alert("Invite Link Error", isPresented: Binding(
                    get: { deepLinkError != nil },
                    set: { if !$0 { deepLinkError = nil } }
                )) {
                    Button("OK") { deepLinkError = nil }
                } message: {
                    Text(deepLinkError ?? "")
                }
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .active {
                        Task { await auth.refreshSession() }
                    }
                }
                .onChange(of: auth.currentUserId) { _, _ in
                    dataStore.resetRuntimeData()
                    Task { await refreshRoleScopedData() }
                }
                .onChange(of: auth.isAuthenticated) { _, isAuthenticated in
                    if !isAuthenticated {
                        dataStore.resetRuntimeData()
                    } else {
                        Task { await refreshRoleScopedData() }
                    }
                }
        }
        .modelContainer(for: [
            PrescriptionItem.self,
            HealthDataEntry.self,
            AISummary.self,
            ProgressionInsight.self,
            SymptomChatSession.self
        ])
    }

    // MARK: - Deep Link Handling

    /// Parses `hms-team7://auth/reset` deep links from Supabase invite/reset emails.
    /// Handles both implicit flow (#access_token=…) and PKCE flow (?code=…).
    private func handleIncomingURL(_ url: URL) {
        guard url.scheme == "hms-team7" else { return }

        var params: [String: String] = [:]
        if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let items = comps.queryItems {
            for item in items { params[item.name] = item.value ?? "" }
        }
        if let fragment = URLComponents(url: url, resolvingAgainstBaseURL: false)?.fragment {
            for pair in fragment.split(separator: "&") {
                let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
                if let key = parts.first {
                    params[key] = parts.count > 1 ? (parts[1].removingPercentEncoding ?? parts[1]) : ""
                }
            }
        }

        let host = url.host ?? ""
        let path = url.path
        let isResetPath = path == "/reset" || path.hasPrefix("/reset")
        let isCallbackPath = path == "/callback" || path.hasPrefix("/callback")
        guard host == "auth" && (isResetPath || isCallbackPath) else { return }

        // Dismiss auth sheet so SetPasswordView isn't covered
        auth.requestedAuthState = nil

        // Implicit flow: access_token arrives directly in the fragment
        if let token = params["access_token"], !token.isEmpty {
            auth.pendingInviteToken = token
            return
        }

        // token_hash flow: custom email template embeds the hash directly in the
        // deep link (hms-team7://auth/reset?token_hash=…&type=invite).
        // This is the recommended approach for mobile apps — avoids the PKCE redirect.
        if let tokenHash = params["token_hash"], !tokenHash.isEmpty {
            let otpType = params["type"] ?? "invite"
            Task {
                do {
                    let token = try await SupabaseAuthService.shared.verifyTokenHash(tokenHash, type: otpType)
                    await MainActor.run { auth.pendingInviteToken = token }
                } catch {
                    print("[DeepLink] token_hash verification failed: \(error.localizedDescription)")
                    await MainActor.run { deepLinkError = "Invite link verification failed: \(error.localizedDescription). Please ask your admin to resend the invitation." }
                }
            }
            return
        }

        // PKCE flow fallback: exchange the one-time code for an access token.
        // This requires the client to have stored a code_verifier — only works for
        // client-initiated flows, not server-sent invite emails.
        if let code = params["code"], !code.isEmpty {
            Task {
                do {
                    let token = try await SupabaseAuthService.shared.exchangePKCECode(code)
                    await MainActor.run { auth.pendingInviteToken = token }
                } catch {
                    print("[DeepLink] PKCE code exchange failed: \(error.localizedDescription)")
                    await MainActor.run { deepLinkError = "Invite link exchange failed: \(error.localizedDescription). Please ask your admin to resend the invitation." }
                }
            }
        }
    }

    @MainActor
    private func refreshRoleScopedData() async {
        guard auth.isAuthenticated,
              let accessToken = auth.currentAccessToken,
              let userId = auth.currentUserId else {
            return
        }

        do {
            switch auth.userRole {
            case .doctor, .nurse:
                try await dataStore.refreshDoctorAppointmentsData(
                    accessToken: accessToken,
                    doctorId: userId
                )
                try await dataStore.refreshDoctorPrescriptionsData(
                    accessToken: accessToken,
                    doctorId: userId
                )
            case .patient:
                try await dataStore.refreshPatientBookingData(
                    accessToken: accessToken,
                    patientId: userId
                )
                try await dataStore.refreshPatientPrescriptionsAndLabData(
                    accessToken: accessToken,
                    patientId: userId
                )
            case .labStaff:
                try await dataStore.refreshLabStaffData(accessToken: accessToken)
            case .admin, .pharmacyStaff:
                break
            }
        } catch {
            dataStore.resetRuntimeData()
        }
    }
}
