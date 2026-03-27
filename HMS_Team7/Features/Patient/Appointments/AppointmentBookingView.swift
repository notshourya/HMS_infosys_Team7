//
//  AppointmentBookingView.swift
//  HMS
//
//  Hospital Management System — Intelligent Appointment Booking
//
//  Two entry paths per Master Prompt Section 4.3:
//    A — Browse by Department → select doctor
//    B — Symptom-Based → system maps symptoms to departments → suggests doctors
//
//  Flow: Department/Symptom → Doctor selection (AirDrop-style cards) →
//        Calendar date → Time slot → Request Booking → Consent prompt
//

import SwiftUI
#if canImport(StripePaymentSheet)
import StripePaymentSheet
#endif

struct AppointmentBookingView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var consentService: ConsentService
    @EnvironmentObject var calendarService: CalendarService
    @Environment(\.dismiss) private var dismiss

    // MARK: - Follow-Up Mode (pre-filled from prescription)

    /// When non-nil, booking is a follow-up: skips method/dept/doctor steps
    var followUpDoctor: HMSDoctor? = nil
    var followUpDepartment: Department? = nil
    var followUpParentAppointmentId: UUID? = nil
    var followUpReasonText: String? = nil
    var isReschedule: Bool = false

    var prefillDoctor: HMSDoctor? = nil
    var prefillDepartment: Department? = nil
    var prefillDate: Date? = nil
    var prefillTimeSlot: String? = nil

    var isFollowUpMode: Bool { followUpDoctor != nil && !isReschedule }
    var isPrefilledMode: Bool { followUpDoctor != nil }

    // MARK: - Booking State

    @State private var currentStep: BookingStep = .chooseMethod
    @State private var bookingMethod: BookingMethod?

    // Symptom-based
    @State private var symptomText: String = ""
    @State private var matchedDepartments: [Department] = []
    @State private var isSearchingDepartments: Bool = false
    @State private var matchReasons: [UUID: [String]] = [:]  // dept.id → matched keywords
    @State private var searchDebounceTask: Task<Void, Never>?

    // Popular symptom chips
    private let popularSymptoms: [(label: String, icon: String)] = [
        ("Headache", "brain.head.profile"),
        ("Fever", "thermometer.medium"),
        ("Chest Pain", "heart.fill"),
        ("Back Pain", "figure.walk"),
        ("Skin Rash", "hand.raised.fill"),
        ("Dizziness", "tornado"),
        ("Cough", "lungs.fill"),
        ("Joint Pain", "figure.walk.motion"),
        ("Stomach Ache", "stomach"),
        ("Anxiety", "brain"),
    ]

    /// Maps common lay terms → department keyword equivalents
    private let symptomSynonyms: [String: [String]] = [
        // Cardiology
        "heart racing": ["palpitations"], "racing heart": ["palpitations"],
        "can't breathe": ["shortness of breath"], "difficulty breathing": ["shortness of breath"],
        "breathless": ["shortness of breath"], "bp": ["high blood pressure"],
        "hypertension": ["high blood pressure"],
        // General
        "flu": ["fever", "cold", "cough"], "temperature": ["fever"],
        "tired": ["fatigue"], "exhaustion": ["fatigue"], "body ache": ["weakness", "fatigue"],
        "runny nose": ["cold"],
        // Orthopedics
        "knee pain": ["joint pain"], "hip pain": ["joint pain"],
        "broken bone": ["fracture"], "twisted ankle": ["sprain"],
        "shoulder pain": ["joint pain"], "neck pain": ["back pain"],
        // Neurology
        "headache": ["migraine", "headache"], "vertigo": ["dizziness"],
        "tingling": ["numbness"], "pins and needles": ["numbness"],
        "fits": ["seizure"], "shaking": ["tremor"],
        // Dermatology
        "pimples": ["acne"], "eczema": ["skin irritation", "rash"],
        "hives": ["rash", "itching"], "dandruff": ["skin irritation"],
        "bald spot": ["hair loss"], "dry skin": ["skin irritation"],
        // Pediatrics
        "child sick": ["child fever", "childhood illness"],
        "baby fever": ["child fever"], "vaccine": ["vaccination"],
        // Gastro (maps to General if no gastro dept)
        "stomach ache": ["stomach pain", "fatigue"],
        "tummy ache": ["stomach pain", "fatigue"],
        "nausea": ["stomach pain", "fatigue"],
        "vomiting": ["stomach pain", "fatigue"],
    ]

    // Department selection
    @State private var selectedDepartment: Department?

    // Doctor selection
    @State private var selectedDoctor: HMSDoctor?

    // Date & time
    @State private var selectedDate: Date = {
        Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
    }()
    /// The selected DoctorSlot (replaces old string-based selectedTimeSlot)
    @State private var selectedSlot: DoctorSlot?
    /// Available slots fetched from doctor_slots table for the selected doctor/date
    @State private var availableDoctorSlots: [DoctorSlot] = []

    // Consent
    @State private var shareHistory: ConsentOption = .none

    // Result
    @State private var bookingComplete: Bool = false
    @State private var isSubmitting: Bool = false
    @State private var submitErrorMessage: String?
    @State private var isLoadingSlots: Bool = false
    @State private var slotLoadError: String?

    // MARK: - Payment State (Flow 1 — Appointment Booking)
    @State private var paymentErrorMessage: String?
    @State private var isCreatingBill: Bool = false
#if canImport(StripePaymentSheet)
    /// Set to a ready-to-present PaymentSheet; cleared in the completion handler.
    @State private var paymentSheetTrigger: PaymentSheet?
    @State private var showPaymentSheet: Bool = false
