//
//  NotificationBellView.swift
//  HMS
//
//  Hospital Management System — In-App Notification Bell + List Sheet
//

import SwiftUI

// MARK: - Bell Button (place in toolbar)

struct NotificationBellButton: View {
    @EnvironmentObject var notifService: NotificationService
    @EnvironmentObject var auth: AuthService

    @State private var showSheet = false

    var accentColor: Color = .blue

    var body: some View {
        Button {
            showSheet = true
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: notifService.unreadCount > 0 ? "bell.badge.fill" : "bell.fill")
                    .font(.body)
                    .foregroundStyle(accentColor.gradient)
                    .accessibilityHidden(true)

                if notifService.unreadCount > 0 {
                    Text(notifService.unreadCount > 99 ? "99+" : "\(notifService.unreadCount)")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.red))
                        .offset(x: 10, y: -8)
                        .accessibilityHidden(true)
                }
            }
        }
        .accessibilityLabel(notifService.unreadCount > 0
            ? "\(notifService.unreadCount) unread notifications"
            : "Notifications")
        .sheet(isPresented: $showSheet) {
            NotificationListSheet()
                .environmentObject(notifService)
                .environmentObject(auth)
        }
    }
}

// MARK: - Notification List Sheet

struct NotificationListSheet: View {
    @EnvironmentObject var notifService: NotificationService
    @EnvironmentObject var auth: AuthService
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if notifService.isLoading && notifService.notifications.isEmpty {
                    ProgressView("Loading notifications…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if notifService.notifications.isEmpty {
                    ContentUnavailableView(
                        "No Notifications",
                        systemImage: "bell.slash.fill",
                        description: Text("You're all caught up.")
                    )
                } else {
                    notificationList
                }
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Notifications")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if notifService.unreadCount > 0 {
                        Button("Mark All Read") {
                            guard let userId = auth.currentUserId,
                                  let token = auth.currentAccessToken else { return }
                            Task { await notifService.markAllRead(userId: userId, accessToken: token) }
                        }
                        .font(.subheadline)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    // MARK: - List

    private var notificationList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                let unread = notifService.notifications.filter { !$0.isRead }
                let read   = notifService.notifications.filter { $0.isRead }

                if !unread.isEmpty {
                    sectionHeader("New")
                    ForEach(unread) { notif in
                        notifRow(notif)
                        Divider().padding(.leading, 60)
                    }
                }

                if !read.isEmpty {
                    sectionHeader("Earlier")
                    ForEach(read) { notif in
                        notifRow(notif)
                        Divider().padding(.leading, 60)
                    }
                }
            }
            .glassCard()
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
    }

    @ViewBuilder
    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.footnote.bold())
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 4)
    }

    @ViewBuilder
    private func notifRow(_ notif: InAppNotification) -> some View {
        Button {
            guard let token = auth.currentAccessToken, !notif.isRead else { return }
            Task { await notifService.markRead(notif.id, accessToken: token) }
        } label: {
            HStack(alignment: .top, spacing: 14) {
                // Icon circle
                ZStack {
                    Circle()
                        .fill(notif.type.color.opacity(notif.isRead ? 0.08 : 0.16))
                        .frame(width: 40, height: 40)
                    Image(systemName: notif.type.icon)
                        .font(.body)
                        .foregroundStyle(notif.type.color.gradient)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(notif.title)
                            .font(.subheadline.bold())
                            .foregroundStyle(notif.isRead ? .secondary : .primary)
                            .lineLimit(1)
                        Spacer()
                        Text(notif.createdAt.relativeString)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    Text(notif.body)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }

                // Unread dot
                if !notif.isRead {
                    Circle()
                        .fill(Color.blue)
                        .frame(width: 8, height: 8)
                        .padding(.top, 4)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(notif.title). \(notif.body). \(notif.isRead ? "" : "Unread.")")
    }
}

// MARK: - Date Helper

private extension Date {
    var relativeString: String {
        let secs = Date().timeIntervalSince(self)
        switch secs {
        case ..<60:          return "now"
        case ..<3600:        return "\(Int(secs / 60))m ago"
        case ..<86400:       return "\(Int(secs / 3600))h ago"
        case ..<604800:      return "\(Int(secs / 86400))d ago"
        default:
            let f = DateFormatter()
            f.dateStyle = .short
            return f.string(from: self)
        }
    }
}
