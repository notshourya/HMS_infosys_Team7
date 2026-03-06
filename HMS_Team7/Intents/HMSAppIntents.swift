//
//  HMSAppIntents.swift
//  HMS
//
//  Hospital Management System — App Intents for Siri & Shortcuts
//  Phase 6: Role-based intents across 3 categories:
//    A — Informational (safe, returns data without opening app)
//    B — Sensitive (opens app with deep link)
//    C — Workflow Acceleration (starts flow in-app)
//

import AppIntents
import SwiftUI

// MARK: - App Shortcuts Provider

struct HMSShortcutsProvider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: CheckNextAppointmentIntent(),
            phrases: [
                "Check my next appointment in \(.applicationName)",
                "What's my next appointment in \(.applicationName)",
                "When is my next \(.applicationName) appointment",
                "Next appointment \(.applicationName)"
            ],
            shortTitle: "Next Appointment",
            systemImageName: "calendar.badge.clock"
        )
        AppShortcut(
            intent: NextMedicationReminderIntent(),
            phrases: [
                "Next medication reminder in \(.applicationName)",
                "When do I take my medicine \(.applicationName)",
                "Next pill reminder \(.applicationName)"
            ],
            shortTitle: "Next Medication",
            systemImageName: "pill.fill"
        )
        AppShortcut(
            intent: TodaysPatientsIntent(),
            phrases: [
                "Show today's patients in \(.applicationName)",
                "How many patients today \(.applicationName)",
                "Today's patient list \(.applicationName)"
            ],
            shortTitle: "Today's Patients",
            systemImageName: "person.2.fill"
        )
        AppShortcut(
            intent: CheckStockLevelsIntent(),
            phrases: [
                "Check stock levels in \(.applicationName)",
                "Low stock items \(.applicationName)",
                "Pharmacy inventory \(.applicationName)"
            ],
            shortTitle: "Stock Levels",
            systemImageName: "shippingbox.fill"
        )
        AppShortcut(
            intent: BookAppointmentIntent(),
            phrases: [
                "Book an appointment in \(.applicationName)",
                "Schedule a visit \(.applicationName)",
                "Book doctor appointment \(.applicationName)"
            ],
            shortTitle: "Book Appointment",
            systemImageName: "plus.circle.fill"
        )
        AppShortcut(
            intent: ShowLatestReportIntent(),
            phrases: [
                "Show my latest report in \(.applicationName)",
                "Latest lab results \(.applicationName)",
                "My recent test results \(.applicationName)"
            ],
            shortTitle: "Latest Report",
            systemImageName: "doc.text.fill"
        )
        AppShortcut(
            intent: UploadLabResultIntent(),
            phrases: [
                "Upload a lab result in \(.applicationName)",
                "Add lab result \(.applicationName)",
                "Enter test result \(.applicationName)"
            ],
            shortTitle: "Upload Lab Result",
            systemImageName: "testtube.2"
        )
    }
}

// ─────────────────────────────────────────────
// MARK: - Category A: Informational (Safe)
// Returns data via Siri/Shortcuts without opening app
// ─────────────────────────────────────────────

// MARK: 1. Check Next Appointment
// Roles: Patient ✅ Doctor ✅ Admin ✅

struct CheckNextAppointmentIntent: AppIntent {
    static var title: LocalizedStringResource = "Check Next Appointment"
    static var description = IntentDescription("Shows your next upcoming appointment in HMS.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = await HMSIntentDataProvider.shared.dataStore()

        let (appointment, doctorName) = await MainActor.run {
            let appt = store.upcomingAppointments.first
            let name = appt.flatMap { store.doctor(for: $0.doctorId) }?.fullName ?? "your doctor"
            return (appt, name)
        }

        guard let appointment else {
            return .result(dialog: "You have no upcoming appointments.")
        }

        let dateStr = appointment.scheduledAt.formatted(date: .abbreviated, time: .shortened)

        return .result(dialog: "Your next appointment is with \(doctorName) on \(dateStr). Status: \(appointment.status.displayName).")
    }
}

// MARK: 2. Next Medication Reminder
// Roles: Patient ✅ only

struct NextMedicationReminderIntent: AppIntent {
    static var title: LocalizedStringResource = "Next Medication Reminder"
    static var description = IntentDescription("Shows your next upcoming medication reminder.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = await HMSIntentDataProvider.shared.dataStore()

        let reminder = await MainActor.run {
            store.medicationReminders
                .sorted { $0.scheduledAt < $1.scheduledAt }
                .first { $0.scheduledAt > Date() }
        }

        guard let reminder else {
            return .result(dialog: "You have no upcoming medication reminders.")
        }

        let timeStr = reminder.scheduledAt.formatted(date: .omitted, time: .shortened)
        return .result(dialog: "Your next medication reminder is \"\(reminder.title)\" at \(timeStr).")
    }
}

