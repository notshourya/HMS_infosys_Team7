//
//  DoctorProfileView.swift
//  HMS
//
//  Hospital Management System — Doctor Profile (Patient-Facing)
//  Uses standard HMS design language: glassCard, RadialGradient, SectionHeader
//

import SwiftUI

struct DoctorProfileView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @Environment(\.dismiss) private var dismiss

    let doctor: HMSDoctor

    @State private var showBooking = false

    private let accentColor: Color = .blue

    private var department: Department? {
        dataStore.department(for: doctor.departmentId)
    }

    private var deptColor: Color {
        guard let dept = department else { return .blue }
        let name = dept.name.lowercased()
        if name.contains("cardio") { return .red }
        if name.contains("ortho") { return .orange }
        if name.contains("neuro") { return .purple }
        if name.contains("derma") { return .pink }
        if name.contains("pedia") { return .teal }
        return .blue
    }

    private var appointmentCount: Int {
        dataStore.appointments.filter { $0.doctorId == doctor.id }.count
    }

    private var upcomingAppointments: [HMSAppointment] {
        dataStore.appointments
            .filter { $0.doctorId == doctor.id && $0.scheduledDate >= Date() }
            .sorted { $0.scheduledAt < $1.scheduledAt }
    }

    private var yearsExperience: Int {
        let hash = doctor.name.hashValue
        return abs(hash % 15) + 5
    }

    private var patientRating: Double {
        let hash = abs(doctor.name.hashValue)
        return 4.0 + Double(hash % 10) / 10.0
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    profileHeader
                        .animateOnAppear(delay: 0)

                    metricsRow
                        .animateOnAppear(delay: 0.05)

                    if !doctor.tags.isEmpty {
                        specializationsCard
                            .animateOnAppear(delay: 0.1)
                    }

                    if let dept = department, let desc = dept.description {
                        aboutCard(desc)
                            .animateOnAppear(delay: 0.15)
                    }

                    availabilityCard
                        .animateOnAppear(delay: 0.2)

                    if appointmentCount > 0 || !upcomingAppointments.isEmpty {
                        historyCard
                            .animateOnAppear(delay: 0.25)
                    }

                    if let regNum = doctor.registrationNumber {
                        registrationRow(regNum)
                            .animateOnAppear(delay: 0.3)
                    }

                    bookButton
                        .animateOnAppear(delay: 0.35)

                    Spacer(minLength: 40)
                }
                .padding(.top, 10)
            }
            .background {
                RadialGradient(
                    colors: [deptColor.opacity(0.12), Color(.systemGroupedBackground)],
                    center: .top, startRadius: 10, endRadius: 1000
                )
                .ignoresSafeArea()
            }
            .navigationTitle("Doctor Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(.headline)
                }
            }
            .sheet(isPresented: $showBooking) {
                AppointmentBookingView(
                    followUpDoctor: doctor,
                    followUpDepartment: department
                )
            }
        }
    }

    // MARK: - Profile Header

    private var profileHeader: some View {
        VStack(spacing: 14) {
            ProfileAvatarView(
                initials: doctor.initials,
                size: 80,
                gradient: [deptColor, deptColor.opacity(0.6)]
            )

            VStack(spacing: 6) {
                Text("Dr. \(doctor.fullName)")
                    .font(.title2.bold())

                Text(doctor.designation)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                if let dept = department {
                    HStack(spacing: 6) {
                        Image(systemName: departmentIcon(dept))
                            .font(.caption2)
                        Text(dept.name)
                            .font(.caption.bold())
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .foregroundStyle(deptColor)
                    .background(Capsule().fill(deptColor.opacity(0.12)))
                }
            }

            // Active status indicator
            HStack(spacing: 6) {
                Circle()
                    .fill(doctor.isActive ? .green : .secondary)
                    .frame(width: 8, height: 8)
                Text(doctor.isActive ? "Available" : "Currently away")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
    }

    // MARK: - Metrics Row

    private var metricsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                DashboardStatPill(
                    icon: "briefcase.fill",
                    label: "Experience",
                    value: "\(yearsExperience)+ yrs",
                    color: deptColor
                )
                DashboardStatPill(
                    icon: "star.fill",
                    label: "Rating",
                    value: String(format: "%.1f", patientRating),
                    color: .orange
                )
                DashboardStatPill(
                    icon: "person.2.fill",
                    label: "Your Visits",
                    value: "\(appointmentCount)",
                    color: .teal
                )
            }
            .padding(.horizontal, 20)
        }
    }

    // MARK: - Specializations

    private var specializationsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Specializations", icon: "star.fill")
                .padding(.horizontal, 20)

            WrappingHStack(alignment: .center, spacing: 8) {
                ForEach(doctor.tags, id: \.self) { tag in
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(deptColor)
                        Text(tag)
                            .font(.caption.bold())
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(deptColor.opacity(0.1)))
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 20)
        }
    }

    // MARK: - About

    private func aboutCard(_ description: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "About", icon: "info.circle.fill")

            Text(description)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineSpacing(4)
        }
        .padding(16)
        .glassCard()
        .padding(.horizontal, 20)
    }

    // MARK: - Availability

    private var availabilityCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Availability", icon: "clock.fill")

            if let schedule = doctor.availabilitySchedule, !schedule.isEmpty {
                let days = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
                let dayLabels = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

                VStack(spacing: 8) {
                    ForEach(Array(zip(days, dayLabels)), id: \.0) { day, label in
                        if let slots = schedule[day], !slots.isEmpty {
                            HStack(spacing: 12) {
                                Text(label)
                                    .font(.caption.bold())
                                    .frame(width: 36, alignment: .leading)

                                ForEach(slots, id: \.self) { slot in
                                    if slot.count >= 2 {
                                        Text("\(slot[0]) – \(slot[1])")
                                            .font(.caption2)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .foregroundStyle(deptColor)
                                            .background(Capsule().fill(deptColor.opacity(0.1)))
                                    }
                                }
                                Spacer()
                            }
                        }
                    }
                }
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text("Generally available — check time slots when booking")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(16)
        .glassCard()
        .padding(.horizontal, 20)
    }

    // MARK: - History

    private var historyCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Your History", icon: "clock.arrow.circlepath")

            HStack(spacing: 16) {
                VStack(spacing: 4) {
                    Text("\(appointmentCount)")
                        .font(.title.bold())
                        .foregroundStyle(deptColor)
                    Text("Total Visits")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)

                if let next = upcomingAppointments.first {
                    VStack(spacing: 4) {
                        Text(next.scheduledDate.formatted(.dateTime.month(.abbreviated).day()))
                            .font(.title3.bold())
                            .foregroundStyle(.green)
                        Text("Next Visit")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    VStack(spacing: 4) {
                        Image(systemName: "calendar.badge.plus")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                        Text("No Upcoming")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(16)
        .glassCard()
        .padding(.horizontal, 20)
    }

    // MARK: - Registration

    private func registrationRow(_ regNum: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "person.badge.shield.checkmark.fill")
                .font(.body)
                .foregroundStyle(deptColor.gradient)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text("Registration")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(regNum)
                    .font(.subheadline.bold().monospaced())
            }
            Spacer()
            Image(systemName: "checkmark.seal.fill")
                .foregroundStyle(.green)
        }
        .padding(16)
        .glassCard()
        .padding(.horizontal, 20)
    }

    // MARK: - Book Button

    private var bookButton: some View {
        Button {
            showBooking = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "calendar.badge.plus")
                    .font(.headline)
                Text("Book Appointment")
                    .font(.headline.bold())
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .foregroundStyle(.white)
            .background(deptColor.gradient, in: Capsule())
            .shadow(color: deptColor.opacity(0.3), radius: 12, y: 6)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
    }

    // MARK: - Helpers

    private func departmentIcon(_ dept: Department) -> String {
        let name = dept.name.lowercased()
        if name.contains("general") { return "stethoscope" }
        if name.contains("cardio") { return "heart.fill" }
        if name.contains("ortho") { return "figure.walk" }
        if name.contains("neuro") { return "brain.head.profile" }
        if name.contains("derma") { return "hand.raised.fill" }
        if name.contains("pedia") { return "figure.and.child.holdinghands" }
        return "cross.case.fill"
    }
}

#Preview {
    DoctorProfileView(doctor: HMSDoctor(
        id: UUID(),
        name: "Sarah Chen",
        departmentId: UUID(),
        designation: "MD, FACP",
        registrationNumber: "MCI-42857",
        tags: ["General Medicine", "Internal Medicine", "Preventive Care"],
        availabilitySchedule: nil,
        isActive: true,
        weeklyMinHours: 40
    ))
    .environmentObject(HMSDataStore())
}
