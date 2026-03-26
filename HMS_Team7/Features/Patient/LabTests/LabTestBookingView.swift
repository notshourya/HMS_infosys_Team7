//
//  LabTestBookingView.swift
//  HMS
//
//  Hospital Management System — Lab Test Booking Flow
//
//  Patient books tests from prescription recommendations.
//  Flow: Select Tests → Collection Type → Schedule → Consent → Payment → Confirmation
//

import SwiftUI
import SwiftData
#if canImport(StripePaymentSheet)
import StripePaymentSheet
#endif

// MARK: - Lab Test Booking View

struct LabTestBookingView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var paymentService: PaymentService
    @EnvironmentObject var consentService: ConsentService
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    let prescription: HMSPrescription

    @State private var step: BookingStep = .selectTests
    @State private var testItems: [BookableTest] = []
    @State private var selectedDate = Calendar.current.date(byAdding: .day, value: 1, to: Date())!
    @State private var selectedTimeSlot = ""
    @State private var collectionType: CollectionType = .lab
    @State private var homeAddress = ""
    @State private var sendToDoctor = true
    @State private var paymentCard = DummyPaymentCard.testCard
    @State private var isProcessing = false
    @State private var bookingResult: BookingResult?
    @State private var errorMessage: String?
    @State private var showError = false

    // Stripe payment state
    @State private var isCreatingBill = false
    @State private var paymentErrorMessage: String?
    @State private var showPaymentSheet = false
    /// Lab test UUIDs staged for the current payment attempt (assigned before PaymentSheet appears).
    @State private var pendingLabTests: [HMSLabTest] = []
#if canImport(StripePaymentSheet)
    @State private var paymentSheetTrigger: PaymentSheet?
#endif

    private let accentColor: Color = .purple

    enum BookingStep: Int, CaseIterable {
        case selectTests = 0
        case schedule = 1
        case consent = 2
        case payment = 3
        case confirmation = 4

        var title: String {
            switch self {
            case .selectTests: "Select Tests"
            case .schedule: "Schedule"
            case .consent: "Consent"
            case .payment: "Payment"
            case .confirmation: "Confirmed"
            }
        }
    }

    struct BookableTest: Identifiable {
        let id: UUID
        let prescriptionItemId: UUID
        let testName: String
        let estimatedTurnaround: String
        let price: Decimal
        let urgency: LabTestUrgency
        var isSelected: Bool
        var isAlreadyBooked: Bool
    }

    struct BookingResult {
        let testsBooked: Int
        let totalAmount: Decimal
        let transactionId: String
        let scheduledDate: Date
        let collectionType: CollectionType
    }

    private let timeSlots = [
        "8:00 AM", "8:30 AM", "9:00 AM", "9:30 AM",
        "10:00 AM", "10:30 AM", "11:00 AM", "11:30 AM",
        "2:00 PM", "2:30 PM", "3:00 PM", "3:30 PM",
        "4:00 PM", "4:30 PM"
    ]

    // MARK: - Computed

    private var selectedTests: [BookableTest] {
        testItems.filter { $0.isSelected && !$0.isAlreadyBooked }
    }

    private var totalAmount: Decimal {
        selectedTests.reduce(0) { $0 + $1.price }
    }

    private var canProceedToSchedule: Bool {
        !selectedTests.isEmpty
    }

    private var canProceedToConsent: Bool {
        !selectedTimeSlot.isEmpty && (collectionType == .lab || !homeAddress.isEmpty)
    }

    private var prescribingDoctor: HMSDoctor? {
        dataStore.doctor(for: prescription.doctorId)
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            ZStack {
                RadialGradient(colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                               center: .top, startRadius: 10, endRadius: 1000)
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    progressBar
                    stepContent
                }
            }
            .navigationTitle("Book Lab Tests")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if step == .selectTests || step == .confirmation {
                        Button("Close") { dismiss() }
                    } else {
                        Button("Back") {
                            withAnimation(.spring(response: 0.4)) {
                                step = BookingStep(rawValue: step.rawValue - 1)!
                            }
                        }
                    }
                }
            }
            .alert("Error", isPresented: $showError) {
                Button("OK") { }
            } message: {
                Text(errorMessage ?? "An error occurred.")
            }
            .task { loadTestItems() }
