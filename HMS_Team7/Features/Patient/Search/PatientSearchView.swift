//
//  PatientSearchView.swift
//  HMS
//
//  Hospital Management System — Universal Smart Search
//  Synonym-aware, fuzzy, scored search across all patient data.
//  Every result is tappable with navigation to its detail view.
//

import SwiftUI

struct PatientSearchView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var a11y: PatientAccessibilitySettings
    @EnvironmentObject var readAloudService: PatientReadAloudService

    @State private var searchText = ""
    @State private var selectedDoctor: HMSDoctor?
    @State private var selectedAppointment: HMSAppointment?
    @State private var showBooking = false
    @State private var showSettings = false

    @AppStorage("recentSearches") private var recentSearchesData: Data = Data()

    private let accentColor: Color = .blue

    private var trimmedQuery: String { searchText.trimmingCharacters(in: .whitespaces).lowercased() }

    private var screenTitle: String {
        a11y.copy("Search", plain: "Find Care")
    }

    private var searchPrompt: String {
        a11y.copy("Search symptoms, doctors, tests, actions...", plain: "Search problems, doctors, tests, or actions...")
    }

    private var searchReadAloudSummary: String {
        if trimmedQuery.isEmpty {
            return "Search tips. You can look for doctors, symptoms, lab tests, medicines, appointments, or settings."
        }

        if !hasResults {
            return "No results found for \(searchText). Try a symptom, doctor name, or department."
        }

        return "Search results are ready for \(searchText). \(scoredDoctors.count) doctors, \(scoredDepartments.count) departments, \(scoredAppointments.count) appointments, \(scoredLabTests.count) lab tests, and \(scoredMedOrders.count) medicine orders matched."
    }

    // MARK: - Synonym Dictionary

    /// Maps common lay terms → searchable keywords for smarter matching
    private let searchSynonyms: [String: [String]] = [
        // Symptoms → medical terms
        "heart racing": ["palpitations", "cardiology", "heart"],
        "chest pain": ["cardiology", "heart", "angina"],
        "headache": ["neurology", "migraine", "head"],
        "migraine": ["neurology", "headache"],
        "rash": ["dermatology", "skin", "allergy"],
        "acne": ["dermatology", "skin", "pimples"],
        "back pain": ["orthopedics", "spine", "joint"],
        "joint pain": ["orthopedics", "arthritis", "joint"],
        "broken bone": ["orthopedics", "fracture"],
        "fever": ["general", "temperature", "infection"],
        "cold": ["general", "flu", "fever"],
        "cough": ["general", "pulmonary", "lungs"],
        "stomach pain": ["gastro", "abdomen", "general"],
        "anxiety": ["neurology", "mental", "stress"],
        "dizziness": ["neurology", "vertigo", "ent"],
        "breathing": ["cardiology", "pulmonary", "asthma"],
        "child": ["pediatrics", "children"],
        "baby": ["pediatrics", "children", "infant"],
        "skin": ["dermatology", "rash", "allergy"],
        "eye": ["ophthalmology", "vision"],
        // Shortcuts
        "book": ["appointment", "booking", "schedule"],
        "schedule": ["appointment", "booking"],
        "test": ["lab", "blood", "report"],
        "report": ["lab", "test", "results"],
        "medicine": ["medication", "pills", "prescription"],
        "pills": ["medication", "medicine"],
        "prescription": ["medication", "rx"],
        "history": ["medical", "records", "past"],
    ]

    // MARK: - Expanded Search Terms

    /// Expands the user's query with synonyms for broader matching
    private var expandedTerms: [String] {
        let raw = trimmedQuery
        guard !raw.isEmpty else { return [] }

        var terms = raw.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
        terms.append(raw)  // full phrase

        // Resolve synonyms
        var expanded = Set(terms)
        for term in terms {
            if let synonyms = searchSynonyms[term] {
                synonyms.forEach { expanded.insert($0) }
            }
        }
        // Also check multi-word synonyms against full query
        for (key, values) in searchSynonyms {
            if raw.contains(key) {
                values.forEach { expanded.insert($0) }
            }
        }

        return Array(expanded)
    }

    /// Fuzzy matches: checks if any expanded term matches the target
    private func matchScore(_ target: String) -> Int {
        let t = target.lowercased()
        var score = 0
        for term in expandedTerms {
            if t == term { score += 5 }           // Exact
            else if t.contains(term) { score += 3 } // Contains
            else if term.count >= 3 && t.hasPrefix(term) { score += 2 } // Prefix
            else if t.count >= 3 && term.contains(t) { score += 1 }  // Reverse
        }
        return score
    }

    // MARK: - Scored Results

    private struct ScoredResult<T>: Identifiable {
        let id = UUID()
        let item: T
        let score: Int
    }

    private var scoredDoctors: [ScoredResult<HMSDoctor>] {
        guard !trimmedQuery.isEmpty else { return [] }
        return dataStore.doctors.compactMap { doctor in
            let nameScore = matchScore(doctor.name) * 2
            let desigScore = matchScore(doctor.designation)
            let tagScore = doctor.tags.map { matchScore($0) }.reduce(0, +)
            let deptName = dataStore.department(for: doctor.departmentId)?.name ?? ""
            let deptScore = matchScore(deptName)
            let total = nameScore + desigScore + tagScore + deptScore
            return total > 0 ? ScoredResult(item: doctor, score: total) : nil
        }.sorted { $0.score > $1.score }
    }

    private var scoredDepartments: [ScoredResult<Department>] {
        guard !trimmedQuery.isEmpty else { return [] }
        return dataStore.departments.compactMap { dept in
            let nameScore = matchScore(dept.name) * 2
            let descScore = matchScore(dept.description ?? "")
            let kwScore = dept.symptomKeywords.map { matchScore($0) }.reduce(0, +)
            let total = nameScore + descScore + kwScore
            return total > 0 ? ScoredResult(item: dept, score: total) : nil
        }.sorted { $0.score > $1.score }
    }

    private var scoredAppointments: [ScoredResult<HMSAppointment>] {
        guard !trimmedQuery.isEmpty else { return [] }
        return dataStore.appointments.compactMap { appt in
            let doctor = dataStore.doctor(for: appt.doctorId)
            let nameScore = matchScore(doctor?.name ?? "")
            let desigScore = matchScore(doctor?.designation ?? "")
            let statusScore = matchScore(appt.status.rawValue)
            let total = nameScore + desigScore + statusScore
            return total > 0 ? ScoredResult(item: appt, score: total) : nil
        }.sorted { $0.score > $1.score }
    }

    private var scoredLabTests: [ScoredResult<HMSLabTest>] {
        guard !trimmedQuery.isEmpty else { return [] }
        return dataStore.labTests.compactMap { test in
            let nameScore = matchScore(test.testName) * 2
            let statusScore = matchScore(test.status.rawValue)
            let total = nameScore + statusScore
            return total > 0 ? ScoredResult(item: test, score: total) : nil
        }.sorted { $0.score > $1.score }
    }

    private var scoredMedOrders: [ScoredResult<MedicationOrder>] {
        guard !trimmedQuery.isEmpty else { return [] }
        return dataStore.medicationOrders.compactMap { order in
            let score = matchScore(order.medicationName) * 2
            return score > 0 ? ScoredResult(item: order, score: score) : nil
        }.sorted { $0.score > $1.score }
    }

    // App section matching
    private struct AppSection: Identifiable {
        let id = UUID()
        let name: String
        let icon: String
        let color: Color
        let keywords: [String]
        let action: SearchAction
    }

    private enum SearchAction {
        case booking, settings
    }

    private var matchingAppSections: [AppSection] {
        guard !trimmedQuery.isEmpty else { return [] }
        let allSections: [AppSection] = [
            AppSection(name: "Book Appointment", icon: "calendar.badge.plus", color: .blue,
                       keywords: ["book", "appointment", "schedule", "visit", "booking"], action: .booking),
            AppSection(name: "Settings", icon: "gearshape.fill", color: .gray,
                       keywords: ["settings", "preferences", "account", "profile", "logout"], action: .settings),
        ]
        return allSections.filter { section in
            section.keywords.contains { matchScore($0) > 0 } ||
            matchScore(section.name) > 0
        }
    }

    private var hasResults: Bool {
        !scoredDoctors.isEmpty || !scoredDepartments.isEmpty ||
        !scoredAppointments.isEmpty || !scoredLabTests.isEmpty ||
        !scoredMedOrders.isEmpty || !matchingAppSections.isEmpty
    }

    // MARK: - Recent Searches

    private var recentSearches: [String] {
        (try? JSONDecoder().decode([String].self, from: recentSearchesData)) ?? []
    }

    private func saveSearch(_ term: String) {
        let trimmed = term.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        var recents = recentSearches
        recents.removeAll { $0.lowercased() == trimmed.lowercased() }
        recents.insert(trimmed, at: 0)
        if recents.count > 5 { recents = Array(recents.prefix(5)) }
        recentSearchesData = (try? JSONEncoder().encode(recents)) ?? Data()
    }

    private func clearRecentSearches() {
        recentSearchesData = (try? JSONEncoder().encode([String]())) ?? Data()
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if trimmedQuery.isEmpty {
                        quickActionsGrid
                        if !recentSearches.isEmpty {
                            recentSearchesSection
                        }
                    } else if !hasResults {
                        noResultsState
                    } else {
                        searchResults
                    }
                    Spacer(minLength: 40)
                }
                .padding(.top, 10)
            }
            .background {
                RadialGradient(colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)], center: .top, startRadius: 10, endRadius: 1000)
                    .ignoresSafeArea()
            }
            .navigationTitle(screenTitle)
            .searchable(text: $searchText, prompt: searchPrompt)
            .onSubmit(of: .search) { saveSearch(searchText) }
            .toolbar {
                if a11y.readAloudEnabled {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            readAloudService.toggle(searchReadAloudSummary)
                        } label: {
                            Image(systemName: readAloudService.isSpeaking ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        }
                        .patientTouchTarget()
                        .accessibilityLabel(readAloudService.isSpeaking ? "Stop reading search summary" : "Read search summary aloud")
                    }
                }
            }
            .sheet(item: $selectedDoctor) { doctor in
                DoctorProfileView(doctor: doctor)
            }
            .sheet(item: $selectedAppointment) { appointment in
                AppointmentDetailSheet(appointment: appointment)
            }
            .sheet(isPresented: $showBooking) {
                AppointmentBookingView()
            }
            .sheet(isPresented: $showSettings) {
                NavigationStack {
                    PatientSettingsView()
                }
            }
        }
    }

    // MARK: - Quick Actions Grid

    private var quickActionsGrid: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Quick Actions", icon: "bolt.fill")
                .padding(.horizontal, 20)

            LazyVGrid(columns: [
                GridItem(.flexible(), spacing: 12),
                GridItem(.flexible(), spacing: 12),
                GridItem(.flexible(), spacing: 12)
            ], spacing: 12) {
                quickActionCard(icon: "calendar.badge.plus", label: "Book\nAppointment", color: .blue) {
                    showBooking = true
                }
                quickActionCard(icon: "stethoscope", label: "Find\nDoctor", color: .teal) {
                    searchText = "doctor"
                }
                quickActionCard(icon: "testtube.2", label: "Lab\nTests", color: .purple) {
                    searchText = "lab test"
                }
                quickActionCard(icon: "pills.fill", label: "My\nMedications", color: .green) {
                    searchText = "medication"
                }
                quickActionCard(icon: "doc.text.fill", label: "Medical\nHistory", color: .orange) {
                    searchText = "history"
                }
                quickActionCard(icon: "gearshape.fill", label: "App\nSettings", color: .gray) {
                    showSettings = true
                }
            }
            .padding(.horizontal, 20)

            // Suggestion chips
            VStack(alignment: .leading, spacing: 8) {
                Text("Try searching")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 20)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(["Headache", "Chest pain", "Skin rash", "Fever", "Back pain", "Eye checkup"], id: \.self) { suggestion in
                            Button {
                                searchText = suggestion
                            } label: {
                                Text(suggestion)
                                    .font(.caption.bold())
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .foregroundStyle(accentColor)
                                    .background(Capsule().fill(accentColor.opacity(0.08)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }
            .animateOnAppear(delay: 0.1)
        }
        .animateOnAppear(delay: 0)
    }

    private func quickActionCard(icon: String, label: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(color.opacity(0.12))
                        .frame(width: 48, height: 48)
                    Image(systemName: icon)
                        .font(.title3)
                        .foregroundStyle(color.gradient)
                }
                Text(label)
                    .font(.caption.bold())
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .glassCard()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label.replacingOccurrences(of: "\n", with: " "))
        .accessibilityHint("Opens this quick action.")
    }

    // MARK: - Recent Searches

    private var recentSearchesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(title: "Recent", icon: "clock.fill")
                Spacer()
                Button("Clear") { clearRecentSearches() }
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                    .padding(.trailing, 20)
            }
            .padding(.horizontal, 20)

            ForEach(recentSearches, id: \.self) { term in
                Button {
                    searchText = term
                    saveSearch(term)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "clock")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(term)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "arrow.up.left")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Recent search: \(term)")
                .accessibilityHint("Runs this search again.")
            }
        }
        .animateOnAppear(delay: 0.15)
    }

    // MARK: - No Results

    private var noResultsState: some View {
        VStack(spacing: 16) {
            Spacer(minLength: 60)
            Image(systemName: "magnifyingglass")
                .font(.system(size: 48))
                .foregroundStyle(.tertiary)
            Text("No results for \"\(searchText)\"")
                .font(.headline)
                .foregroundStyle(.secondary)
            Text("Try a symptom, doctor name, or department")
                .font(.caption)
                .foregroundStyle(.tertiary)

            // Fallback suggestions
            HStack(spacing: 8) {
                ForEach(["Fever", "Cardiology", "Lab test"], id: \.self) { hint in
                    Button {
                        searchText = hint
                    } label: {
                        Text(hint)
                            .font(.caption.bold())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .foregroundStyle(accentColor)
                            .background(Capsule().fill(accentColor.opacity(0.1)))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 8)
            Spacer(minLength: 60)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("No results for \(searchText). Try a symptom, doctor name, or department.")
    }

    // MARK: - Search Results

    private var searchResults: some View {
        VStack(alignment: .leading, spacing: 20) {
            // App Sections
            if !matchingAppSections.isEmpty {
                resultSection(title: "Actions", icon: "bolt.fill") {
                    ForEach(matchingAppSections) { section in
                        Button {
                            switch section.action {
                            case .booking: showBooking = true
                            case .settings: showSettings = true
                            }
                        } label: {
                            resultRow(
                                icon: section.icon,
                                iconColor: section.color,
                                title: section.name,
                                subtitle: "Tap to open",
                                trailing: .chevron
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .animateOnAppear(delay: 0)
            }

            // Departments (show first if symptom-based)
            if !scoredDepartments.isEmpty {
                resultSection(title: "Departments", icon: "building.2.fill") {
                    ForEach(scoredDepartments.prefix(4)) { result in
                        let dept = result.item
                        Button {
                            showBooking = true
                        } label: {
                            resultRow(
                                icon: departmentIcon(dept),
                                iconColor: departmentColor(dept),
                                title: dept.name,
                                subtitle: dept.description ?? "\(dataStore.doctors.filter { $0.departmentId == dept.id && $0.isActive }.count) doctors",
                                trailing: .pill("Book", departmentColor(dept))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .animateOnAppear(delay: 0.03)
            }

            // Doctors
            if !scoredDoctors.isEmpty {
                resultSection(title: "Doctors", icon: "stethoscope") {
                    ForEach(scoredDoctors.prefix(5)) { result in
                        let doctor = result.item
                        Button {
                            saveSearch(searchText)
                            selectedDoctor = doctor
                        } label: {
                            HStack(spacing: 14) {
                                ProfileAvatarView(initials: doctor.initials, size: 44, color: .teal)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Dr. \(doctor.name)")
                                        .font(.subheadline.bold())
                                        .foregroundStyle(.primary)
                                    HStack(spacing: 4) {
                                        Text(doctor.designation)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        if let dept = dataStore.department(for: doctor.departmentId) {
                                            Text("·")
                                                .foregroundStyle(.tertiary)
                                            Text(dept.name)
                                                .font(.caption)
                                                .foregroundStyle(departmentColor(dept))
                                        }
                                    }
                                }
                                Spacer()
                                VStack(spacing: 2) {
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                    Text("Profile")
                                        .font(.system(size: 8))
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .padding(14)
                            .glassCard()
                            .padding(.horizontal, 20)
                        }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("Doctor \(doctor.fullName). \(doctor.designation). \(dataStore.department(for: doctor.departmentId)?.name ?? "Department").")
                        .accessibilityHint("Opens doctor profile.")
                    }
                }
                .animateOnAppear(delay: 0.06)
            }

            // Appointments
            if !scoredAppointments.isEmpty {
                resultSection(title: "Appointments", icon: "calendar.badge.clock") {
                    ForEach(scoredAppointments.prefix(5)) { result in
                        let appt = result.item
                        let doctor = dataStore.doctor(for: appt.doctorId)
                        Button {
                            saveSearch(searchText)
                            selectedAppointment = appt
                        } label: {
                            resultRow(
                                icon: "calendar",
                                iconColor: .blue,
                                title: "Dr. \(doctor?.name ?? "Unknown")",
                                subtitle: appt.scheduledDate.mediumDateString,
                                trailing: .pill(appt.status.rawValue.capitalized, statusColor(appt.status))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .animateOnAppear(delay: 0.09)
            }

            // Lab Tests
            if !scoredLabTests.isEmpty {
                resultSection(title: "Lab Tests", icon: "testtube.2") {
                    ForEach(scoredLabTests.prefix(5)) { result in
                        let test = result.item
                        resultRow(
                            icon: "testtube.2",
                            iconColor: .purple,
                            title: test.testName,
                            subtitle: test.scheduledDate.mediumDateString,
                            trailing: .pill(test.status.rawValue.replacingOccurrences(of: "_", with: " ").capitalized, .purple)
                        )
                    }
                }
                .animateOnAppear(delay: 0.12)
            }

            // Medications
            if !scoredMedOrders.isEmpty {
                resultSection(title: "Medications", icon: "pills.fill") {
                    ForEach(scoredMedOrders.prefix(5)) { result in
                        let order = result.item
                        resultRow(
                            icon: "pills.fill",
                            iconColor: .green,
                            title: order.medicationName,
                            subtitle: "Qty: \(order.quantityOrdered)",
                            trailing: .chevron
                        )
                    }
                }
                .animateOnAppear(delay: 0.15)
            }
        }
    }

    // MARK: - Reusable Components

    private enum TrailingStyle {
        case chevron
        case pill(String, Color)
    }

    @ViewBuilder
    private func resultSection(title: String, icon: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: title, icon: icon)
                .padding(.horizontal, 20)
            content()
        }
    }

    private func resultRow(icon: String, iconColor: Color, title: String, subtitle: String, trailing: TrailingStyle) -> some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(iconColor.opacity(0.15))
                    .frame(width: 44, height: 44)
                Image(systemName: icon)
                    .font(.body)
                    .foregroundStyle(iconColor.gradient)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.bold())
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            switch trailing {
            case .chevron:
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            case .pill(let text, let color):
                Text(text)
                    .font(.caption2.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .foregroundStyle(color)
                    .background(Capsule().fill(color.opacity(0.15)))
            }
        }
        .padding(14)
        .glassCard()
        .padding(.horizontal, 20)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(resultRowAccessibilityLabel(title: title, subtitle: subtitle, trailing: trailing))
        .accessibilityHint(resultRowAccessibilityHint(for: trailing))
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

    private func departmentColor(_ dept: Department) -> Color {
        let name = dept.name.lowercased()
        if name.contains("cardio") { return .red }
        if name.contains("ortho") { return .orange }
        if name.contains("neuro") { return .purple }
        if name.contains("derma") { return .pink }
        if name.contains("pedia") { return .teal }
        return .blue
    }

    private func statusColor(_ status: AppointmentStatus) -> Color {
        a11y.appointmentStatusColor(status)
    }

    private func resultRowAccessibilityLabel(title: String, subtitle: String, trailing: TrailingStyle) -> String {
        switch trailing {
        case .chevron:
            return "\(title). \(subtitle)."
        case .pill(let text, _):
            return "\(title). \(subtitle). \(text)."
        }
    }

    private func resultRowAccessibilityHint(for trailing: TrailingStyle) -> String {
        switch trailing {
        case .chevron:
            return "Opens details."
        case .pill:
            return "Opens this result."
        }
    }
}

#Preview {
    PatientSearchView()
        .environmentObject(HMSDataStore())
        .environmentObject(AuthService())
}
