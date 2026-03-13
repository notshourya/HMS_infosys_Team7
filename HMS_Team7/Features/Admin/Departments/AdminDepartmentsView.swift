//
//  AdminDepartmentsView.swift
//  HMS
//
//  Hospital Management System — Admin Departments View
//

import SwiftUI

struct AdminDepartmentsView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService

    @State private var selectedType: DepartmentType = .medical
    @State private var showAddDepartment = false
    @State private var isSyncing = false
    @State private var alertMessage: String?

    private let accentColor: Color = .red

    private var isAlertPresented: Binding<Bool> {
        Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )
    }

    private var filteredDepartments: [Department] {
        dataStore.departments
            .filter { $0.departmentType == selectedType && $0.isActive }
            .sorted { $0.name < $1.name }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Picker("Department Type", selection: $selectedType) {
                    ForEach(DepartmentType.allCases, id: \.self) { type in
                        Text(type.displayName).tag(type)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 20)
                .padding(.top, 8)

                ScrollView {
                    VStack(spacing: 12) {
                        if filteredDepartments.isEmpty {
                            EmptyStateView(
                                icon: "building.2.crop.circle",
                                title: "No Departments",
                                message: "No active \(selectedType.displayName.lowercased()) departments found."
                            )
                            .padding(.horizontal, 20)
                            .padding(.top, 20)
                        } else {
                            ForEach(Array(filteredDepartments.enumerated()), id: \.element.id) { index, dept in
                                HStack(spacing: 14) {
                                    Image(systemName: dept.departmentType == .medical ? "cross.case.fill" : "person.3.fill")
                                        .font(.title3)
                                        .foregroundStyle(.purple.gradient)
                                        .frame(width: 36)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(dept.name)
                                            .font(.headline)
                                        if let desc = dept.description {
                                            Text(desc)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(2)
                                        }
                                    }

                                    Spacer()

                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(16)
                                .glassCard()
                                .padding(.horizontal, 20)
                                .animateOnAppear(delay: Double(index) * 0.05)
                            }
                        }

                        Spacer(minLength: 40)
                    }
                    .padding(.top, 10)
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
            .navigationTitle("Departments")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAddDepartment = true
                    } label: {
                        if isSyncing {
                            ProgressView()
                        } else {
                            Image(systemName: "plus")
                                .foregroundStyle(accentColor.gradient)
                        }
                    }
                    .disabled(isSyncing)
                }
            }
            .sheet(isPresented: $showAddDepartment) {
                AddDepartmentSheet(defaultType: selectedType) { draft in
                    Task { await createDepartment(from: draft) }
                }
            }
            .task {
                await refreshDepartmentsFromSupabase()
            }
            .alert("Departments", isPresented: isAlertPresented, actions: {
                Button("OK") { alertMessage = nil }
            }, message: {
                Text(alertMessage ?? "")
            })
        }
    }

    @MainActor
    private func createDepartment(from draft: DepartmentDraft) async {
        let now = Date()
        var department = Department(
            id: UUID(),
            name: draft.name.trimmingCharacters(in: .whitespacesAndNewlines),
            description: draft.description.nilIfTrimmedEmpty,
            departmentType: draft.departmentType,
            isActive: true,
            symptomKeywords: draft.symptomKeywords,
            createdAt: now,
            updatedAt: now
        )

        guard !department.name.isEmpty else {
            alertMessage = "Department name is required."
            return
        }

        if SupabaseConfig.isConfigured {
            guard let token = auth.currentAccessToken else {
                alertMessage = "No active admin session token. Please sign in again."
                return
            }
            isSyncing = true
            do {
                department = try await SupabaseAuthService.shared.createDepartment(accessToken: token, department: department)
            } catch {
                alertMessage = error.localizedDescription
                isSyncing = false
                return
            }
            isSyncing = false
        }

        if let index = dataStore.departments.firstIndex(where: { $0.id == department.id }) {
            dataStore.departments[index] = department
        } else {
            dataStore.departments.append(department)
        }
        selectedType = department.departmentType
    }

    @MainActor
    private func refreshDepartmentsFromSupabase() async {
        guard SupabaseConfig.isConfigured, let token = auth.currentAccessToken else { return }
        isSyncing = true
        defer { isSyncing = false }

        do {
            let remoteDepartments = try await SupabaseAuthService.shared.fetchDepartments(accessToken: token)
            if !remoteDepartments.isEmpty {
                dataStore.departments = remoteDepartments
            }
        } catch {
            // Keep existing local/mock data if remote fetch fails.
        }
    }
}

private struct DepartmentDraft {
    var name: String
    var description: String
    var departmentType: DepartmentType
    var symptomKeywords: [String]
}

private struct AddDepartmentSheet: View {
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var description = ""
    @State private var keywords = ""
    @State private var departmentType: DepartmentType

    private let onSave: (DepartmentDraft) -> Void
    private let accentColor: Color = .red

    init(defaultType: DepartmentType, onSave: @escaping (DepartmentDraft) -> Void) {
        _departmentType = State(initialValue: defaultType)
        self.onSave = onSave
    }

    private var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    VStack(spacing: 16) {
                        FloatingTextField(icon: "building.2.fill", placeholder: "Department Name", text: $name, accentColor: accentColor)
                        FloatingTextField(icon: "text.alignleft", placeholder: "Description", text: $description, accentColor: accentColor)
                        FloatingTextField(icon: "tag.fill", placeholder: "Keywords (comma separated)", text: $keywords, accentColor: accentColor)

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Department Type")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Picker("Type", selection: $departmentType) {
                                ForEach(DepartmentType.allCases, id: \.self) { type in
                                    Text(type.displayName).tag(type)
                                }
                            }
                            .pickerStyle(.segmented)
                        }
                    }
                    .padding(20)
                    .glassCard()
                    .padding(.horizontal, 20)

                    Button {
                        let parsedKeywords = keywords
                            .split(separator: ",")
                            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                            .filter { !$0.isEmpty }
                        onSave(
                            DepartmentDraft(
                                name: name,
                                description: description,
                                departmentType: departmentType,
                                symptomKeywords: Array(Set(parsedKeywords)).sorted()
                            )
                        )
                        dismiss()
                    } label: {
                        HStack {
                            Image(systemName: "plus.circle.fill")
                            Text("Create Department")
                                .font(.headline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glassProminent)
                    .tint(Color.red.gradient)
                    .padding(.horizontal, 20)
                    .disabled(!isValid)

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
            .navigationTitle("Add Department")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

private extension String {
    var nilIfTrimmedEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

#Preview {
    AdminDepartmentsView()
        .environmentObject(HMSDataStore())
        .environmentObject(AuthService())
}
