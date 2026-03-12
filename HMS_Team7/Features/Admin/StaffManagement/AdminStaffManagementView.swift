//
//  AdminStaffManagementView.swift
//  HMS
//
//  Hospital Management System — Admin Staff Management
//

import SwiftUI

struct AdminStaffManagementView: View {
    @EnvironmentObject var dataStore: HMSDataStore

    @State private var searchText = ""
    @State private var selectedDepartment: UUID?
    @State private var showAddStaff = false
    private let accentColor: Color = .red

    private var filteredDoctors: [HMSDoctor] {
        var list = dataStore.doctors
        if let dept = selectedDepartment {
            list = list.filter { $0.departmentId == dept }
        }
        if !searchText.isEmpty {
            list = list.filter { $0.name.localizedCaseInsensitiveContains(searchText) || $0.designation.localizedCaseInsensitiveContains(searchText) }
        }
        return list.sorted { $0.name < $1.name }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // Stats
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            DashboardStatPill(icon: "stethoscope", label: "Doctors", value: "\(dataStore.doctors.count)", color: .teal)
                            DashboardStatPill(icon: "building.2.fill", label: "Departments", value: "\(dataStore.departments.count)", color: .purple)
                        }
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0)

                    // Department filter
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            Button {
                                withAnimation(.spring(response: 0.3)) { selectedDepartment = nil }
                            } label: {
                                Text("All")
                                    .font(.caption.bold())
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .foregroundStyle(selectedDepartment == nil ? .white : .primary)
                                    .background {
                                        if selectedDepartment == nil {
                                            Capsule().glassEffect(.clear.tint(accentColor), in: .capsule)
                                        } else {
                                            Capsule().glassEffect(in: .capsule)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)

                            ForEach(dataStore.departments) { dept in
                                Button {
                                    withAnimation(.spring(response: 0.3)) { selectedDepartment = dept.id }
                                } label: {
                                    Text(dept.name)
                                        .font(.caption.bold())
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .foregroundStyle(selectedDepartment == dept.id ? .white : .primary)
                                        .background {
                                            if selectedDepartment == dept.id {
                                                Capsule().glassEffect(.clear.tint(accentColor), in: .capsule)
                                            } else {
                                                Capsule().glassEffect(in: .capsule)
                                            }
                                        }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.05)

                    // Staff List
                    if filteredDoctors.isEmpty {
                        EmptyStateView(
                            icon: "person.3.fill",
                            title: "No Staff Found",
                            message: "No staff members match the current filter."
                        )
                        .padding(.top, 20)
                    } else {
                        LazyVStack(spacing: 12) {
                            ForEach(Array(filteredDoctors.enumerated()), id: \.element.id) { index, doctor in
                                staffCard(doctor)
                                    .animateOnAppear(delay: 0.1 + Double(index) * 0.04)
                            }
                        }
                        .padding(.horizontal, 20)
                    }

                    Spacer(minLength: 40)
                }
                .padding(.top, 10)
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
            .navigationTitle("Staff Management")
            .searchable(text: $searchText, prompt: "Search staff")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAddStaff = true
                    } label: {
                        Image(systemName: "person.badge.plus")
                            .foregroundStyle(accentColor.gradient)
                    }
                }
            }
            .sheet(isPresented: $showAddStaff) {
                AddStaffSheet()
            }
        }
    }

    @ViewBuilder
    private func staffCard(_ doctor: HMSDoctor) -> some View {
        let dept = dataStore.department(for: doctor.departmentId)
        let appointmentCount = dataStore.appointmentsForDoctor(doctor.id).count

        HStack(spacing: 14) {
            ProfileAvatarView(initials: doctor.initials, size: 50, color: .teal)

            VStack(alignment: .leading, spacing: 4) {
                Text("Dr. \(doctor.name)")
                    .font(.headline)
                Text(doctor.designation)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let dept {
                    Text(dept.name)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 4) {
                Text("\(appointmentCount)")
                    .font(.headline.monospacedDigit())
                Text("appointments")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .glassCard()
    }
}

// MARK: - Add Staff Sheet

struct AddStaffSheet: View {
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var email = ""
    @State private var role: UserRole = .doctor
    @State private var designation = ""

    private let accentColor: Color = .red

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    VStack(spacing: 16) {
                        FloatingTextField(icon: "person.fill", placeholder: "Full Name", text: $name, accentColor: accentColor)
                        FloatingTextField(icon: "envelope.fill", placeholder: "Email", text: $email, accentColor: accentColor)
                        FloatingTextField(icon: "briefcase.fill", placeholder: "Designation / Specialty", text: $designation, accentColor: accentColor)

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Role")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Picker("Role", selection: $role) {
                                ForEach([UserRole.doctor, .nurse, .labStaff, .pharmacyStaff], id: \.self) { role in
                                    Text(role.displayName).tag(role)
                                }
                            }
                            .pickerStyle(.segmented)
                        }
                    }
                    .padding(20)
                    .glassCard()
                    .padding(.horizontal, 20)

                    Button {
                        dismiss()
                    } label: {
                        HStack {
                            Image(systemName: "person.badge.plus")
                            Text("Add Staff Member")
                                .font(.headline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glassProminent)
                    .tint(Color.red.gradient)
                    .padding(.horizontal, 20)
                    .disabled(name.isEmpty || email.isEmpty)

                    Spacer(minLength: 40)
                }
                .padding(.top, 10)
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
            .navigationTitle("Add Staff")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

#Preview {
    AdminStaffManagementView()
        .environmentObject(HMSDataStore())
}
