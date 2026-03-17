//
//  NotificationService.swift
//  HMS
//
//  Hospital Management System — In-App Notification Service
//
//  Fetches from `in_app_notifications` Supabase table for the current user.
//  Provides unread count, mark-single-read, and mark-all-read.
//

import Foundation
import Combine
import UserNotifications
#if canImport(UIKit)
import UIKit
#endif

@MainActor
class NotificationService: ObservableObject {
    private enum LocalNotificationStore {
        static let mirroredIDsKey = "mirrored_in_app_notification_ids"
    }

    @Published var notifications: [InAppNotification] = []
    @Published var isLoading = false

    var unreadCount: Int { notifications.filter { !$0.isRead }.count }

    private let notificationCenter = UNUserNotificationCenter.current()
    private let userDefaults = UserDefaults.standard

    // MARK: - Load

    func load(userId: UUID, accessToken: String) async {
        guard let baseURL = SupabaseConfig.url else { return }
        isLoading = true
        defer { isLoading = false }

        var comps = URLComponents(
            url: baseURL
                .appendingPathComponent("rest")
                .appendingPathComponent("v1")
                .appendingPathComponent("in_app_notifications"),
            resolvingAgainstBaseURL: false
        )
        comps?.queryItems = [
            URLQueryItem(name: "user_id", value: "eq.\(userId.uuidString.lowercased())"),
            URLQueryItem(name: "order",   value: "created_at.desc"),
            URLQueryItem(name: "limit",   value: "50")
        ]
        guard let url = comps?.url else { return }

        var req = URLRequest(url: url)
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json",      forHTTPHeaderField: "Accept")

        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            let decoded = try notifDecoder().decode([InAppNotification].self, from: data)
            notifications = decoded
            await mirrorUnreadNotificationsToSystem(from: decoded)
            await updateBadgeCount()
        } catch {
            // Keep stale data on failure
        }
    }

    // MARK: - Mark Single Read

    func markRead(_ id: UUID, accessToken: String) async {
        guard let baseURL = SupabaseConfig.url else { return }

        var comps = URLComponents(
            url: baseURL
                .appendingPathComponent("rest")
                .appendingPathComponent("v1")
                .appendingPathComponent("in_app_notifications"),
            resolvingAgainstBaseURL: false
        )
        comps?.queryItems = [
            URLQueryItem(name: "id", value: "eq.\(id.uuidString.lowercased())")
        ]
        guard let url = comps?.url else { return }

        var req = URLRequest(url: url)
        req.httpMethod = "PATCH"
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json",      forHTTPHeaderField: "Content-Type")
        req.setValue("application/json",      forHTTPHeaderField: "Accept")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["is_read": true])

        do {
            let (_, response) = try await URLSession.shared.data(for: req)
            if let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                // Optimistic local update
                if let idx = notifications.firstIndex(where: { $0.id == id }) {
                    notifications[idx].isRead = true
                }
                notificationCenter.removePendingNotificationRequests(withIdentifiers: [localNotificationIdentifier(for: id)])
                notificationCenter.removeDeliveredNotifications(withIdentifiers: [localNotificationIdentifier(for: id)])
                await updateBadgeCount()
            }
        } catch { }
    }

    // MARK: - Mark All Read

    func markAllRead(userId: UUID, accessToken: String) async {
        guard let baseURL = SupabaseConfig.url else { return }

        var comps = URLComponents(
            url: baseURL
                .appendingPathComponent("rest")
                .appendingPathComponent("v1")
                .appendingPathComponent("in_app_notifications"),
            resolvingAgainstBaseURL: false
        )
        comps?.queryItems = [
            URLQueryItem(name: "user_id", value: "eq.\(userId.uuidString.lowercased())"),
            URLQueryItem(name: "is_read", value: "eq.false")
        ]
        guard let url = comps?.url else { return }

        var req = URLRequest(url: url)
        req.httpMethod = "PATCH"
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json",      forHTTPHeaderField: "Content-Type")
        req.setValue("application/json",      forHTTPHeaderField: "Accept")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["is_read": true])

        do {
            let (_, response) = try await URLSession.shared.data(for: req)
            if let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                // Mark all locally
                for idx in notifications.indices {
                    notifications[idx].isRead = true
                }
                let ids = notifications.map { localNotificationIdentifier(for: $0.id) }
                notificationCenter.removePendingNotificationRequests(withIdentifiers: ids)
                notificationCenter.removeDeliveredNotifications(withIdentifiers: ids)
                await updateBadgeCount()
            }
        } catch { }
    }

    // MARK: - Local Notification Mirroring

    private func mirrorUnreadNotificationsToSystem(from fetchedNotifications: [InAppNotification]) async {
        guard await ensureAuthorizationIfNeeded() else { return }

        var mirroredIDs = mirroredNotificationIDs()
        for notification in fetchedNotifications where !notification.isRead {
            guard !mirroredIDs.contains(notification.id.uuidString.lowercased()) else { continue }

            let content = UNMutableNotificationContent()
            content.title = notification.title
            content.body = notification.body
            content.sound = .default
            content.badge = NSNumber(value: fetchedNotifications.filter { !$0.isRead }.count)
            content.userInfo = [
                "in_app_notification_id": notification.id.uuidString.lowercased(),
                "notification_type": notification.type.rawValue
            ]

            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
            let request = UNNotificationRequest(
                identifier: localNotificationIdentifier(for: notification.id),
                content: content,
                trigger: trigger
            )

            do {
                try await notificationCenter.add(request)
                mirroredIDs.insert(notification.id.uuidString.lowercased())
            } catch {
                continue
            }
        }

        saveMirroredNotificationIDs(mirroredIDs)
    }

    private func ensureAuthorizationIfNeeded() async -> Bool {
        let settings = await notificationCenter.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .notDetermined:
            do {
                return try await notificationCenter.requestAuthorization(options: [.alert, .sound, .badge])
            } catch {
                return false
            }
        case .denied:
            return false
        @unknown default:
            return false
        }
    }

    private func updateBadgeCount() async {
        let unread = notifications.filter { !$0.isRead }.count
        if #available(iOS 16.0, *) {
            try? await notificationCenter.setBadgeCount(unread)
        } else {
            await MainActor.run {
                #if canImport(UIKit)
                UIApplication.shared.applicationIconBadgeNumber = unread
                #endif
            }
        }
    }

    private func mirroredNotificationIDs() -> Set<String> {
        Set(userDefaults.stringArray(forKey: LocalNotificationStore.mirroredIDsKey) ?? [])
    }

    private func saveMirroredNotificationIDs(_ ids: Set<String>) {
        userDefaults.set(Array(ids), forKey: LocalNotificationStore.mirroredIDsKey)
    }

    private func localNotificationIdentifier(for id: UUID) -> String {
        "in-app-notification-\(id.uuidString.lowercased())"
    }
}

// MARK: - Decoder

private func notifDecoder() -> JSONDecoder {
    let d = JSONDecoder()
    let fmt = ISO8601DateFormatter()
    fmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let fmtNoFrac = ISO8601DateFormatter()
    fmtNoFrac.formatOptions = [.withInternetDateTime]
    d.dateDecodingStrategy = .custom { decoder in
        let s = try decoder.singleValueContainer().decode(String.self)
        if let date = fmt.date(from: s) { return date }
        if let date = fmtNoFrac.date(from: s) { return date }
        throw DecodingError.dataCorruptedError(
            in: try decoder.singleValueContainer(),
            debugDescription: "Cannot parse date: \(s)"
        )
    }
    return d
}