#endif

    private let accentColor: Color = .blue

    // MARK: - Enums

    enum BookingStep: Int, CaseIterable {
        case chooseMethod = 0
        case departmentSelection = 1
        case doctorSelection = 2
        case dateTimeSelection = 3
        case consentPrompt = 4
        case confirmation = 5
    }

    enum BookingMethod: String {
        case department = "Browse by Department"
        case symptom = "Describe Symptoms"
    }

    enum ConsentOption: String, CaseIterable {
        case all = "Share All History"
        case specific = "Select Specific Records"
        case none = "Don't Share"
    }

    // MARK: - Available Slots (from doctor_slots table)

    /// Slots for the currently selected date, sorted by start time
    private var slotsForSelectedDate: [DoctorSlot] {
        availableDoctorSlots
            .filter { Calendar.current.isDate($0.slotDate, inSameDayAs: selectedDate) }
            .sorted { $0.startTime < $1.startTime }
    }

    private var filteredDoctors: [HMSDoctor] {
        guard let dept = selectedDepartment else { return dataStore.doctors }
        return dataStore.doctors.filter { $0.departmentId == dept.id && $0.isActive }
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    // Follow-up / Reschedule banner
                    if isPrefilledMode {
                        if isReschedule {
                            rescheduleBanner
                                .padding(.horizontal, 20)
                                .animateOnAppear(delay: 0)
                        } else {
                            followUpBanner
                                .padding(.horizontal, 20)
                                .animateOnAppear(delay: 0)
                        }
                    }

                    // Progress indicator
                    progressBar
                        .padding(.horizontal, 20)
                        .animateOnAppear(delay: 0)

                    // Current step content
                    Group {
                        switch currentStep {
                        case .chooseMethod:
                            chooseMethodView
                        case .departmentSelection:
                            departmentSelectionView
                        case .doctorSelection:
                            doctorSelectionView
                        case .dateTimeSelection:
                            dateTimeSelectionView
                        case .consentPrompt:
                            consentPromptView
                        case .confirmation:
                            confirmationView
                        }
                    }
                    .transition(.asymmetric(
                        insertion: .move(edge: .trailing).combined(with: .opacity),
                        removal: .move(edge: .leading).combined(with: .opacity)
                    ))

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
            .navigationTitle(isReschedule ? "Reschedule" : isFollowUpMode ? "Follow-Up Booking" : "Book Appointment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if currentStep == .chooseMethod || (isPrefilledMode && currentStep == .dateTimeSelection) {
                        Button("Cancel") { dismiss() }
                            .foregroundStyle(.red)
                    } else {
                        Button {
                            withAnimation(.spring(response: 0.4)) {
                                goBack()
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "chevron.left")
                                Text("Back")
                            }
                        }
                    }
                }
            }
        }
        .onAppear {
            if isPrefilledMode {
                selectedDoctor = followUpDoctor
                selectedDepartment = followUpDepartment
                currentStep = .dateTimeSelection
            } else if let doctor = prefillDoctor {
                selectedDoctor = doctor
                selectedDepartment = prefillDepartment
                if let date = prefillDate { selectedDate = date }
                currentStep = .consentPrompt
            }
            Task {
                await refreshBookingData()
                await reloadDoctorSlots()
            }
        }
        .onChange(of: selectedDoctor?.id) {
            selectedSlot = nil
            Task { await reloadDoctorSlots() }
        }
        .onChange(of: selectedDate) {
            selectedSlot = nil
            Task { await reloadDoctorSlots() }
        }
#if canImport(StripePaymentSheet)
        // Stripe's SwiftUI modifier handles all VC hierarchy concerns internally,
        // preventing PaymentSheetError.alreadyPresented on iOS 26.
        .paymentSheet(
            isPresented: $showPaymentSheet,
            paymentSheet: paymentSheetTrigger ?? PaymentSheet(
                paymentIntentClientSecret: "",
                configuration: PaymentSheet.Configuration()
            )
        ) { result in
            paymentSheetTrigger = nil
            handlePaymentSheetResult(result)
        }
