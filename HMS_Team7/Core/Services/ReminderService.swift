//
//  ReminderService.swift
//  HMS
//
//  Hospital Management System — Reminder & Notification Service
//
//  Manages: Local notifications (UNUserNotificationCenter),
//  medication reminders, appointment reminders, follow-up reminders,
//  medication adherence tracking, purchase → reminder auto-link.
//

import Foundation
import UserNotifications
import Combine
import os

// MARK: - Reminder Errors

enum ReminderError: Error, LocalizedError {
    case notificationPermissionDenied
    case reminderNotFound
    case schedulingFailed(String)
    case adherenceUpdateFailed

    var errorDescription: String? {
        switch self {
        case .notificationPermissionDenied: "Notification permission is required for reminders."
        case .reminderNotFound: "Reminder not found."
        case .schedulingFailed(let detail): "Failed to schedule reminder: \(detail)"
        case .adherenceUpdateFailed: "Failed to update adherence record."
        }
    }
}

// MARK: - Medication Adherence Record

struct MedicationAdherence: Codable, Identifiable {
    let id: UUID
    var reminderId: UUID
    var scheduledDate: Date
    var scheduledTime: String   // "HH:mm"
    var takenAt: Date?
    var status: AdherenceStatus
}

enum AdherenceStatus: String, Codable {
    case pending
    case taken
    case missed
    case skipped
}

// MARK: - ReminderService

@MainActor
class ReminderService: ObservableObject {

    private let database: HMSDatabaseService
    private let notificationCenter = UNUserNotificationCenter.current()

    @Published var isPermissionGranted: Bool = false
    @Published var adherenceRecords: [MedicationAdherence] = []

    /// 1-hour window to mark medication as "Taken" before it becomes "Missed"
    private let adherenceWindowMinutes: Int = 60

    init(database: HMSDatabaseService) {
        self.database = database
    }

    // MARK: - Permission

    func requestPermission() async throws {
        let settings = await notificationCenter.notificationSettings()

        switch settings.authorizationStatus {
        case .authorized, .provisional:
            isPermissionGranted = true
        case .notDetermined:
            let granted = try await notificationCenter.requestAuthorization(
                options: [.alert, .badge, .sound]
            )
            isPermissionGranted = granted
            if !granted { throw ReminderError.notificationPermissionDenied }
        case .denied:
            isPermissionGranted = false
            throw ReminderError.notificationPermissionDenied
        case .ephemeral:
            isPermissionGranted = true
        @unknown default:
            break
        }
    }

    // MARK: - Schedule Medication Reminders

    /// Auto-create reminders from prescription items after purchase.
    /// This is the purchase → reminder auto-link (Section 4.7).
    func createRemindersFromPurchase(
        patientId: UUID,
        prescriptionId: UUID,
        items: [PrescriptionItem],
        purchasedQuantities: [UUID: Int]  // itemId → quantity purchased
    ) async throws -> [HMSReminder] {
        var createdReminders: [HMSReminder] = []

        for item in items where item.itemType == "medication" {
            guard let medName = item.medicationName,
                  let freqPerDay = item.frequencyPerDay,
                  let durationDays = item.durationDays,
                  freqPerDay > 0 else { continue }

            let purchased = purchasedQuantities[item.id] ?? item.totalQuantity ?? 0

            // Calculate actual days covered based on purchased quantity
            let actualDays = purchased / max(freqPerDay, 1)

            // Generate time slots
            let timeSlots = generateTimeSlots(frequencyPerDay: freqPerDay)

            for (_, timeSlot) in timeSlots.enumerated() {
                let reminder = HMSReminder(
                    id: UUID(),
                    patientId: patientId,
                    prescriptionItemId: item.id,
                    type: .medication,
                    title: "\(medName) \(item.dosage ?? "")",
                    timeOfDay: timeSlot,
                    startDate: Date(),
                    endDate: Calendar.current.date(byAdding: .day, value: actualDays, to: Date()) ?? Date(),
                    prescribedEndDate: Calendar.current.date(byAdding: .day, value: durationDays, to: Date()),
                    recurrence: recurrenceString(for: freqPerDay),
                    prescribedQuantity: item.totalQuantity,
                    purchasedQuantity: purchased,
                    isActive: true,
                    notificationIds: [],
                    createdAt: Date()
                )

                try await database.createReminder(reminder)

                // Schedule local notifications
                var updatedReminder = reminder
                let notifIds = try await scheduleNotifications(for: reminder)
                updatedReminder.notificationIds = notifIds
                try await database.updateReminder(updatedReminder)

                createdReminders.append(updatedReminder)
            }
        }

        return createdReminders
    }

