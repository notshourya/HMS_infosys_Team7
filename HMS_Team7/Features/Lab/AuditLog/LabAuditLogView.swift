//
//  LabAuditLogView.swift
//  HMS_Team7
//
//  Audit log for lab result events.
//  Lab staff: sees their own upload events + key_deleted events.
//  Admin: sees all events across all patients.
//

import SwiftUI

struct LabAuditLogView: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var dataStore: HMSDataStore

    @State private var entries: [LabResultAuditEntry] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var selectedFilter: EventFilter = .all

    enum EventFilter: String, CaseIterable {
        case all       = "All"
        case uploads   = "Uploads"
        case views     = "Views"
        case keys      = "Keys"
        case access    = "Access"

        func matches(_ type: LabAuditEventType) -> Bool {
            switch self {
            case .all:     return true
            case .uploads: return type == .uploaded
            case .views:   return type == .patientViewed || type == .doctorViewed
            case .keys:    return type == .keyDeleted
            case .access:  return [.accessRequested, .accessApproved, .accessDenied].contains(type)
            }
        }
    }

    private var filteredEntries: [LabResultAuditEntry] {
        entries.filter { selectedFilter.matches($0.eventType) }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                RadialGradient(
                    colors: [Color.orange.opacity(0.10), Color(.systemGroupedBackground)],
                    center: .top, startRadius: 10, endRadius: 800
                )
                .ignoresSafeArea()

                VStack(spacing: 0) {
                    if isLoading {
                        Spacer()
                        ProgressView("Loading audit log…")
                        Spacer()
                    } else if entries.isEmpty && errorMessage == nil {
                        EmptyStateView(
                            icon: "list.bullet.clipboard",
                            title: "No Events",
                            message: "Audit events will appear here after results are uploaded."
                        )
                    } else {
                        ScrollView {
                            VStack(spacing: 16) {
                                // Stats header
                                statsHeader
                                    .padding(.horizontal, 20)
                                    .animateOnAppear(delay: 0)

                                // Filter chips
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 10) {
                                        ForEach(EventFilter.allCases, id: \.self) { filter in
                                            filterChip(filter)
                                        }
                                    }
                                    .padding(.horizontal, 20)
                                }
                                .animateOnAppear(delay: 0.05)

                                if let err = errorMessage {
                                    Text(err)
                                        .font(.caption).foregroundStyle(.red)
                                        .padding(.horizontal, 20)
                                }

                                if filteredEntries.isEmpty {
                                    Text("No events in this category.")
                                        .font(.subheadline).foregroundStyle(.secondary)
                                        .padding(.top, 30)
                                } else {
                                    LazyVStack(spacing: 10) {
                                        ForEach(Array(filteredEntries.enumerated()), id: \.element.id) { idx, entry in
                                            auditCard(entry)
                                                .animateOnAppear(delay: 0.08 + Double(idx) * 0.04)
                                        }
                                    }
                                    .padding(.horizontal, 20)
                                }

                                Spacer(minLength: 40)
                            }
                            .padding(.top, 10)
                        }
                    }
                }
            }
            .navigationTitle("Audit Log")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { Task { await loadEntries() } } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
            .task { await loadEntries() }
        }
    }

    // MARK: - Stats Header

    private var statsHeader: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                DashboardStatPill(icon: "icloud.and.arrow.up.fill", label: "Uploads",
                                  value: "\(entries.filter { $0.eventType == .uploaded }.count)", color: .purple)
                DashboardStatPill(icon: "eye.fill", label: "Views",
                                  value: "\(entries.filter { $0.eventType == .patientViewed || $0.eventType == .doctorViewed }.count)", color: .blue)
                DashboardStatPill(icon: "lock.slash.fill", label: "Keys Deleted",
                                  value: "\(entries.filter { $0.eventType == .keyDeleted }.count)", color: .red)
                DashboardStatPill(icon: "person.badge.key.fill", label: "Access",
                                  value: "\(entries.filter { [.accessRequested, .accessApproved, .accessDenied].contains($0.eventType) }.count)", color: .orange)
            }
        }
    }

    // MARK: - Filter Chip

    @ViewBuilder
    private func filterChip(_ filter: EventFilter) -> some View {
        Button {
            withAnimation(.spring(response: 0.3)) { selectedFilter = filter }
        } label: {
            Text(filter.rawValue)
                .font(.caption.bold())
                .padding(.horizontal, 14).padding(.vertical, 7)
                .foregroundStyle(selectedFilter == filter ? .white : .primary)
                .background {
                    if selectedFilter == filter {
                        Capsule().fill(Color.orange.gradient)
                    } else {
                        Capsule().fill(Color(.secondarySystemBackground))
                    }
                }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Audit Card

    @ViewBuilder
    private func auditCard(_ entry: LabResultAuditEntry) -> some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(entry.eventType.color.opacity(0.15))
                    .frame(width: 44, height: 44)
                Image(systemName: entry.eventType.icon)
                    .foregroundStyle(entry.eventType.color.gradient)
                    .font(.title3)
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(entry.eventType.displayName)
                    .font(.subheadline.bold())

                HStack(spacing: 6) {
                    if let meta = entry.metadata {
                        if let params = meta["parameters"] {
                            Label("\(params) params", systemImage: "list.number")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Text(entry.createdAt.relativeDateString)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            Spacer()

            // Key deleted badge
            if entry.eventType == .keyDeleted {
                Text("Lab access revoked")
                    .font(.caption2.bold())
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .foregroundStyle(.red)
                    .background(Capsule().fill(.red.opacity(0.12)))
            }
        }
        .padding(14)
        .glassCard()
    }

    // MARK: - Load

    private func loadEntries() async {
        guard let token = auth.currentAccessToken else { return }
        isLoading = true
        errorMessage = nil
        do {
            entries = try await LabResultService.shared.fetchAuditLog(accessToken: token)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

#Preview {
    LabAuditLogView()
        .environmentObject(AuthService())
        .environmentObject(HMSDataStore())
}