#endif
    }

    // MARK: - Follow-Up Banner

    private var followUpBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.uturn.backward.circle.fill")
                    .foregroundStyle(.purple.gradient)
                Text("Follow-Up Appointment")
                    .font(.subheadline.bold())
            }

            if let doctor = followUpDoctor {
                Text("With Dr. \(doctor.name) — select a date and time below.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let reason = followUpReasonText, !reason.isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "note.text")
                        .font(.caption2)
                        .foregroundStyle(.indigo)
                    Text(reason)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.purple.opacity(0.08)))
            }
        }
        .glassCard()
    }

    // MARK: - Reschedule Banner

    private var rescheduleBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "calendar.badge.clock")
                    .foregroundStyle(.blue.gradient)
                Text("Reschedule Appointment")
                    .font(.subheadline.bold())
            }

            if let doctor = followUpDoctor {
                Text("With Dr. \(doctor.name) — pick a new date and time.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .glassCard()
    }

    // MARK: - Progress Bar

    private var progressBar: some View {
        let totalSteps = BookingStep.allCases.count
        let progress = Double(currentStep.rawValue) / Double(totalSteps - 1)

        return VStack(spacing: 8) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.secondary.opacity(0.15))
                        .frame(height: 6)
                    Capsule()
                        .fill(accentColor.gradient)
                        .frame(width: geo.size.width * progress, height: 6)
                        .animation(.spring(response: 0.4), value: currentStep)
                }
            }
            .frame(height: 6)

            HStack {
                Text(stepTitle)
                    .font(.caption.bold())
                    .foregroundStyle(accentColor)
                Spacer()
                Text("Step \(currentStep.rawValue + 1) of \(totalSteps)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(stepTitle). Step \(currentStep.rawValue + 1) of \(totalSteps)")
        .accessibilityValue("\(Int(progress * 100)) percent complete")
    }

    private var stepTitle: String {
        switch currentStep {
        case .chooseMethod: "How would you like to book?"
        case .departmentSelection: "Select Department"
        case .doctorSelection: "Choose Doctor"
        case .dateTimeSelection: "Pick Date & Time"
        case .consentPrompt: "Medical History Sharing"
        case .confirmation: "Confirm Booking"
        }
    }

    // MARK: - Step 1: Choose Method

    private var chooseMethodView: some View {
        VStack(spacing: 16) {
            // Browse by Department
            Button {
                withAnimation(.spring(response: 0.4)) {
                    bookingMethod = .department
                    currentStep = .departmentSelection
                }
            } label: {
                HStack(spacing: 16) {
                    ZStack {
                        Circle()
                            .fill(Color.blue.opacity(0.15))
                            .frame(width: 56, height: 56)
                        Image(systemName: "building.2.fill")
                            .font(.title2)
                            .foregroundStyle(.blue.gradient)
                    }
                    .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Browse by Department")
                            .font(.headline)
                            .foregroundStyle(.primary)
                        Text("Find doctors in a specific department")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundStyle(.tertiary)
                }
                .padding(16)
                .glassCard()
            }
            .buttonStyle(.plain)
            .animateOnAppear(delay: 0.1)

            // Symptom-based
            if #available(iOS 26, *) {
                NavigationLink {
                    AISymptomAssistantView()
                } label: {
                    HStack(spacing: 16) {
                        ZStack {
                            Circle()
                                .fill(Color.teal.opacity(0.15))
                                .frame(width: 56, height: 56)
                            Image(systemName: "text.magnifyingglass")
                                .font(.title2)
                                .foregroundStyle(.teal.gradient)
                        }
                        .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Describe Symptoms")
                                .font(.headline)
                                .foregroundStyle(.primary)
                            Text("AI-powered symptom analysis & doctor matching")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .foregroundStyle(.tertiary)
                    }
                    .padding(16)
                    .glassCard()
                }
                .buttonStyle(.plain)
                .animateOnAppear(delay: 0.2)
            } else {
                Button {
                    withAnimation(.spring(response: 0.4)) {
                        bookingMethod = .symptom
                        currentStep = .departmentSelection
                    }
                } label: {
                    HStack(spacing: 16) {
                        ZStack {
                            Circle()
                                .fill(Color.teal.opacity(0.15))
                                .frame(width: 56, height: 56)
                            Image(systemName: "text.magnifyingglass")
                                .font(.title2)
                                .foregroundStyle(.teal.gradient)
                        }
                        .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Describe Symptoms")
                                .font(.headline)
                                .foregroundStyle(.primary)
                            Text("We'll suggest the right department for you")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .foregroundStyle(.tertiary)
                    }
                    .padding(16)
                    .glassCard()
                }
                .buttonStyle(.plain)
                .animateOnAppear(delay: 0.2)
            }
        }
        .padding(.horizontal, 20)
    }

    // MARK: - Step 2: Department Selection

    private var departmentSelectionView: some View {
        VStack(spacing: 16) {
            // Symptom input (if symptom-based)
            if bookingMethod == .symptom {
                VStack(alignment: .leading, spacing: 14) {
                    Text("What symptoms are you experiencing?")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 20)

                    // Search bar with clear button
                    HStack(spacing: 12) {
                        Image(systemName: "text.magnifyingglass")
                            .foregroundStyle(accentColor)
                        TextField("e.g., headache, chest pain, heart racing...", text: $symptomText)
                            .textInputAutocapitalization(.never)
                            .submitLabel(.search)
                            .onChange(of: symptomText) {
                                // Debounced live search
                                searchDebounceTask?.cancel()
                                searchDebounceTask = Task {
                                    try? await Task.sleep(for: .milliseconds(300))
                                    guard !Task.isCancelled else { return }
                                    await MainActor.run { searchDepartments() }
                                }
                            }
                        if !symptomText.isEmpty {
                            Button {
                                symptomText = ""
                                matchedDepartments = []
                                matchReasons = [:]
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(16)
                    .glassEffect(in: .capsule)
                    .padding(.horizontal, 20)

                    // Popular symptom chips
                    if symptomText.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Common Symptoms")
                                .font(.caption.bold())
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 20)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(popularSymptoms, id: \.label) { symptom in
                                        Button {
                                            symptomText = symptom.label
                                            searchDepartments()
                                        } label: {
                                            HStack(spacing: 6) {
                                                Image(systemName: symptom.icon)
                                                    .font(.caption2)
                                                Text(symptom.label)
                                                    .font(.caption.bold())
                                            }
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 8)
                                            .foregroundStyle(accentColor)
                                            .background(Capsule().fill(accentColor.opacity(0.1)))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal, 20)
                            }
                        }
                        .animateOnAppear(delay: 0.1)
                    }

                    if isSearchingDepartments {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                            Text("Finding best departments...")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 20)
                    }
                }
                .animateOnAppear(delay: 0.05)
            }

            // Department list
            let isSymptomSearch = bookingMethod == .symptom && !symptomText.trimmingCharacters(in: .whitespaces).isEmpty
            let depts = isSymptomSearch && !matchedDepartments.isEmpty
                ? matchedDepartments
                : dataStore.departments

            // "No exact match" hint
            if isSymptomSearch && matchedDepartments.isEmpty && !symptomText.trimmingCharacters(in: .whitespaces).isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "questionmark.circle")
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("No exact match found")
                            .font(.subheadline.bold())
                            .foregroundStyle(.primary)
                        Text("Try different terms, or browse all departments below.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(14)
                .glassCard()
                .padding(.horizontal, 20)
            }

            LazyVStack(spacing: 12) {
                ForEach(Array(depts.enumerated()), id: \.element.id) { index, dept in
                    Button {
                        withAnimation(.spring(response: 0.4)) {
                            selectedDepartment = dept
                            currentStep = .doctorSelection
                        }
                    } label: {
                        HStack(spacing: 14) {
                            ZStack {
                                Circle()
                                    .fill(departmentColor(dept).opacity(0.15))
                                    .frame(width: 48, height: 48)
                                Image(systemName: departmentIcon(dept))
                                    .font(.title3)
                                    .foregroundStyle(departmentColor(dept).gradient)
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                Text(dept.name)
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                if let desc = dept.description {
                                    Text(desc)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                // Show match reasons if available
                                if let reasons = matchReasons[dept.id], !reasons.isEmpty {
                                    HStack(spacing: 4) {
                                        Image(systemName: "sparkle")
                                            .font(.system(size: 8))
                                            .foregroundStyle(.teal)
                                        Text("Matched: \(reasons.joined(separator: ", "))")
                                            .font(.caption2.bold())
                                            .foregroundStyle(.teal)
                                    }
                                } else {
                                    // Show matching doctor count
                                    let count = dataStore.doctors.filter { $0.departmentId == dept.id && $0.isActive }.count
                                    Text("\(count) doctor\(count == 1 ? "" : "s") available")
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                            }

                            Spacer()

                            if selectedDepartment?.id == dept.id {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(accentColor.gradient)
                            } else {
                                Image(systemName: "chevron.right")
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .padding(16)
                        .glassCard()
                    }
                    .buttonStyle(.plain)
                    .animateOnAppear(delay: 0.1 + Double(index) * 0.05)
                }
            }
            .padding(.horizontal, 20)
        }
    }

    // MARK: - Step 3: Doctor Selection (Contact Cards)

    private var doctorSelectionView: some View {
        VStack(spacing: 16) {
            if let dept = selectedDepartment {
                Text("Doctors in \(dept.name)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0)
            }

            if filteredDoctors.isEmpty {
                EmptyStateView(
                    icon: "person.2.slash",
                    title: "No Doctors Available",
                    message: "There are no active doctors in this department. Please try another department.",
                    color: .orange
                )
                .padding(.horizontal, 20)
            } else {
                // AirDrop-style contact card grid
                LazyVGrid(columns: [
                    GridItem(.adaptive(minimum: 160), spacing: 14)
                ], spacing: 14) {
                    ForEach(Array(filteredDoctors.enumerated()), id: \.element.id) { index, doctor in
                        doctorCard(doctor)
                            .animateOnAppear(delay: 0.1 + Double(index) * 0.08)
                    }
                }
                .padding(.horizontal, 20)
            }
        }
    }

    @ViewBuilder
    private func doctorCard(_ doctor: HMSDoctor) -> some View {
        let isSelected = selectedDoctor?.id == doctor.id
        let cardColor = departmentColor(
            dataStore.department(for: doctor.departmentId) ?? Department(
                id: UUID(),
                name: "",
                description: nil,
                departmentType: .medical,
                isActive: true,
                symptomKeywords: [],
                createdAt: Date(),
                updatedAt: Date()
            )
        )

        Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                selectedDoctor = doctor
            }
            // Auto-advance after a brief moment
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                withAnimation(.spring(response: 0.4)) {
                    currentStep = .dateTimeSelection
                }
            }
        } label: {
            VStack(spacing: 8) {
                // Avatar
                ProfileAvatarView(
                    initials: doctor.initials,
                    size: 64,
                    gradient: [cardColor, cardColor.opacity(0.6)]
                )
                .overlay {
                    if isSelected {
                        Circle()
                            .stroke(accentColor.gradient, lineWidth: 3)
                            .frame(width: 70, height: 70)
                    }
                }
                .padding(.top, 4)

                // Name
                Text(doctor.fullName)
                    .font(.subheadline.bold())
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .foregroundStyle(.primary)

                // Designation
                if !doctor.designation.isEmpty {
                    Text(doctor.designation)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                // Tags — stacked vertically to show full text
                VStack(spacing: 4) {
                    if let dept = dataStore.department(for: doctor.departmentId) {
                        Text(dept.name)
                            .font(.system(size: 9, weight: .semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .foregroundStyle(cardColor)
                            .background(Capsule().fill(cardColor.opacity(0.12)))
                    }
                    if let firstTag = doctor.tags.first {
                        Text(firstTag)
                            .font(.system(size: 9))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2.5)
                            .foregroundStyle(.secondary)
                            .background(Capsule().fill(Color.secondary.opacity(0.08)))
                    }
                }

                // Availability indicator
                HStack(spacing: 4) {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 6, height: 6)
                    Text("Available")
                        .font(.caption2)
                        .foregroundStyle(.green)
                }
                .padding(.bottom, 2)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .glassCard()
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 20)
                        .stroke(accentColor.gradient, lineWidth: 2)
                }
            }
            .scaleEffect(isSelected ? 1.04 : 1.0)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Step 4: Date & Time Selection

    private var dateTimeSelectionView: some View {
        VStack(spacing: 20) {
            if let doctor = selectedDoctor {
                HStack(spacing: 12) {
                    ProfileAvatarView(initials: doctor.initials, size: 40, color: .teal)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(doctor.fullName)
                            .font(.headline)
                        Text(doctor.specialization)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(14)
                .glassCard()
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0)
            }

            // Calendar
            CalendarHeaderView(selectedDate: $selectedDate, accentColor: accentColor)
                .animateOnAppear(delay: 0.05)

            // Time slots (from doctor_slots table)
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Available Slots", icon: "clock")
                    .padding(.horizontal, 20)

                if isLoadingSlots {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Loading available slots…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 20)
                } else if let err = slotLoadError {
                    VStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.title2)
                            .foregroundStyle(.orange)
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button("Retry") {
                            Task { await reloadDoctorSlots() }
                        }
                        .font(.caption.bold())
                        .tint(.blue)
                    }
                    .padding(.horizontal, 20)
                } else if slotsForSelectedDate.isEmpty {
                    EmptyStateView(
                        icon: "clock.badge.xmark",
                        title: "No Slots Available",
                        message: availableDoctorSlots.isEmpty
                            ? "This doctor hasn't published a schedule yet."
                            : "No open slots on this date. Try another day."
                    )
                    .padding(.horizontal, 20)
                } else {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        ForEach(Array(slotsForSelectedDate.enumerated()), id: \.element.id) { index, slot in
                            let isSelected = selectedSlot?.id == slot.id
                            Button {
                                withAnimation(.spring(response: 0.3)) {
                                    selectedSlot = slot
                                }
                            } label: {
                                VStack(spacing: 4) {
                                    Text(patientFormatTime(slot.startTime))
                                        .font(.subheadline.bold().monospacedDigit())
                                    Text("– \(patientFormatTime(slot.endTime))")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(isSelected ? .white.opacity(0.85) : .blue.opacity(0.8))
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .padding(.horizontal, 8)
                                .foregroundStyle(isSelected ? .white : .blue)
                                .background {
                                    if isSelected {
                                        Capsule()
                                            .fill(Color.green.gradient)
                                            .shadow(color: Color.green.opacity(0.18), radius: 8, y: 4)
                                    } else {
                                        Capsule()
                                            .fill(Color.blue.opacity(0.12))
                                            .overlay(
                                                Capsule()
                                                    .strokeBorder(Color.blue.opacity(0.28), lineWidth: 1)
                                            )
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .animateOnAppear(delay: 0.1 + Double(index) * 0.04)
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }

            // Next button
            if selectedSlot != nil {
                Button {
                    withAnimation(.spring(response: 0.4)) {
                        currentStep = .consentPrompt
                    }
                } label: {
                    HStack {
                        Image(systemName: "arrow.right.circle.fill")
                        Text("Continue")
                            .font(.headline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .buttonStyle(.glassProminent)
                .tint(accentColor.gradient)
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0.3)
            }
        }
    }

    // MARK: - Step 5: Consent Prompt

    private var consentPromptView: some View {
        VStack(spacing: 20) {
            // Info card
            VStack(spacing: 12) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(.green.gradient)
                    .accessibilityHidden(true)

                Text("Share Medical History?")
                    .font(.title3.bold())

                if let doctor = selectedDoctor {
                    Text("Would you like to share your medical history with \(doctor.fullName) for this appointment?")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(20)
            .glassCard()
            .padding(.horizontal, 20)
            .animateOnAppear(delay: 0)

            // Options
            VStack(spacing: 12) {
                ForEach(Array(ConsentOption.allCases.enumerated()), id: \.element) { index, option in
                    Button {
                        withAnimation(.spring(response: 0.3)) {
                            shareHistory = option
                        }
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: consentIcon(option))
                                .font(.title3)
                                .foregroundStyle(consentColor(option).gradient)
                                .frame(width: 36)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(option.rawValue)
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Text(consentDescription(option))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Image(systemName: shareHistory == option ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(shareHistory == option ? AnyShapeStyle(accentColor.gradient) : AnyShapeStyle(.tertiary))
                        }
                        .padding(16)
                        .glassCard()
                    }
                    .buttonStyle(.plain)
                    .animateOnAppear(delay: 0.1 + Double(index) * 0.08)
                }
            }
            .padding(.horizontal, 20)

            // Continue button
            Button {
                withAnimation(.spring(response: 0.4)) {
                    currentStep = .confirmation
                }
            } label: {
                HStack {
                    Image(systemName: "arrow.right.circle.fill")
                    Text("Review Booking")
                        .font(.headline.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .buttonStyle(.glassProminent)
            .tint(accentColor.gradient)
            .padding(.horizontal, 20)
            .animateOnAppear(delay: 0.35)
        }
    }

    // MARK: - Step 6: Confirmation

    private var confirmationView: some View {
        VStack(spacing: 20) {
            if bookingComplete {
                // Success state
                VStack(spacing: 16) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 64))
                        .foregroundStyle(.green.gradient)
                        .symbolEffect(.bounce, value: bookingComplete)
                        .accessibilityHidden(true)

                    Text("Appointment Booked!")
                        .font(.title2.bold())

                    Text("Your appointment has been booked successfully and added to your upcoming appointments.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    Button {
                        dismiss()
                    } label: {
                        Text("Done")
                            .font(.headline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glassProminent)
                    .tint(Color.green.gradient)
                }
                .frame(maxWidth: .infinity)
                .padding(24)
                .glassCard()
                .padding(.horizontal, 20)
            } else {
                // Review card
                VStack(alignment: .leading, spacing: 16) {
                    Text("Review Your Booking")
                        .font(.title3.bold())
                        .frame(maxWidth: .infinity, alignment: .center)
                        .accessibilityAddTraits(.isHeader)

                    Divider()

                    if let dept = selectedDepartment {
                        confirmRow(icon: "building.2.fill", label: "Department", value: dept.name)
                    }
                    if let doctor = selectedDoctor {
                        confirmRow(icon: "stethoscope", label: "Doctor", value: doctor.fullName)
                    }
                    confirmRow(icon: "calendar", label: "Date", value: selectedDate.mediumDateString)
                    if let slot = selectedSlot {
                        confirmRow(icon: "clock", label: "Time",
                                   value: "\(patientFormatTime(slot.startTime)) – \(patientFormatTime(slot.endTime))")
                    }
                    confirmRow(icon: "lock.shield", label: "History Sharing", value: shareHistory.rawValue)
                }
                .padding(20)
                .glassCard()
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0)

                // Pay & Confirm button
                Button {
                    Task { await startPaymentAndBook() }
                } label: {
                    HStack {
                        if isCreatingBill || isSubmitting {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Image(systemName: "creditcard.fill")
                        }
                        Text(
                            isCreatingBill ? "Preparing payment…" :
                            isSubmitting   ? "Booking…" :
                                            "Pay ₹200 & Confirm"
                        )
                        .font(.headline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .buttonStyle(.glassProminent)
                .tint(accentColor.gradient)
                .disabled(isCreatingBill || isSubmitting)
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0.15)

                if let submitErrorMessage {
                    ErrorTextView(message: submitErrorMessage)
                        .padding(.horizontal, 20)
                }

                if let paymentErrorMessage {
                    ErrorTextView(message: paymentErrorMessage)
                        .padding(.horizontal, 20)
                }

                // Terms
                Text("By booking, the doctor will be notified and will approve or decline your request.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 30)
                    .animateOnAppear(delay: 0.2)
            }
        }
    }

    @ViewBuilder
    private func confirmRow(icon: String, label: String, value: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(accentColor.gradient)
                .frame(width: 28)
                .accessibilityHidden(true)
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.subheadline.bold())
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value)")
    }

    // MARK: - Payment-Gated Booking (Flow 1)

    private func startPaymentAndBook() async {
        paymentErrorMessage = nil
        submitErrorMessage  = nil

        guard let patientId    = auth.currentUserId,
              let accessToken  = auth.currentAccessToken,
              let selectedSlot else {
            paymentErrorMessage = "Session expired. Please sign in again."
            return
        }

        // Derive a stable appointment UUID from the selected slot.
        // The actual appointment row is created by book_slot after payment;
        // we use the slot id as the consultation_id placeholder so the bill
        // is linked once the appointment is confirmed server-side.
        let appointmentPlaceholderId = selectedSlot.id

        guard let publishableKey = StripeClientConfig.publishableKey, !publishableKey.isEmpty else {
            paymentErrorMessage = "Stripe is not configured. Contact support."
            return
        }

        // 1. Create the bill (idempotent RPC)
        isCreatingBill = true
        let billId: UUID
        do {
            let billingService = try SupabaseBillingService(accessTokenProvider: { accessToken })
            billId = try await billingService.createAppointmentBill(
                appointmentId: appointmentPlaceholderId,
                patientId:     patientId
            )
        } catch {
            isCreatingBill = false
            paymentErrorMessage = "Could not create bill: \(error.localizedDescription)"
            return
        }
        isCreatingBill = false

        // 2. Create Stripe PaymentIntent via Edge Function
        let clientSecret: String
        do {
            let billingService = try SupabaseBillingService(accessTokenProvider: { accessToken })
            let intentResponse = try await billingService.createStripePaymentIntent(billId: billId)
            clientSecret = intentResponse.clientSecret
        } catch {
            paymentErrorMessage = "Could not start payment: \(error.localizedDescription)"
            return
        }

        // 3. Present via Stripe’s SwiftUI modifier — it owns the VC hierarchy
        //    and never suffers alreadyPresented on iOS 26.
#if canImport(StripePaymentSheet)
        // Guard: Stripe crashes if clientSecret is empty at construction time.
        guard !clientSecret.isEmpty else {
            paymentErrorMessage = "Unable to initialize payment. Please try again."
            return
        }

        var config = PaymentSheet.Configuration()
        config.merchantDisplayName = "HMS"
        paymentSheetTrigger = PaymentSheet(
            paymentIntentClientSecret: clientSecret,
            configuration: config
        )
        showPaymentSheet = true
#else
        paymentErrorMessage = "Stripe SDK is not linked in this build."
#endif
    }

    // MARK: - Payment Result Handler

#if canImport(StripePaymentSheet)
    private func handlePaymentSheetResult(_ result: PaymentSheetResult) {
        switch result {
        case .completed:
            // Payment confirmed — book the appointment.
            Task { await submitBooking() }
        case .canceled:
            paymentErrorMessage = "Payment canceled."
        case .failed(let error):
            paymentErrorMessage = "Payment failed: \(error.localizedDescription)"
        }
    }
#endif

    // MARK: - Submit Booking (book_slot / reschedule_appointment RPCs)

    private func submitBooking() async {
        guard let slot = selectedSlot,
              selectedDepartment != nil,
              let patientId = auth.currentUserId,
              let accessToken = auth.currentAccessToken,
              let baseURL = SupabaseConfig.url else {
            submitErrorMessage = "Session expired. Please sign in again."
            return
        }

        isSubmitting = true
        submitErrorMessage = nil

        do {
            if isReschedule, let originalId = followUpParentAppointmentId {
                // ─── Reschedule path ────────────────────────────────────────────
                let rpcURL = baseURL
                    .appendingPathComponent("rest").appendingPathComponent("v1")
                    .appendingPathComponent("rpc").appendingPathComponent("reschedule_appointment")
                var payload: [String: Any] = [
                    "p_appointment_id": originalId.uuidString.lowercased(),
                    "p_new_slot_id":    slot.id.uuidString.lowercased()
                ]
                if let reason = followUpReasonText, !reason.isEmpty {
                    payload["p_reason"] = reason
                }
                var req = URLRequest(url: rpcURL)
                req.httpMethod = "POST"
                req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
                req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.setValue("application/json", forHTTPHeaderField: "Accept")
                req.httpBody = try JSONSerialization.data(withJSONObject: payload)
                let (data, response) = try await URLSession.shared.data(for: req)
                guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                    let msg = String(data: data, encoding: .utf8) ?? "Unknown error"
                    throw BookingError.serverError(msg)
                }
            } else if isFollowUpMode, let originalId = followUpParentAppointmentId {
                // ─── Follow-up booking path ─────────────────────────────────────
                let rpcURL = baseURL
                    .appendingPathComponent("rest").appendingPathComponent("v1")
                    .appendingPathComponent("rpc").appendingPathComponent("book_follow_up_slot")
                // DB signature: book_follow_up_slot(p_follow_up_id uuid, p_slot_id uuid)
                let payload: [String: Any] = [
                    "p_follow_up_id": originalId.uuidString.lowercased(),
                    "p_slot_id":      slot.id.uuidString.lowercased()
                ]
                var req = URLRequest(url: rpcURL)
                req.httpMethod = "POST"
                req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
                req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.setValue("application/json", forHTTPHeaderField: "Accept")
                req.httpBody = try JSONSerialization.data(withJSONObject: payload)
                let (data, response) = try await URLSession.shared.data(for: req)
                guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                    let msg = String(data: data, encoding: .utf8) ?? "Unknown error"
                    throw BookingError.serverError(msg)
                }
            } else {
                // ─── New booking path ────────────────────────────────────────────
                let rpcURL = baseURL
                    .appendingPathComponent("rest").appendingPathComponent("v1")
                    .appendingPathComponent("rpc").appendingPathComponent("book_slot")
                // DB signature: book_slot(p_slot_id uuid, p_reason text, p_notes text)
                // patient_id is derived server-side from auth.uid()
                var payload: [String: Any] = [
                    "p_slot_id": slot.id.uuidString.lowercased()
                ]
                if let reason = followUpReasonText, !reason.isEmpty { payload["p_reason"] = reason }
                var req = URLRequest(url: rpcURL)
                req.httpMethod = "POST"
                req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
                req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.setValue("application/json", forHTTPHeaderField: "Accept")
                req.httpBody = try JSONSerialization.data(withJSONObject: payload)
                let (data, response) = try await URLSession.shared.data(for: req)
                guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                    let msg = String(data: data, encoding: .utf8) ?? "Unknown error"
                    throw BookingError.serverError(msg)
                }
            }

            // Refresh appointments list
            try? await dataStore.refreshPatientBookingData(accessToken: accessToken, patientId: patientId)
            await grantMedicalHistoryConsentIfNeeded(patientId: patientId)

            isSubmitting = false
            HapticService.success()
            withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) {
                bookingComplete = true
            }
        } catch let err as BookingError {
            isSubmitting = false
            HapticService.error()
            submitErrorMessage = err.displayMessage
        } catch {
            isSubmitting = false
            HapticService.error()
            submitErrorMessage = "Failed to book appointment. Please try again."
        }
    }

    private enum BookingError: Error {
        case serverError(String)
        var displayMessage: String {
            switch self {
            case .serverError(let msg):
                let lower = msg.lowercased()
                if lower.contains("already booked") || lower.contains("slot_booked") {
                    return "This slot was just taken. Please choose another time."
                }
                if lower.contains("appointment_not_reschedulable") || lower.contains("not_reschedulable") {
                    return "This appointment can no longer be rescheduled (status may be completed, declined, or cancelled)."
                }
                if lower.contains("12") || lower.contains("minimum") || lower.contains("too close") {
                    return "Cannot reschedule within 12 hours of the appointment."
                }
                if lower.contains("not found") || lower.contains("no rows") {
                    return "Appointment not found. Please refresh and try again."
                }
                // Extract "message" field from JSON error if present
                if let data = msg.data(using: .utf8),
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let message = json["message"] as? String {
                    return message.replacingOccurrences(of: "_", with: " ").capitalized
                }
                return msg.isEmpty ? "Booking failed. Please try again." : msg
            }
        }
    }

    @MainActor
    private func grantMedicalHistoryConsentIfNeeded(patientId: UUID) async {
        guard shareHistory != .none,
              let doctorId = (selectedDoctor ?? followUpDoctor)?.id else { return }

        let appointmentId = resolveBookedAppointmentId(for: doctorId)
        let level: ConsentLevel = shareHistory == .all ? .fullAccess : .selected
        let scopes: [ConsentScope] = shareHistory == .all ? ConsentScope.allCases : [.medicalHistory]

        do {
            try await consentService.grantConsent(
                patientId: patientId,
                doctorId: doctorId,
                appointmentId: appointmentId,
                scopes: scopes,
                accessToken: auth.currentAccessToken
            )
        } catch {
            // Local state is the source of truth for in-app visibility even if the
            // consent service already has an older grant cached.
        }

        dataStore.upsertLocalConsentGrant(
            patientId: patientId,
            doctorId: doctorId,
            scopes: scopes,
            level: level,
            appointmentId: appointmentId
        )
    }

    private func resolveBookedAppointmentId(for doctorId: UUID) -> UUID? {
        guard let selectedSlot else { return nil }

        return dataStore.appointments
            .filter { appointment in
                appointment.patientId == auth.currentUserId &&
                appointment.doctorId == doctorId &&
                Calendar.current.isDate(appointment.scheduledDate, inSameDayAs: selectedSlot.slotDate) &&
                appointment.timeSlot == patientFormatTime(selectedSlot.startTime)
            }
            .sorted { $0.createdAt > $1.createdAt }
            .first?.id
    }

    // MARK: - Live Sync

    @MainActor
    private func refreshBookingData() async {
        guard let accessToken = auth.currentAccessToken,
              let patientId = auth.currentUserId else { return }
        do {
            try await dataStore.refreshPatientBookingData(accessToken: accessToken, patientId: patientId)
        } catch {
            // Keep fallback mock values if network fetch fails.
        }
    }

    /// Fetches available DoctorSlot records for the selected doctor (8-week window)
    @MainActor
    private func reloadDoctorSlots() async {
        guard let accessToken = auth.currentAccessToken,
              let doctorId = selectedDoctor?.id,
              let baseURL = SupabaseConfig.url else {
            availableDoctorSlots = []
            return
        }
        isLoadingSlots = true
        slotLoadError = nil
        defer { isLoadingSlots = false }

        let dfDate = DateFormatter()
        dfDate.dateFormat = "yyyy-MM-dd"
        dfDate.timeZone = TimeZone.current
        let today   = dfDate.string(from: Date())
        let horizon = dfDate.string(from: Calendar.current.date(byAdding: .day, value: 56, to: Date())!)

        var comps = URLComponents(
            url: baseURL.appendingPathComponent("rest").appendingPathComponent("v1")
                        .appendingPathComponent("doctor_slots"),
            resolvingAgainstBaseURL: false
        )
        comps?.queryItems = [
            URLQueryItem(name: "doctor_id",  value: "eq.\(doctorId.uuidString.lowercased())"),
            URLQueryItem(name: "status",     value: "eq.available"),
            URLQueryItem(name: "slot_date",  value: "gte.\(today)"),
            URLQueryItem(name: "slot_date",  value: "lte.\(horizon)"),
            URLQueryItem(name: "order",      value: "slot_date.asc,start_time.asc"),
            URLQueryItem(name: "limit",      value: "500")
        ]
        guard let url = comps?.url else { availableDoctorSlots = []; return }

        var req = URLRequest(url: url)
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            if (200...299).contains(statusCode) {
                if let slots = try? bookingHMSDecoder().decode([DoctorSlot].self, from: data) {
                    availableDoctorSlots = slots
                } else {
                    // Decode failed — log raw response for debugging
                    let raw = String(data: data, encoding: .utf8) ?? "<binary>"
                    print("[SlotFetch] Decode failed. Raw: \(raw)")
                    slotLoadError = "Could not parse slot data. Please try again."
                    availableDoctorSlots = []
                }
            } else {
                let raw = String(data: data, encoding: .utf8) ?? ""
                print("[SlotFetch] HTTP \(statusCode): \(raw)")
                if statusCode == 401 || statusCode == 403 {
                    slotLoadError = "Access denied. Please sign out and sign in again."
                } else {
                    slotLoadError = "Failed to load slots (HTTP \(statusCode))."
                }
                availableDoctorSlots = []
            }
        } catch {
            print("[SlotFetch] Network error: \(error)")
            slotLoadError = "Network error. Please check your connection."
            availableDoctorSlots = []
        }

        // Clear selection if the previously selected slot is no longer available
        if let sel = selectedSlot, !availableDoctorSlots.contains(where: { $0.id == sel.id }) {
            selectedSlot = nil
        }
    }

    // MARK: - Navigation

    private func goBack() {
        switch currentStep {
        case .chooseMethod: break
        case .departmentSelection: currentStep = .chooseMethod
        case .doctorSelection: currentStep = .departmentSelection
        case .dateTimeSelection:
            if isPrefilledMode { dismiss() } else { currentStep = .doctorSelection }
        case .consentPrompt:
            selectedSlot = nil
            currentStep = .dateTimeSelection
        case .confirmation: currentStep = .consentPrompt
        }
    }

    // MARK: - Symptom Search

    private func searchDepartments() {
        let trimmed = symptomText.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            matchedDepartments = []
            matchReasons = [:]
            return
        }
        isSearchingDepartments = true

        let inputLower = trimmed.lowercased()

        // 1. Extract individual search terms
        var searchTerms = inputLower
            .components(separatedBy: CharacterSet.alphanumerics.union(.whitespaces).inverted)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        // 2. Also try the full phrase for multi-word synonym lookup
        //    e.g. "heart racing" → ["palpitations"]
        var expandedTerms = Set(searchTerms)
        expandedTerms.insert(inputLower)

        // Resolve synonyms
        for term in expandedTerms {
            if let synonyms = symptomSynonyms[term] {
                searchTerms.append(contentsOf: synonyms)
            }
        }
        // Also try subsets: "can't breathe well" → check "can't breathe"
        for (synonymKey, synonymValues) in symptomSynonyms {
            if inputLower.contains(synonymKey) {
                searchTerms.append(contentsOf: synonymValues)
            }
        }

        let uniqueTerms = Array(Set(searchTerms))

        // 3. Score each department
        struct ScoredDept {
            let dept: Department
            var score: Int
            var matchedKeywords: [String]
        }

        var scored: [ScoredDept] = []

        for dept in dataStore.departments {
            var score = 0
            var reasons: [String] = []

            for deptKeyword in dept.symptomKeywords {
                let kw = deptKeyword.lowercased()

                for term in uniqueTerms {
                    // Exact match
                    if kw == term || kw.contains(term) || term.contains(kw) {
                        score += 3
                        if !reasons.contains(deptKeyword) { reasons.append(deptKeyword) }
                    }
                    // Fuzzy prefix match (3+ chars)
                    else if term.count >= 3 && kw.hasPrefix(term) {
                        score += 2
                        if !reasons.contains(deptKeyword) { reasons.append(deptKeyword) }
                    }
                    // Partial prefix (term starts with keyword)
                    else if kw.count >= 3 && term.hasPrefix(kw) {
                        score += 1
                        if !reasons.contains(deptKeyword) { reasons.append(deptKeyword) }
                    }
                }
            }

            if score > 0 {
                scored.append(ScoredDept(dept: dept, score: score, matchedKeywords: reasons))
            }
        }

        // 4. Sort by score descending
        scored.sort { $0.score > $1.score }
        matchedDepartments = scored.map(\.dept)
        matchReasons = Dictionary(uniqueKeysWithValues: scored.map { ($0.dept.id, $0.matchedKeywords) })

        isSearchingDepartments = false
    }

    // MARK: - Helpers

    private func departmentIcon(_ dept: Department) -> String {
        switch dept.name.lowercased() {
        case let n where n.contains("cardio"): "heart.fill"
        case let n where n.contains("neuro"): "brain.head.profile.fill"
        case let n where n.contains("ortho"): "figure.walk"
        case let n where n.contains("derma"): "hand.raised.fill"
        case let n where n.contains("pediatr"): "figure.and.child.holdinghands"
        case let n where n.contains("general"): "cross.case.fill"
        default: "building.2.fill"
        }
    }

    private func departmentColor(_ dept: Department) -> Color {
        switch dept.name.lowercased() {
        case let n where n.contains("cardio"): .red
        case let n where n.contains("neuro"): .purple
        case let n where n.contains("ortho"): .blue
        case let n where n.contains("derma"): .pink
        case let n where n.contains("pediatr"): .green
        case let n where n.contains("general"): .teal
        default: .blue
        }
    }

    private func consentIcon(_ option: ConsentOption) -> String {
        switch option {
        case .all: "doc.on.doc.fill"
        case .specific: "checklist"
        case .none: "lock.slash.fill"
        }
    }

    private func consentColor(_ option: ConsentOption) -> Color {
        switch option {
        case .all: .green
        case .specific: .blue
        case .none: .red
        }
    }

    private func consentDescription(_ option: ConsentOption) -> String {
        switch option {
        case .all: "Share all prescriptions, lab results, and medical records"
        case .specific: "Choose which records to share"
        case .none: "The doctor won't have access to your history"
        }
    }
}