#if canImport(StripePaymentSheet)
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
    }

    // MARK: - Progress Bar

    private var progressBar: some View {
        HStack(spacing: 4) {
            ForEach(BookingStep.allCases, id: \.rawValue) { s in
                VStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(s.rawValue <= step.rawValue ? AnyShapeStyle(accentColor.gradient) : AnyShapeStyle(Color.secondary.opacity(0.2)))
                        .frame(height: 4)
                    Text(s.title)
                        .font(.caption2)
                        .foregroundStyle(s.rawValue <= step.rawValue ? .primary : .tertiary)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .animateOnAppear(delay: 0)
    }

    // MARK: - Step Content

    @ViewBuilder
    private var stepContent: some View {
        switch step {
        case .selectTests: selectTestsView
        case .schedule: scheduleView
        case .consent: consentView
        case .payment: paymentView
        case .confirmation: confirmationView
        }
    }

    // MARK: - Step 1: Select Tests

    private var selectTestsView: some View {
        ScrollView {
            VStack(spacing: 16) {
                // Prescription header
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "doc.text.fill")
                            .foregroundStyle(accentColor.gradient)
                        Text("Recommended Tests")
                            .font(.headline)
                        Spacer()
                    }
                    if let doctor = prescribingDoctor {
                        Text("Prescribed by Dr. \(doctor.name)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(16)
                .glassCard()
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0.05)

                if testItems.isEmpty {
                    EmptyStateView(icon: "testtube.2", title: "No Tests", message: "No lab tests found in this prescription.")
                        .padding(.top, 30)
                } else {
                    ForEach(Array(testItems.enumerated()), id: \.element.id) { index, test in
                        testSelectionCard(test, index: index)
                            .animateOnAppear(delay: 0.1 + Double(index) * 0.05)
                    }

                    Button {
                        withAnimation(.spring(response: 0.4)) { step = .schedule }
                    } label: {
                        HStack {
                            Image(systemName: "calendar.badge.plus")
                            Text("Schedule \(selectedTests.count) Test\(selectedTests.count == 1 ? "" : "s")")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glassProminent)
                    .tint(accentColor.gradient)
                    .disabled(!canProceedToSchedule)
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                }

                Spacer(minLength: 40)
            }
            .padding(.top, 10)
        }
    }

    @ViewBuilder
    private func testSelectionCard(_ test: BookableTest, index: Int) -> some View {
        Button {
            if !test.isAlreadyBooked {
                testItems[index].isSelected.toggle()
            }
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(test.isAlreadyBooked ? Color.gray.opacity(0.15) :
                              test.isSelected ? accentColor.opacity(0.15) : Color.secondary.opacity(0.1))
                        .frame(width: 48, height: 48)
                    Image(systemName: test.isAlreadyBooked ? "checkmark.circle.fill" :
                          test.isSelected ? "testtube.2" : "circle")
                        .font(.title3)
                        .foregroundStyle(test.isAlreadyBooked ? Color.green.gradient :
                                        test.isSelected ? accentColor.gradient : Color.gray.gradient)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(test.testName)
                        .font(.headline)
                        .foregroundStyle(test.isAlreadyBooked ? .secondary : .primary)
                    HStack(spacing: 8) {
                        Label(test.estimatedTurnaround, systemImage: "clock.fill")
                        Text("•")
                        Text("₹\(test.price.formatted())")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    if test.isAlreadyBooked {
                        Text("Already booked")
                            .font(.caption2.bold())
                            .foregroundStyle(.green)
                    }
                }
                Spacer()

                if !test.isAlreadyBooked {
                    Image(systemName: test.isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(test.isSelected ? accentColor.gradient : Color.gray.gradient)
                }
            }
            .padding(14)
            .glassCard()
            .padding(.horizontal, 20)
        }
        .buttonStyle(.plain)
        .disabled(test.isAlreadyBooked)
    }

    // MARK: - Step 2: Schedule

    private var scheduleView: some View {
        ScrollView {
            VStack(spacing: 20) {
                // Collection type
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(title: "Collection Type", icon: "building.2.fill")
                        .padding(.horizontal, 20)

                    HStack(spacing: 12) {
                        collectionButton(type: .lab, icon: "building.2.fill", title: "At Lab", subtitle: "Visit the hospital lab")
                        collectionButton(type: .home, icon: "house.fill", title: "Home Collection", subtitle: "Sample collected at home")
                    }
                    .padding(.horizontal, 20)
                }
                .animateOnAppear(delay: 0.05)

                // Home address
                if collectionType == .home {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeader(title: "Home Address", icon: "location.fill")
                            .padding(.horizontal, 20)
                        FloatingTextField(icon: "location.fill", placeholder: "Enter your address", text: $homeAddress, accentColor: accentColor)
                            .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.1)
                }

                // Date picker
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(title: "Select Date", icon: "calendar")
                        .padding(.horizontal, 20)
                    DatePicker("", selection: $selectedDate, in: Date()..., displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .tint(accentColor)
                        .padding(.horizontal, 20)
                }
                .animateOnAppear(delay: 0.15)

                // Time slots
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(title: "Select Time Slot", icon: "clock.fill")
                        .padding(.horizontal, 20)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
                        ForEach(timeSlots, id: \.self) { slot in
                            Button {
                                withAnimation(.spring(response: 0.3)) { selectedTimeSlot = slot }
                            } label: {
                                Text(slot)
                                    .font(.caption.bold())
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .foregroundStyle(selectedTimeSlot == slot ? .white : .primary)
                                    .background {
                                        if selectedTimeSlot == slot {
                                            RoundedRectangle(cornerRadius: 10)
                                                .glassEffect(.clear.tint(accentColor), in: .rect(cornerRadius: 10))
                                        } else {
                                            RoundedRectangle(cornerRadius: 10)
                                                .glassEffect(in: .rect(cornerRadius: 10))
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .animateOnAppear(delay: 0.2)

                Button {
                    withAnimation(.spring(response: 0.4)) { step = .consent }
                } label: {
                    HStack {
                        Image(systemName: "hand.raised.fill")
                        Text("Continue to Consent")
                    }
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .buttonStyle(.glassProminent)
                .tint(accentColor.gradient)
                .disabled(!canProceedToConsent)
                .padding(.horizontal, 20)

                Spacer(minLength: 40)
            }
            .padding(.top, 10)
        }
    }

    @ViewBuilder
    private func collectionButton(type: CollectionType, icon: String, title: String, subtitle: String) -> some View {
        Button {
            withAnimation(.spring(response: 0.3)) { collectionType = type }
        } label: {
            VStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(collectionType == type ? accentColor.gradient : Color.gray.gradient)
                Text(title)
                    .font(.caption.bold())
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background {
                if collectionType == type {
                    RoundedRectangle(cornerRadius: 14)
                        .glassEffect(.clear.tint(accentColor.opacity(0.3)), in: .rect(cornerRadius: 14))
                } else {
                    RoundedRectangle(cornerRadius: 14)
                        .glassEffect(in: .rect(cornerRadius: 14))
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(collectionType == type ? accentColor.opacity(0.5) : .clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Step 3: Consent

    private var consentView: some View {
        ScrollView {
            VStack(spacing: 20) {
                SectionHeader(title: "Doctor Copy Consent", icon: "hand.raised.fill")
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0.05)

                VStack(spacing: 16) {
                    Image(systemName: "paperplane.circle.fill")
                        .font(.system(size: 56))
                        .foregroundStyle(accentColor.gradient)

                    if let doctor = prescribingDoctor {
                        Text("Send results to Dr. \(doctor.name)?")
                            .font(.title3.bold())
                            .multilineTextAlignment(.center)

                        Text("Dr. \(doctor.name) prescribed these tests. Would you like to automatically send a copy of the results to them?")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(20)
                .glassCard()
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0.1)

                // Toggle
                VStack(spacing: 0) {
                    Toggle(isOn: $sendToDoctor.animation(.spring(response: 0.3))) {
                        HStack(spacing: 12) {
                            Image(systemName: sendToDoctor ? "paperplane.fill" : "paperplane")
                                .foregroundStyle(sendToDoctor ? accentColor.gradient : Color.gray.gradient)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Auto-send to Doctor")
                                    .font(.subheadline.bold())
                                Text(sendToDoctor ? "Results will be encrypted and sent to your doctor" : "Only you will receive the results")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .tint(accentColor)
                    .padding(16)
                }
                .glassCard()
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0.15)

                // E2EE info
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "lock.shield.fill")
                            .foregroundStyle(.green.gradient)
                        Text("End-to-End Encrypted")
                            .font(.subheadline.bold())
                    }
                    Text("Results are encrypted on the lab staff's device before upload. Only you\(sendToDoctor ? " and your doctor" : "") can decrypt them. Lab staff access is revoked after delivery.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(14)
                .glassCard()
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0.2)

                Button {
                    withAnimation(.spring(response: 0.4)) { step = .payment }
                } label: {
                    HStack {
                        Image(systemName: "creditcard.fill")
                        Text("Proceed to Payment")
                    }
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .buttonStyle(.glassProminent)
                .tint(accentColor.gradient)
                .padding(.horizontal, 20)

                Spacer(minLength: 40)
            }
            .padding(.top, 10)
        }
    }

    // MARK: - Step 4: Payment (Stripe)

    private var paymentView: some View {
        ScrollView {
            VStack(spacing: 20) {
                SectionHeader(title: "Payment", icon: "creditcard.fill")
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0.05)

                // Order summary
                VStack(spacing: 12) {
                    ForEach(selectedTests) { test in
                        HStack {
                            Text(test.testName)
                                .font(.subheadline)
                            Spacer()
                            Text("₹\(test.price.formatted())")
                                .font(.subheadline.monospacedDigit())
                        }
                    }
                    Divider()
                    HStack {
                        Text("Collection")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Label(collectionType == .home ? "Home" : "Lab Visit",
                              systemImage: collectionType == .home ? "house.fill" : "building.2.fill")
                            .font(.caption)
                    }
                    HStack {
                        Text("Scheduled")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(selectedDate.mediumDateString) at \(selectedTimeSlot)")
                            .font(.caption)
                    }
                    Divider()
                    HStack {
                        Text("Lab Test Fee")
                            .font(.headline)
                        Spacer()
                        Text("₹300")
                            .font(.title3.bold().monospacedDigit())
                            .foregroundStyle(accentColor)
                    }
                }
                .padding(16)
                .glassCard()
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0.1)

                // Pay button
                VStack(spacing: 8) {
                    Button {
                        Task { await startPaymentAndBook() }
                    } label: {
                        HStack {
                            if isCreatingBill {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: "creditcard.fill")
                            }
                            Text(isCreatingBill ? "Preparing payment…" : "Pay ₹300 & Confirm")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glassProminent)
                    .tint(Color.green)
                    .disabled(isCreatingBill || selectedTests.isEmpty)
                    .padding(.horizontal, 20)

                    if let paymentErrorMessage {
                        Text(paymentErrorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .padding(.horizontal, 20)
                    }
                }
                .animateOnAppear(delay: 0.15)

                Spacer(minLength: 40)
            }
            .padding(.top, 10)
        }
    }

    // MARK: - Step 5: Confirmation

    private var confirmationView: some View {
        ScrollView {
            VStack(spacing: 24) {
                Spacer(minLength: 40)

                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 72))
                    .foregroundStyle(.green.gradient)
                    .animateOnAppear(delay: 0.1)

                VStack(spacing: 8) {
                    Text("Tests Booked!")
                        .font(.title.bold())
                    Text("Your lab tests have been scheduled successfully.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .animateOnAppear(delay: 0.2)

                if let result = bookingResult {
                    VStack(spacing: 12) {
                        bookingRow(label: "Tests Booked", value: "\(result.testsBooked)")
                        bookingRow(label: "Total Paid", value: "₹300")
                        bookingRow(label: "Date", value: result.scheduledDate.mediumDateString)
                        bookingRow(label: "Collection", value: result.collectionType == .home ? "Home" : "Lab Visit")
                        bookingRow(label: "Transaction", value: result.transactionId)
                        bookingRow(label: "Doctor Copy", value: sendToDoctor ? "Yes" : "No")
                    }
                    .padding(16)
                    .glassCard()
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0.3)
                }

                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "bell.badge.fill")
                            .foregroundStyle(.orange.gradient)
                        Text("You'll be notified when your results are ready.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if sendToDoctor {
                        HStack(spacing: 8) {
                            Image(systemName: "paperplane.fill")
                                .foregroundStyle(.teal.gradient)
                            Text("Results will be auto-sent to your prescribing doctor.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    HStack(spacing: 8) {
                        Image(systemName: "lock.shield.fill")
                            .foregroundStyle(.green.gradient)
                        Text("All results are end-to-end encrypted.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0.4)

                Button {
                    dismiss()
                } label: {
                    HStack {
                        Image(systemName: "checkmark")
                        Text("Done")
                    }
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .buttonStyle(.glassProminent)
                .tint(accentColor.gradient)
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0.5)

                Spacer(minLength: 40)
            }
        }
    }

    @ViewBuilder
    private func bookingRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.subheadline.bold().monospacedDigit())
        }
    }

    // MARK: - Data Loading

    private func loadTestItems() {
        let prescriptionId = prescription.id

        // Check which tests are already booked
        let existingTests = dataStore.labTests.filter { $0.prescriptionId == prescriptionId }
        let bookedTestNames = Set(existingTests.map { $0.testName.lowercased() })

        // 1. Try SwiftData first
        let descriptor = FetchDescriptor<PrescriptionItem>(
            predicate: #Predicate<PrescriptionItem> { $0.prescriptionId == prescriptionId && $0.itemType == "lab_test" }
        )
        let swiftDataItems = (try? modelContext.fetch(descriptor)) ?? []

        if !swiftDataItems.isEmpty {
            testItems = swiftDataItems.map { item in
                let name = item.testName ?? item.medicationName ?? "Unknown Test"
                return BookableTest(
                    id: UUID(), prescriptionItemId: item.id,
                    testName: name, estimatedTurnaround: testTurnaround(for: name),
                    price: testPrice(for: name), urgency: .normal,
                    isSelected: false,
                    isAlreadyBooked: bookedTestNames.contains(name.lowercased())
                )
            }
            return
        }

        // 2. Fallback: use structured labTests from prescription
        guard !prescription.labTests.isEmpty else { return }

        testItems = prescription.labTests.map { test in
            let name = test.testName
            return BookableTest(
                id: UUID(), prescriptionItemId: test.id,
                testName: name, estimatedTurnaround: testTurnaround(for: name),
                price: testPrice(for: name), urgency: test.urgency,
                isSelected: false,
                isAlreadyBooked: bookedTestNames.contains(name.lowercased())
            )
        }
    }

    private func testTurnaround(for test: String) -> String {
        let lower = test.lowercased()
        if lower.contains("cbc") || lower.contains("blood count") { return "1-2 days" }
        if lower.contains("lipid") { return "1-2 days" }
        if lower.contains("hba1c") || lower.contains("hemoglobin") { return "3-5 days" }
        if lower.contains("thyroid") { return "2-3 days" }
        if lower.contains("liver") { return "2-3 days" }
        return "2-3 days"
    }

    private func testPrice(for test: String) -> Decimal {
        let lower = test.lowercased()
        if lower.contains("cbc") || lower.contains("blood count") { return 35.00 }
        if lower.contains("lipid") { return 45.00 }
        if lower.contains("hba1c") { return 55.00 }
        if lower.contains("thyroid") { return 65.00 }
        if lower.contains("liver") { return 50.00 }
        return 40.00
    }

    // MARK: - Stripe Payment

    @MainActor
    private func startPaymentAndBook() async {
        paymentErrorMessage = nil
        guard !selectedTests.isEmpty else { return }

        let patientId = auth.currentUserId ?? UUID()
        guard let accessToken = auth.currentAccessToken, !accessToken.isEmpty else {
            paymentErrorMessage = "Not signed in. Please sign in and try again."
            return
        }

        isCreatingBill = true
        defer { isCreatingBill = false }

        // 1. Build in-memory HMSLabTest records (status = .pending, paymentStatus = .pending)
        let isLabCollection = collectionType == .lab
        let now = Date()
        let labTests: [HMSLabTest] = selectedTests.map { test in
            HMSLabTest(
                id: UUID(),
                patientId: patientId,
                prescriptionId: prescription.id,
                prescriptionItemId: test.prescriptionItemId,
                prescribingDoctorId: prescription.doctorId,
                testName: test.testName,
                collectionType: collectionType,
                scheduledDate: selectedDate,
                timeSlot: selectedTimeSlot,
                homeAddress: collectionType == .home ? homeAddress : nil,
                sendToDoctor: sendToDoctor,
                estimatedTurnaround: test.estimatedTurnaround,
                status: isLabCollection ? .processing : .pending,
                paymentStatus: .pending,
                urgency: test.urgency,
                acceptedAt: isLabCollection ? now : nil,
                createdAt: now,
                updatedAt: now
            )
        }
        pendingLabTests = labTests

        // 2. Representative lab test for the bill (first in list)
        let repTest = labTests[0]

        // 3. Create bill via RPC
        let billId: UUID
        do {
            let billingService = try SupabaseBillingService(accessTokenProvider: { accessToken })
            billId = try await billingService.createLabBill(labTestId: repTest.id, patientId: patientId)
        } catch {
            paymentErrorMessage = "Could not create bill: \(error.localizedDescription)"
            return
        }

        // 4. Create Stripe PaymentIntent
        let clientSecret: String
        do {
            let billingService = try SupabaseBillingService(accessTokenProvider: { accessToken })
            let intentResponse = try await billingService.createStripePaymentIntent(billId: billId)
            clientSecret = intentResponse.clientSecret
        } catch {
            paymentErrorMessage = "Could not start payment: \(error.localizedDescription)"
            return
        }

        // 5. Present Stripe PaymentSheet
#if canImport(StripePaymentSheet)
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

#if canImport(StripePaymentSheet)
    @MainActor
    private func handlePaymentSheetResult(_ result: PaymentSheetResult) {
        switch result {
        case .completed:
            Task { await finishLabBooking() }
        case .canceled:
            paymentErrorMessage = "Payment canceled."
            pendingLabTests = []
        case .failed(let error):
            paymentErrorMessage = "Payment failed: \(error.localizedDescription)"
            pendingLabTests = []
        }
    }
#endif

    @MainActor
    private func finishLabBooking() async {
        guard !pendingLabTests.isEmpty else { return }
        defer { pendingLabTests = [] }

        guard let accessToken = auth.currentAccessToken else { return }

        for var labTest in pendingLabTests {
            // Save to Supabase (status=booked/processing, paymentStatus=paid)
            labTest.paymentStatus = .paid
            if let saved = try? await LabResultService.shared.saveLabTest(labTest, accessToken: accessToken) {
                labTest = saved
            }
            dataStore.labTests.append(labTest)

            // Confirm booked status in Supabase
            if let billingService = try? SupabaseBillingService(accessTokenProvider: { accessToken }) {
                try? await billingService.confirmLabTestBooked(labTestId: labTest.id)
            }
        }

        bookingResult = BookingResult(
            testsBooked: pendingLabTests.count,
            totalAmount: 300,
            transactionId: "STRIPE-LAB",
            scheduledDate: selectedDate,
            collectionType: collectionType
        )

        HapticService.success()
        withAnimation(.spring(response: 0.4)) { step = .confirmation }
    }
}

// MARK: - Preview

#Preview {
    LabTestBookingView(prescription: HMSPrescription.generateSamplePrescriptions().first!)
        .environmentObject(HMSDataStore())
        .environmentObject(AuthService())
        .environmentObject(PaymentService(database: MockDatabaseService()))
        .environmentObject(ConsentService(database: MockDatabaseService(), cryptoService: CryptoService()))
}
