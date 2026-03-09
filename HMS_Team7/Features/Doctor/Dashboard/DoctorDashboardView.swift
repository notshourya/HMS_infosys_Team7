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
    @State private var showProfile = false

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
                            DashboardStatPill(icon: "person.2.fill", label: "Patients Today", value: "\(dataStore.todayAppointments.count)", color: .teal)
                            DashboardStatPill(icon: "calendar.badge.clock", label: "Scheduled", value: "\(dataStore.upcomingAppointments.count)", color: .blue)
                            DashboardStatPill(icon: "checkmark.circle.fill", label: "Completed", value: "\(dataStore.appointments.filter { $0.status == .completed }.count)", color: .green)
                            DashboardStatPill(icon: "exclamationmark.triangle.fill", label: "Pending Review", value: "\(dataStore.appointments.filter { $0.status == .pending }.count)", color: .orange)
                        }
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.1)

                    // MARK: - Today's Schedule
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: "Today's Schedule", icon: "calendar")
                            .padding(.horizontal, 20)

                        if dataStore.todayAppointments.isEmpty {
                            EmptyStateView(
                                icon: "calendar.badge.checkmark",
                                title: "No Appointments Today",
                                message: "Your schedule is clear for today."
                            )
                        } else {
                            ForEach(Array(dataStore.todayAppointments.enumerated()), id: \.element.id) { index, appointment in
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
                                selectedTab = .appointments
                            }
                            quickAction(icon: "calendar.badge.clock", title: "My Schedule", color: .pink) {
                                selectedTab = .appointments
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
            .sheet(isPresented: $showProfile) {
                DoctorProfileSheet()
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
                if let reason = appointment.reasonText {
                    Text(reason)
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
        .accessibilityLabel("\(patient?.fullName ?? "Patient") at \(appointment.scheduledAt.timeString). Status: \(appointment.status.displayName)")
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
}

#Preview {
    DoctorDashboardView(selectedTab: .constant(.dashboard))
        .environmentObject(AuthService())
        .environmentObject(HMSDataStore())
}