// MARK: - Booking Helpers (module-level)

/// Formats a "HH:mm" or "HH:mm:ss" TIME string to "h:mm a"
private func patientFormatTime(_ timeStr: String) -> String {
    let fmt1 = DateFormatter(); fmt1.dateFormat = "HH:mm:ss"
    let fmt2 = DateFormatter(); fmt2.dateFormat = "HH:mm"
    let out  = DateFormatter(); out.dateFormat  = "h:mm a"
    if let d = fmt1.date(from: timeStr) { return out.string(from: d) }
    if let d = fmt2.date(from: timeStr) { return out.string(from: d) }
    return timeStr
}

/// JSONDecoder that handles Supabase DATE-only strings ("yyyy-MM-dd") in local timezone
private func bookingHMSDecoder() -> JSONDecoder {
    let d = JSONDecoder()
    d.dateDecodingStrategy = .custom { dec in
        let c = try dec.singleValueContainer()
        let s = try c.decode(String.self)
        if s.count == 10 {
            let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"; df.timeZone = .current
            if let date = df.date(from: s) { return date }
        }
        let isoFull = ISO8601DateFormatter()
        isoFull.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = isoFull.date(from: s) { return date }
        let iso = ISO8601DateFormatter()
        if let date = iso.date(from: s) { return date }
        throw DecodingError.dataCorruptedError(in: c, debugDescription: "Cannot parse date: \(s)")
    }
    return d
}

// MARK: - Preview

#Preview {
    AppointmentBookingView()
        .environmentObject(HMSDataStore())
        .environmentObject(AuthService())
        .environmentObject(CalendarService())
}
