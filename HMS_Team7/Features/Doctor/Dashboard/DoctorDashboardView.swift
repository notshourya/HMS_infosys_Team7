//
//  DoctorDashboardView.swift
//  HMS
//
//  Hospital Management System — Doctor Dashboard
//

import SwiftUI

struct DoctorDashboardView: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var dataStore: HMSDataStore
    @Binding var selectedTab: DoctorContentView.DoctorTab

    private let accentColor: Color = .teal
    @EnvironmentObject var notifService: NotificationService
    @State private var showProfile = false
    @State private var loadErrorMessage: String?

    private var doctorAppointments: [HMSAppointment] {
        guard let doctorId = auth.currentUserId else { return [] }
        return dataStore.appointmentsForDoctor(doctorId)
    }

    private var todayAppointments: [HMSAppointment] {
        doctorAppointments
            .filter { Calendar.current.isDateInToday($0.scheduledAt) }
            .sorted { $0.scheduledAt < $1.scheduledAt }
    }

    private var upcomingAppointments: [HMSAppointment] {
        doctorAppointments
            .filter {
                $0.scheduledDate > Date()
                    && [.confirmed, .inProgress, .followUpPending, .rescheduled].contains($0.status)
            }
            .sorted { $0.scheduledDate < $1.scheduledDate }
    }

    private var completedCount: Int {
        doctorAppointments.filter { $0.status == .completed }.count
    }

    private var followUpCount: Int {
        doctorAppointments.filter { $0.status == .followUpPending }.count
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    // MARK: - Greeting
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Good \(greetingPeriod),")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        Text("Dr. \(auth.currentUserName)")
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
                    .animateOnAppear(delay: 0)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Good \(greetingPeriod), Dr. \(auth.currentUserName)")

                    // MARK: - Stats Row
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            DashboardStatPill(icon: "person.2.fill", label: "Patients Today", value: "\(todayAppointments.count)", color: .teal)
                            DashboardStatPill(icon: "calendar.badge.clock", label: "Scheduled", value: "\(upcomingAppointments.count)", color: .blue)
                            DashboardStatPill(icon: "checkmark.circle.fill", label: "Completed", value: "\(completedCount)", color: .green)
                            DashboardStatPill(icon: "arrow.uturn.backward.circle.fill", label: "Follow-Ups", value: "\(followUpCount)", color: .orange)
                        }
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.1)

                    // MARK: - Today's Schedule
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: "Today's Schedule", icon: "calendar")
                            .padding(.horizontal, 20)

                        if let loadErrorMessage {
                            Text(loadErrorMessage)
                                .font(.footnote)
                                .foregroundStyle(.red)
                                .padding(.horizontal, 20)
                        }

                        if dataStore.isSyncingAppointments && todayAppointments.isEmpty {
                            ProgressView("Loading today's appointments...")
                                .padding(.horizontal, 20)
                        } else if todayAppointments.isEmpty {
                            EmptyStateView(
                                icon: "calendar.badge.checkmark",
                                title: "No Appointments Today",
                                message: "Your schedule is clear for today."
                            )
                        } else {
                            ForEach(Array(todayAppointments.enumerated()), id: \.element.id) { index, appointment in
                                doctorAppointmentCard(appointment)
                                    .padding(.horizontal, 20)
                                    .animateOnAppear(delay: 0.15 + Double(index) * 0.06)
                            }
                        }
                    }
                    .animateOnAppear(delay: 0.2)

                    // MARK: - Quick Actions
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: "Quick Actions", icon: "bolt.fill")
                            .padding(.horizontal, 20)

                        LazyVGrid(columns: [
                            GridItem(.flexible(), spacing: 12),
                            GridItem(.flexible(), spacing: 12)
                        ], spacing: 12) {
                            quickAction(icon: "doc.text.fill", title: "Write Prescription", color: .teal) {
                                selectedTab = .patients
                            }
                            quickAction(icon: "testtube.2", title: "Order Lab Test", color: .purple) {
                                selectedTab = .schedule
                            }
                            quickAction(icon: "calendar.badge.clock", title: "My Schedule", color: .pink) {
                                selectedTab = .schedule
                            }
                            quickAction(icon: "person.crop.rectangle.fill", title: "Patient Records", color: .blue) {
                                selectedTab = .patients
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.3)

                    Spacer(minLength: 40)
                }
            }
            .background {
                RadialGradient(
                    colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                    center: .top,
                    startRadius: 10,
                    endRadius: 1000
                )
                .ignoresSafeArea()
            }
            .navigationTitle("Dashboard")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 14) {
                        NotificationBellButton(accentColor: accentColor)
                        Button {
                            showProfile = true
                        } label: {
                            ProfileAvatarView(
                                initials: String(auth.currentUserName.prefix(2)).uppercased(),
                                size: 32,
                                color: accentColor
                            )
                        }
                        .accessibilityLabel("Profile")
                    }
                }
            }
            .task(id: auth.currentUserId, priority: .background) {
                guard let userId = auth.currentUserId,
                      let token = auth.currentAccessToken else { return }
                await notifService.load(userId: userId, accessToken: token)
            }
            .sheet(isPresented: $showProfile) {
                DoctorProfileSheet()
            }
            .task(id: auth.currentUserId) {
                await refreshLoop()
            }
        }
    }

    @ViewBuilder
    private func doctorAppointmentCard(_ appointment: HMSAppointment) -> some View {
        let patient = dataStore.patient(for: appointment.patientId)

        HStack(spacing: 14) {
            ProfileAvatarView(
                initials: patient?.initials ?? "?",
                size: 48,
                color: .blue
            )

            VStack(alignment: .leading, spacing: 4) {
                Text(patient?.fullName ?? "Patient")
                    .font(.headline)
                Text(appointment.scheduledAt.timeString)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let consultationType = consultationType(for: appointment) {
                    Text("Consultation: \(consultationType)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer()

            VStack(spacing: 4) {
                Image(systemName: appointment.status.icon)
                    .foregroundStyle(accentColor.gradient)
                Text(appointment.status.displayName)
                    .font(.caption2.bold())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .glassCard()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(patient?.fullName ?? "Patient") at \(appointment.scheduledAt.timeString)\(consultationType(for: appointment).map { ", consultation type: \($0)" } ?? ""). Status: \(appointment.status.displayName)")
    }

    @ViewBuilder
    private func quickAction(icon: String, title: String, color: Color, action: @escaping () -> Void = {}) -> some View {
        Button {
            HapticService.selection()
            action()
        } label: {
            VStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(color.gradient)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.caption.bold())
                    .foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            .glassCard()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isButton)
    }

    private var greetingPeriod: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 0..<12: return "Morning"
        case 12..<17: return "Afternoon"
        default: return "Evening"
        }
    }

    private func consultationType(for appointment: HMSAppointment) -> String? {
        let trimmed = appointment.reasonText?.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed?.isEmpty == false ? trimmed : nil
    }

    private func refreshLoop() async {
        while !Task.isCancelled {
            await refreshAppointments()
            try? await Task.sleep(for: .seconds(20))
        }
    }

    private func refreshAppointments() async {
        guard let accessToken = auth.currentAccessToken,
              let doctorId = auth.currentUserId else {
            loadErrorMessage = "Sign in again to load appointments."
            return
        }

        do {
            try await dataStore.refreshDoctorAppointmentsData(
                accessToken: accessToken,
                doctorId: doctorId
            )
            loadErrorMessage = nil
        } catch {
            loadErrorMessage = error.localizedDescription
        }
    }
}

#Preview {
    DoctorDashboardView(selectedTab: .constant(.dashboard))
        .environmentObject(AuthService())
        .environmentObject(HMSDataStore())
        .environmentObject(NotificationService())
}
