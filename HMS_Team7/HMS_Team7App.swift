//
//  HMS_Team7App.swift
//  HMS_Team7
//
//  Hospital Management System
//

import SwiftUI
import SwiftData

@main
struct HMS_Team7App: App {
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
                    // Wire services into AuthService
                    auth.cryptoService = cryptoService
                    auth.vaultService = vaultService
                    auth.database = HMS_Team7App.sharedDatabase
                    // Wire intent data provider for Siri / Shortcuts
                    HMSIntentDataProvider.shared.configure(with: dataStore)
                    Task { await auth.checkExistingSession() }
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
            ProgressionInsight.self
        ])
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
            case .patient:
                try await dataStore.refreshPatientBookingData(
                    accessToken: accessToken,
                    patientId: userId
                )
            case .admin, .labStaff, .pharmacyStaff:
                break
            }
        } catch {
            dataStore.resetRuntimeData()
        }
    }
}