    // MARK: - Schedule Appointment Reminder

    /// 24-hour + 1-hour reminders before an appointment
    func createAppointmentReminders(
        patientId: UUID,
        appointment: HMSAppointment,
        doctorName: String
    ) async throws {
        // 24-hour reminder
        let reminder24h = HMSReminder(
            id: UUID(),
            patientId: patientId,
            prescriptionItemId: nil,
            type: .appointment,
            title: "Appointment with \(doctorName) tomorrow",
            timeOfDay: appointment.timeSlot,
            startDate: Calendar.current.date(byAdding: .day, value: -1, to: appointment.scheduledDate) ?? appointment.scheduledDate,
            endDate: appointment.scheduledDate,
            prescribedEndDate: nil,
            recurrence: "once",
            prescribedQuantity: nil,
            purchasedQuantity: 0,
            isActive: true,
            notificationIds: [],
            createdAt: Date()
        )

        try await database.createReminder(reminder24h)
        let ids24 = try await scheduleOneTimeNotification(
            title: "Appointment Tomorrow",
            body: "You have an appointment with \(doctorName) at \(appointment.timeSlot)",
            date: reminder24h.startDate
        )

        // 1-hour reminder
        let reminder1h = HMSReminder(
            id: UUID(),
            patientId: patientId,
            prescriptionItemId: nil,
            type: .appointment,
            title: "Appointment with \(doctorName) in 1 hour",
            timeOfDay: appointment.timeSlot,
            startDate: Calendar.current.date(byAdding: .hour, value: -1, to: appointment.scheduledDate) ?? appointment.scheduledDate,
            endDate: appointment.scheduledDate,
            prescribedEndDate: nil,
            recurrence: "once",
            prescribedQuantity: nil,
            purchasedQuantity: 0,
            isActive: true,
            notificationIds: ids24,
            createdAt: Date()
        )

        try await database.createReminder(reminder1h)
    }

    // MARK: - Follow-Up Reminder

    /// Create escalating reminders for booking a follow-up
    func createFollowUpReminder(
        patientId: UUID,
        appointmentId: UUID,
        doctorName: String,
        initialDelayDays: Int = 1
    ) async throws {
        let reminder = HMSReminder(
            id: UUID(),
            patientId: patientId,
            prescriptionItemId: nil,
            type: .followUp,
            title: "Book follow-up with \(doctorName)",
            timeOfDay: "10:00",
            startDate: Calendar.current.date(byAdding: .day, value: initialDelayDays, to: Date()) ?? Date(),
            endDate: Calendar.current.date(byAdding: .day, value: initialDelayDays + 7, to: Date()) ?? Date(),
            prescribedEndDate: nil,
            recurrence: "daily",
            prescribedQuantity: nil,
            purchasedQuantity: 0,
            isActive: true,
            notificationIds: [],
            createdAt: Date()
        )

        try await database.createReminder(reminder)
        _ = try await scheduleNotifications(for: reminder)
    }

    // MARK: - Send Follow-Up Reminder (Doctor-triggered)

    /// Doctor sends an immediate follow-up reminder to a patient.
    /// This is a one-shot notification now + a persistence entry.
    func scheduleFollowUpReminder(
        patientId: UUID,
        appointmentId: UUID,
        title: String,
        body: String
    ) async {
        // Schedule immediate local notification
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.categoryIdentifier = "FOLLOW_UP_REMINDER"

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(
            identifier: "followup-\(appointmentId.uuidString)",
            content: content,
            trigger: trigger
        )

        do {
            try await notificationCenter.add(request)
            Logger.reminder.info("Follow-up reminder sent for appointment \(appointmentId)")
        } catch {
            Logger.reminder.error("Failed to send follow-up reminder: \(error)")
        }
    }

    // MARK: - Adherence Tracking

    /// Mark a medication reminder as "Taken"
    func markAsTaken(reminderId: UUID, date: Date = Date()) {
        let record = MedicationAdherence(
            id: UUID(),
            reminderId: reminderId,
            scheduledDate: date,
            scheduledTime: "",
            takenAt: Date(),
            status: .taken
        )
        adherenceRecords.append(record)
    }