// MARK: 3. Today's Patients
// Roles: Doctor ✅ Admin ✅

struct TodaysPatientsIntent: AppIntent {
    static var title: LocalizedStringResource = "Show Today's Patients"
    static var description = IntentDescription("Shows how many patients are scheduled for today.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = await HMSIntentDataProvider.shared.dataStore()

        let (patientCount, totalAppts, confirmed) = await MainActor.run {
            let todayAppts = store.todayAppointments
            let pCount = Set(todayAppts.map(\.patientId)).count
            let cCount = todayAppts.filter { $0.status == .confirmed }.count
            return (pCount, todayAppts.count, cCount)
        }

        if totalAppts == 0 {
            return .result(dialog: "No patients are scheduled for today.")
        }

        return .result(dialog: "You have \(patientCount) patient\(patientCount == 1 ? "" : "s") across \(totalAppts) appointment\(totalAppts == 1 ? "" : "s") today. \(confirmed) confirmed.")
    }
}

// MARK: 4. Check Stock Levels
// Roles: Pharmacy Staff ✅ Admin ✅

struct CheckStockLevelsIntent: AppIntent {
    static var title: LocalizedStringResource = "Check Stock Levels"
    static var description = IntentDescription("Shows pharmacy inventory and low stock alerts.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = await HMSIntentDataProvider.shared.dataStore()

        let (totalItems, lowStockNames, lowStockCount) = await MainActor.run {
            let total = store.inventory.count
            let low = store.lowStockItems
            let names = low.prefix(3).map(\.name).joined(separator: ", ")
            return (total, names, low.count)
        }

        if lowStockCount == 0 {
            return .result(dialog: "All \(totalItems) inventory items are well-stocked. No low stock alerts.")
        }

        let moreCount = max(0, lowStockCount - 3)
        let suffix = moreCount > 0 ? ", and \(moreCount) more" : ""

        return .result(dialog: "\(lowStockCount) item\(lowStockCount == 1 ? " is" : "s are") low on stock: \(lowStockNames)\(suffix). Total inventory: \(totalItems) items.")
    }
}

// ─────────────────────────────────────────────
// MARK: - Category B: Sensitive (Opens App)
// Triggers app open with deep link — data shown only in-app
// ─────────────────────────────────────────────

// MARK: 5. Show Latest Report
// Roles: Patient ✅ (own), Doctor ✅ (assigned)

struct ShowLatestReportIntent: AppIntent {
    static var title: LocalizedStringResource = "Show Latest Report"
    static var description = IntentDescription("Opens the app to show your latest lab results or medical report.")
    static var openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = await HMSIntentDataProvider.shared.dataStore()

        let latestLab = await MainActor.run {
            store.labTests
                .filter { $0.status == .delivered || $0.status == .resultsReady }
                .sorted { $0.scheduledDate > $1.scheduledDate }
                .first
        }

        if let lab = latestLab {
            return .result(dialog: "Opening your latest \(lab.testName) result from \(lab.scheduledDate.formatted(date: .abbreviated, time: .omitted)).")
        }

        return .result(dialog: "No completed reports found. Opening lab tests.")
    }
}

// MARK: 6. Upload Lab Result
// Roles: Lab Staff ✅ only

struct UploadLabResultIntent: AppIntent {
    static var title: LocalizedStringResource = "Upload Lab Result"
    static var description = IntentDescription("Opens the app to upload a new lab test result.")
    static var openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult & ProvidesDialog {
        return .result(dialog: "Opening lab result upload...")
    }
}

// ─────────────────────────────────────────────
// MARK: - Category C: Workflow Acceleration
// Starts a flow in-app via Siri/Shortcuts
// ─────────────────────────────────────────────

// MARK: 7. Book Appointment
// Roles: Patient ✅ only

struct BookAppointmentIntent: AppIntent {
    static var title: LocalizedStringResource = "Book Appointment"
    static var description = IntentDescription("Opens the app to book a new appointment with a doctor.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Specialty")
    var specialty: String?

    func perform() async throws -> some IntentResult & ProvidesDialog {
        if let specialty {
            return .result(dialog: "Opening appointment booking for \(specialty)...")
        }
        return .result(dialog: "Opening appointment booking...")
    }
}

// ─────────────────────────────────────────────
// MARK: - Intent Data Provider
// Thread-safe data access for App Intents
// ─────────────────────────────────────────────

@MainActor
final class HMSIntentDataProvider {
    static let shared = HMSIntentDataProvider()
    private var _dataStore: HMSDataStore?

    /// Returns the shared data store. Creates a fresh one if needed.
    func dataStore() -> HMSDataStore {
        if let existing = _dataStore {
            return existing
        }
        let store = HMSDataStore()
        _dataStore = store
        return store
    }

    /// Called from HMSApp.init to inject the real data store
    func configure(with store: HMSDataStore) {
        _dataStore = store
    }
}
