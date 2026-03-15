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

@MainActor
class NotificationService: ObservableObject {

    @Published var notifications: [InAppNotification] = []
    @Published var isLoading = false

    var unreadCount: Int { notifications.filter { !$0.isRead }.count }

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
            }
        } catch { }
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