    /// Check for missed medications (called periodically)
    func checkMissedMedications() {
        let cutoff = Calendar.current.date(byAdding: .minute, value: -adherenceWindowMinutes, to: Date()) ?? Date()

        for i in adherenceRecords.indices {
            if adherenceRecords[i].status == .pending && adherenceRecords[i].scheduledDate < cutoff {
                adherenceRecords[i].status = .missed
            }
        }
    }

    /// Weekly adherence percentage for a specific reminder
    func weeklyAdherencePercentage(for reminderId: UUID) -> Double {
        let weekAgo = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        let records = adherenceRecords.filter { record in
            record.reminderId == reminderId && record.scheduledDate >= weekAgo
        }

        guard !records.isEmpty else { return 0 }
        let taken = records.filter { $0.status == .taken }.count
        return Double(taken) / Double(records.count) * 100
    }

    /// Overall adherence (all medications)
    func overallAdherencePercentage() -> Double {
        guard !adherenceRecords.isEmpty else { return 0 }
        let taken = adherenceRecords.filter { $0.status == .taken }.count
        return Double(taken) / Double(adherenceRecords.count) * 100
    }

    // MARK: - Cancel Reminders

    func cancelReminder(id: UUID) async throws {
        // Remove scheduled notifications
        let reminders = try await database.fetchReminders(patientId: UUID()) // Would need patient ID
        if let reminder = reminders.first(where: { $0.id == id }) {
            notificationCenter.removePendingNotificationRequests(withIdentifiers: reminder.notificationIds)
        }

        try await database.deactivateReminder(id: id)
    }

    func cancelAllReminders(for patientId: UUID) async throws {
        notificationCenter.removeAllPendingNotificationRequests()
        let reminders = try await database.fetchReminders(patientId: patientId)
        for reminder in reminders {
            try await database.deactivateReminder(id: reminder.id)
        }
    }

    // MARK: - Private: Notification Scheduling

    private func scheduleNotifications(for reminder: HMSReminder) async throws -> [String] {
        var notificationIds: [String] = []

        let parts = reminder.timeOfDay.split(separator: ":").compactMap { Int($0) }
        guard parts.count >= 2 else { return [] }

        let hour = parts[0]
        let minute = parts[1]

        // Schedule daily notifications from startDate to endDate
        var currentDate = reminder.startDate
        while currentDate <= reminder.endDate {
            let notifId = UUID().uuidString

            let content = UNMutableNotificationContent()
            content.title = "Medication Reminder"
            content.body = reminder.title
            content.sound = .default
            content.categoryIdentifier = "MEDICATION_REMINDER"

            var dateComponents = Calendar.current.dateComponents([.year, .month, .day], from: currentDate)
            dateComponents.hour = hour
            dateComponents.minute = minute

            let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: false)

            let request = UNNotificationRequest(identifier: notifId, content: content, trigger: trigger)

            do {
                try await notificationCenter.add(request)
                notificationIds.append(notifId)
            } catch {
                Logger.reminder.error("Failed to schedule notification: \(error)")
            }

            currentDate = Calendar.current.date(byAdding: .day, value: 1, to: currentDate) ?? currentDate.addingTimeInterval(86400)
        }

        return notificationIds
    }

    private func scheduleOneTimeNotification(title: String, body: String, date: Date) async throws -> [String] {
        let notifId = UUID().uuidString

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)

        let request = UNNotificationRequest(identifier: notifId, content: content, trigger: trigger)
        try await notificationCenter.add(request)

        return [notifId]
    }

    // MARK: - Private: Helpers

    private func generateTimeSlots(frequencyPerDay: Int) -> [String] {
        switch frequencyPerDay {
        case 1: return ["08:00"]
        case 2: return ["08:00", "20:00"]
        case 3: return ["08:00", "14:00", "20:00"]
        case 4: return ["08:00", "12:00", "16:00", "20:00"]
        default: return ["08:00"]
        }
    }

    private func recurrenceString(for frequency: Int) -> String {
        switch frequency {
        case 1: return "daily"
        case 2: return "twice_daily"
        case 3: return "three_times_daily"
        case 4: return "four_times_daily"
        default: return "daily"
        }
    }
}
