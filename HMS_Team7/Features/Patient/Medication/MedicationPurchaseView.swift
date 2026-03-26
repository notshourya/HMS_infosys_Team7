//
//  MedicationPurchaseView.swift
//  HMS
//
//  Hospital Management System — Controlled Medication Purchase Flow
//
//  Prescription-only purchases with quantity constraints.
//  Flow: Select Prescription → Review Items → Adjust Quantities → Cart → Payment → Confirmation
//

import SwiftUI
import SwiftData
#if canImport(StripePaymentSheet)
import StripePaymentSheet
#endif

// MARK: - Medication Purchase View

struct MedicationPurchaseView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var paymentService: PaymentService
    @EnvironmentObject var inventoryService: InventoryService
    @EnvironmentObject var reminderService: ReminderService
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    let prescription: HMSPrescription

    @State private var step: PurchaseStep = .selectItems
    @State private var prescriptionItems: [PurchaseItem] = []
    @State private var paymentCard = DummyPaymentCard.testCard
    @State private var isProcessing = false
    @State private var purchaseResult: PurchaseResult?
    @State private var errorMessage: String?
    @State private var showError = false

    // Stripe payment state
    @State private var isCreatingBill = false
    @State private var paymentErrorMessage: String?
    @State private var showPaymentSheet = false
#if canImport(StripePaymentSheet)
    @State private var paymentSheetTrigger: PaymentSheet?
#endif

    private let accentColor: Color = .blue

    enum PurchaseStep: Int, CaseIterable {
        case selectItems = 0
        case cart = 1
        case payment = 2
        case confirmation = 3

        var title: String {
            switch self {
            case .selectItems: "Select Medications"
            case .cart: "Review Cart"
            case .payment: "Payment"
            case .confirmation: "Confirmation"
            }
        }
    }

    struct PurchaseItem: Identifiable {
        let id: UUID
        let prescriptionItemId: UUID
        let name: String
        let dosage: String
        let frequency: String
        let frequencyPerDay: Int
        let durationDays: Int
        let prescribedTotal: Int
        let alreadyOrdered: Int
        let remainingAllowed: Int
        let unitPrice: Decimal
        var selectedQuantity: Int
        let inventoryItem: InventoryItem?
        let availableStock: Int

        var subtotal: Decimal { unitPrice * Decimal(selectedQuantity) }
        var isAvailable: Bool { inventoryItem != nil && availableStock >= selectedQuantity }
        var purchasedDays: Int {
            guard frequencyPerDay > 0 else { return 0 }
            return selectedQuantity / frequencyPerDay
        }
    }

    struct PurchaseResult {
        let ordersCreated: Int
        let totalAmount: Decimal
        let transactionIds: [String]
        let remindersUpdated: Int
    }

    // MARK: - Computed

    private var isExpired: Bool {
        prescription.validUntil < Date()
    }

    private var cartItems: [PurchaseItem] {
        prescriptionItems.filter { $0.selectedQuantity > 0 }
    }

    private var cartTotal: Decimal {
        cartItems.reduce(0) { $0 + $1.subtotal }
    }

    private var canProceedToCart: Bool {
        !cartItems.isEmpty
    }

    private var isPayButtonDisabled: Bool {
        cartItems.isEmpty || isCreatingBill || isProcessing
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            ZStack {
                RadialGradient(colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                               center: .top, startRadius: 10, endRadius: 1000)
                    .ignoresSafeArea()

                if isExpired {
                    expiredView
                } else {
                    VStack(spacing: 0) {
                        progressBar
                        stepContent
                    }
                }
            }
            .navigationTitle("Purchase Medication")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if step == .selectItems || step == .confirmation {
                        Button("Close") { dismiss() }
                    } else {
                        Button("Back") { withAnimation(.spring(response: 0.4)) { step = PurchaseStep(rawValue: step.rawValue - 1)! } }
                    }
                }
            }
            .alert("Error", isPresented: $showError) {
                Button("OK") { }
            } message: {
                Text(errorMessage ?? "An error occurred.")
            }
            .task { loadPrescriptionItems() }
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
            ForEach(PurchaseStep.allCases, id: \.rawValue) { s in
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

    // MARK: - Expired View

    private var expiredView: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 64))
                .foregroundStyle(.orange.gradient)
                .accessibilityHidden(true)
            Text("Prescription Expired")
                .font(.title2.bold())
            Text("This prescription expired on \(prescription.validUntil.mediumDateString). Please book a follow-up appointment to get a new prescription.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            Button {
                dismiss()
            } label: {
                HStack {
                    Image(systemName: "calendar.badge.plus")
                    Text("Book Follow-Up")
                }
                .frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .buttonStyle(.glassProminent)
            .tint(accentColor.gradient)
            .padding(.horizontal, 20)
            Spacer()
        }
    }

    // MARK: - Step Content

    @ViewBuilder
    private var stepContent: some View {
        switch step {
        case .selectItems: selectItemsView
        case .cart: cartView
        case .payment: paymentView
        case .confirmation: confirmationView
        }
    }

    // MARK: - Step 1: Select Items

    private var selectItemsView: some View {
        ScrollView {
            VStack(spacing: 16) {
                // Prescription header
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "doc.text.fill")
                            .foregroundStyle(accentColor.gradient)
                        Text("Prescription v\(prescription.version)")
                            .font(.headline)
                        Spacer()
                        Text("Valid until \(prescription.validUntil.mediumDateString)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let doctor = dataStore.doctor(for: prescription.doctorId) {
                        Text("Dr. \(doctor.name)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(16)
                .glassCard()
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0.05)

                if prescriptionItems.isEmpty {
                    EmptyStateView(icon: "pills.fill", title: "No Medications", message: "No purchasable medication items found in this prescription.")
                        .padding(.top, 30)
                } else {
                    ForEach(Array(prescriptionItems.enumerated()), id: \.element.id) { index, item in
                        purchaseItemCard(item, index: index)
                            .animateOnAppear(delay: 0.1 + Double(index) * 0.05)
                    }

                    // Pay button (Stripe)
                    VStack(spacing: 8) {
                        Button {
                            Task { await startPaymentAndBuy() }
                        } label: {
                            HStack {
                                if isCreatingBill {
                                    ProgressView().tint(.white)
                                } else {
                                    Image(systemName: "creditcard.fill")
                                }
                                Text(isCreatingBill ? "Preparing payment…" : "Pay ₹\(cartTotal.formatted())")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .controlSize(.large)
                        .buttonStyle(.glassProminent)
                        .tint(Color.green)
                        .disabled(isPayButtonDisabled)
                        .padding(.horizontal, 20)
                        .padding(.top, 8)

                        if let paymentErrorMessage {
                            Text(paymentErrorMessage)
                                .font(.caption)
                                .foregroundStyle(.red)
                                .padding(.horizontal, 20)
                        }
                    }
                }

                Spacer(minLength: 40)
            }
            .padding(.top, 10)
        }
    }

    @ViewBuilder
    private func purchaseItemCard(_ item: PurchaseItem, index: Int) -> some View {
        let binding = Binding<Int>(
            get: { prescriptionItems[index].selectedQuantity },
            set: { prescriptionItems[index].selectedQuantity = $0 }
        )

        VStack(spacing: 0) {
            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(accentColor.opacity(0.15)).frame(width: 48, height: 48)
                    Image(systemName: "pills.fill").font(.title3).foregroundStyle(accentColor.gradient)
                }
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    Text(item.name)
                        .font(.headline)
                    Text("\(item.dosage) • \(item.frequency)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        Text("Prescribed: \(item.prescribedTotal)")
                        Text("•")
                        Text("Ordered: \(item.alreadyOrdered)")
                        Text("•")
                        Text("Remaining: \(item.remainingAllowed)")
                            .foregroundStyle(item.remainingAllowed > 0 ? .green : .red)
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(16)

            if item.remainingAllowed > 0 {
                Divider()

                VStack(spacing: 12) {

                    HStack {
                        Text("Quantity:")
                            .font(.subheadline.bold())

                        Spacer()

                        HStack(spacing: 16) {
                            Button {
                                if binding.wrappedValue > 0 { binding.wrappedValue -= 1 }
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(binding.wrappedValue > 0 ? accentColor.gradient : Color.gray.gradient)
                            }
                            .disabled(binding.wrappedValue == 0)

                            Text("\(binding.wrappedValue)")
                                .font(.title3.bold().monospacedDigit())
                                .frame(minWidth: 36)
                                .contentTransition(.numericText())

                            Button {
                                if binding.wrappedValue < item.remainingAllowed { binding.wrappedValue += 1 }
                            } label: {
                                Image(systemName: "plus.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(binding.wrappedValue < item.remainingAllowed ? accentColor.gradient : Color.gray.gradient)
                            }
                            .disabled(binding.wrappedValue >= item.remainingAllowed)
                        }
                    }

                    // Price
                    HStack {
                        Text("Unit price: ₹\(item.unitPrice.formatted())")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        if binding.wrappedValue > 0 {
                            Text("₹\((item.unitPrice * Decimal(binding.wrappedValue)).formatted())")
                                .font(.subheadline.bold())
                                .foregroundStyle(accentColor)
                        }
                    }

                    // Duration info
                    if binding.wrappedValue > 0 && item.frequencyPerDay > 0 {
                        let days = binding.wrappedValue / max(item.frequencyPerDay, 1)
                        HStack {
                            Image(systemName: "calendar.badge.clock")
                                .font(.caption)
                            Text("Covers \(days) day\(days == 1 ? "" : "s") of medication")
                                .font(.caption)
                            Spacer()
                        }
                        .foregroundStyle(.teal)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            } else {
                Divider()
                HStack {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text("Full quantity already ordered")
                        .font(.caption.bold())
                        .foregroundStyle(.green)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
        .glassCard()
        .padding(.horizontal, 20)
    }

    // MARK: - Step 2: Cart Review

    private var cartView: some View {
        ScrollView {
            VStack(spacing: 16) {
                SectionHeader(title: "Order Summary", icon: "cart.fill")
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0.05)

                ForEach(Array(cartItems.enumerated()), id: \.element.id) { index, item in
                    HStack(spacing: 14) {
                        Image(systemName: "pills.fill")
                            .font(.title3)
                            .foregroundStyle(accentColor.gradient)
                            .frame(width: 36)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.name)
                                .font(.headline)
                            Text("Qty: \(item.selectedQuantity) × ₹\(item.unitPrice.formatted())")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if item.frequencyPerDay > 0 {
                                Text("Covers \(item.purchasedDays) day\(item.purchasedDays == 1 ? "" : "s")")
                                    .font(.caption2)
                                    .foregroundStyle(.teal)
                            }
                        }
                        Spacer()
                        Text("$\(item.subtotal.formatted())")
                            .font(.headline.monospacedDigit())
                    }
                    .padding(14)
                    .glassCard()
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0.1 + Double(index) * 0.05)
                }

                // Total
                HStack {
                    Text("Total")
                        .font(.title3.bold())
                    Spacer()
                    Text("₹\(cartTotal.formatted())")
                        .font(.title2.bold().monospacedDigit())
                        .foregroundStyle(accentColor)
                }
                .padding(16)
                .glassCard()
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0.2)

                // Reminder auto-link info
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "bell.badge.fill")
                            .foregroundStyle(.orange.gradient)
                        Text("Reminder Auto-Link")
                            .font(.subheadline.bold())
                    }
                    Text("Medication reminders will be automatically adjusted based on purchased quantities.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(14)
                .glassCard()
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0.25)

                // Proceed to payment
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
                .padding(.top, 8)

                Spacer(minLength: 40)
            }
            .padding(.top, 10)
        }
    }

    // MARK: - Step 3: Payment

    private var paymentView: some View {
        ScrollView {
            VStack(spacing: 20) {
                SectionHeader(title: "Payment Details", icon: "creditcard.fill")
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0.05)

                // Card form
                VStack(spacing: 14) {
                    FloatingTextField(icon: "person.fill", placeholder: "Cardholder Name", text: $paymentCard.cardholderName, accentColor: accentColor)
                    FloatingTextField(icon: "creditcard", placeholder: "Card Number", text: $paymentCard.cardNumber, accentColor: accentColor)
                    HStack(spacing: 12) {
                        FloatingTextField(icon: "calendar", placeholder: "MM/YY", text: .constant("\(paymentCard.expiryMonth)/\(paymentCard.expiryYear)"), accentColor: accentColor)
                        FloatingTextField(icon: "lock.fill", placeholder: "CVV", text: $paymentCard.cvv, accentColor: accentColor)
                    }
                }
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0.1)

                // Amount summary
                VStack(spacing: 8) {
                    HStack {
                        Text("Items")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(cartItems.count) medication\(cartItems.count == 1 ? "" : "s")")
                    }
                    .font(.subheadline)
                    Divider()
                    HStack {
                        Text("Total Amount")
                            .font(.headline)
                        Spacer()
                        Text("₹\(cartTotal.formatted())")
                            .font(.title3.bold().monospacedDigit())
                            .foregroundStyle(accentColor)
                    }
                }
                .padding(16)
                .glassCard()
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0.15)

                // Dummy payment notice
                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(.teal)
                    Text("This is a simulated payment. No real transactions occur.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0.2)

                // Pay button
                Button {
                    Task { await processPayment() }
                } label: {
                    HStack {
                        if isProcessing {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: "checkmark.shield.fill")
                        }
                        Text(isProcessing ? "Processing..." : "Pay ₹\(cartTotal.formatted())")
                    }
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .buttonStyle(.glassProminent)
                .tint(Color.green)
                .disabled(isProcessing || !paymentCard.isValid)
                .padding(.horizontal, 20)
                .padding(.top, 8)

                Spacer(minLength: 40)
            }
            .padding(.top, 10)
        }
    }

    // MARK: - Step 4: Confirmation

    private var confirmationView: some View {
        ScrollView {
            VStack(spacing: 24) {
                Spacer(minLength: 40)

                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 72))
                    .foregroundStyle(.green.gradient)
                    .animateOnAppear(delay: 0.1)

                VStack(spacing: 8) {
                    Text("Order Placed!")
                        .font(.title.bold())
                    Text("Your medication order has been sent to the pharmacy.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .animateOnAppear(delay: 0.2)

                if let result = purchaseResult {
                    VStack(spacing: 12) {
                        confirmRow(label: "Orders Created", value: "\(result.ordersCreated)")
                        confirmRow(label: "Total Paid", value: "₹\(result.totalAmount.formatted())")
                        confirmRow(label: "Reminders Updated", value: "\(result.remindersUpdated)")
                        ForEach(result.transactionIds, id: \.self) { txn in
                            confirmRow(label: "Transaction", value: txn)
                        }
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
                        Text("Reminders have been auto-adjusted based on your purchase.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 8) {
                        Image(systemName: "shippingbox.fill")
                            .foregroundStyle(.teal.gradient)
                        Text("The pharmacy will process your order shortly.")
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
    private func confirmRow(label: String, value: String) -> some View {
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

    private func loadPrescriptionItems() {
        let prescriptionId = prescription.id

        // 1. Try SwiftData first
        let descriptor = FetchDescriptor<PrescriptionItem>(
            predicate: #Predicate<PrescriptionItem> { $0.prescriptionId == prescriptionId && $0.itemType == "medication" }
        )
        let swiftDataItems = (try? modelContext.fetch(descriptor)) ?? []

        // Helper: resolve price from catalog (cached), falling back to dummyPrice
        let resolvePrice: (String, [CatalogMedication]) -> Decimal = { name, catalog in
            if let match = catalog.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }),
               let price = match.price { return price }
            return self.dummyPrice(for: name)
        }

        if !swiftDataItems.isEmpty {
            // Fetch catalog prices asynchronously then rebuild items
            Task {
                guard let token = auth.currentAccessToken else { return }
                let catalog = await MedicationCatalogService.shared.catalog(accessToken: token)
                prescriptionItems = swiftDataItems.map { item in
                    let name = item.medicationName ?? "Unknown"
                    let totalQuantity = item.totalQuantity ?? 0
                    let alreadyOrdered = dataStore.medicationOrders
                        .filter { $0.prescriptionId == prescriptionId && $0.medicationName == name }
                        .reduce(0) { $0 + $1.quantityOrdered }
                    let remaining = max(0, totalQuantity - alreadyOrdered)
                    let invCheck = inventoryService.checkAvailability(medicationName: name, quantity: remaining)
                    let stock = invCheck.item?.stockQuantity ?? 0
                    return PurchaseItem(
                        id: UUID(), prescriptionItemId: item.id, name: name,
                        dosage: item.dosage ?? "", frequency: item.frequency ?? "",
                        frequencyPerDay: item.frequencyPerDay ?? 1, durationDays: item.durationDays ?? 0,
                        prescribedTotal: totalQuantity, alreadyOrdered: alreadyOrdered,
                        remainingAllowed: remaining, unitPrice: resolvePrice(name, catalog),
                        selectedQuantity: 0, inventoryItem: invCheck.item, availableStock: stock
                    )
                }
            }
            return
        }

        // 2. Fallback: use structured medications from prescription
        guard !prescription.medications.isEmpty else { return }

        Task {
            guard let token = auth.currentAccessToken else { return }
            let catalog = await MedicationCatalogService.shared.catalog(accessToken: token)
            prescriptionItems = prescription.medications.map { med in
                let name = med.medicationName
                let dosage = med.dosage
                let frequency = med.frequency
                let durationDays = med.durationDays ?? 0
                let quantity = med.totalQuantity ?? 0
                let freqPerDay = parseFrequencyPerDay(frequency)

                let alreadyOrdered = dataStore.medicationOrders
                    .filter { $0.prescriptionId == prescriptionId && $0.medicationName == name }
                    .reduce(0) { $0 + $1.quantityOrdered }
                let remaining = max(0, quantity - alreadyOrdered)
                let invCheck = inventoryService.checkAvailability(medicationName: name, quantity: remaining)
                let stock = invCheck.item?.stockQuantity ?? 0

                return PurchaseItem(
                    id: UUID(), prescriptionItemId: UUID(), name: name,
                    dosage: dosage, frequency: frequency,
                    frequencyPerDay: freqPerDay, durationDays: durationDays,
                    prescribedTotal: quantity, alreadyOrdered: alreadyOrdered,
                    remainingAllowed: remaining, unitPrice: resolvePrice(name, catalog),
                    selectedQuantity: 0, inventoryItem: invCheck.item, availableStock: stock
                )
            }
        }
    }

    private func parseFrequencyPerDay(_ frequency: String) -> Int {
        let lower = frequency.lowercased()
        if lower.contains("twice") || lower.contains("2") { return 2 }
        if lower.contains("three") || lower.contains("3") { return 3 }
        if lower.contains("four") || lower.contains("4") { return 4 }
        return 1
    }

    private func dummyPrice(for medication: String) -> Decimal {
        let name = medication.lowercased()
        if name.contains("amoxicillin") { return 1.25 }
        if name.contains("metformin") { return 0.85 }
        if name.contains("lisinopril") { return 1.50 }
        if name.contains("ibuprofen") { return 0.60 }
        if name.contains("omeprazole") { return 1.75 }
        return 1.00
    }

    // MARK: - Stripe Payment

    @MainActor
    private func startPaymentAndBuy() async {
        paymentErrorMessage = nil
        guard !cartItems.isEmpty else { return }

        let patientId = auth.currentUserId ?? UUID()
        guard let accessToken = auth.currentAccessToken, !accessToken.isEmpty else {
            paymentErrorMessage = "Not signed in. Please sign in and try again."
            return
        }

        isCreatingBill = true
        defer { isCreatingBill = false }

        // 1. Build bill items
        let billItems: [MedicationBillItem] = cartItems.map { item in
            MedicationBillItem(
                referenceId: item.prescriptionItemId,
                description: item.name,
                quantity: item.selectedQuantity,
                unitPrice: item.unitPrice
            )
        }

        // 2. Create bill via RPC
        let billId: UUID
        do {
            let billingService = try SupabaseBillingService(accessTokenProvider: { accessToken })
            billId = try await billingService.createMedicationBill(
                prescriptionId: prescription.id,
                patientId: patientId,
                items: billItems
            )
        } catch {
            paymentErrorMessage = "Could not create bill: \(error.localizedDescription)"
            return
        }

        // 3. Create Stripe PaymentIntent
        let clientSecret: String
        do {
            let billingService = try SupabaseBillingService(accessTokenProvider: { accessToken })
            let intentResponse = try await billingService.createStripePaymentIntent(billId: billId)
            clientSecret = intentResponse.clientSecret
        } catch {
            paymentErrorMessage = "Could not start payment: \(error.localizedDescription)"
            return
        }

        // 4. Present PaymentSheet via SwiftUI modifier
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
            Task { await finishPurchase() }
        case .canceled:
            paymentErrorMessage = "Payment canceled."
        case .failed(let error):
            paymentErrorMessage = "Payment failed: \(error.localizedDescription)"
        }
    }
#endif

    @MainActor
    private func finishPurchase() async {
        // Update local dataStore to reflect the purchase
        var remindersUpdated = 0
        let patientId = auth.currentUserId ?? UUID()

        for item in cartItems {
            // Add medication order to dataStore
            let order = MedicationOrder(
                id: UUID(),
                prescriptionId: prescription.id,
                patientId: patientId,
                medicationName: item.name,
                quantityOrdered: item.selectedQuantity,
                paymentStatus: .paid,
                orderStatus: .placed,
                createdAt: Date(),
                updatedAt: Date()
            )
            dataStore.medicationOrders.append(order)

            // Update inventory
            if let invItem = item.inventoryItem,
               let idx = dataStore.inventory.firstIndex(where: { $0.id == invItem.id }) {
                dataStore.inventory[idx].stockQuantity -= item.selectedQuantity
            }

            // Auto-adjust reminders
            remindersUpdated += adjustReminders(for: item)
        }

        purchaseResult = PurchaseResult(
            ordersCreated: cartItems.count,
            totalAmount: cartTotal,
            transactionIds: [],
            remindersUpdated: remindersUpdated
        )

        HapticService.success()
        withAnimation(.spring(response: 0.4)) { step = .confirmation }
    }

    // MARK: - Payment Processing (legacy dummy — kept for reference, not called by Stripe flow)

    private func processPayment() async {
        isProcessing = true
        defer { isProcessing = false }

        var transactionIds: [String] = []
        var remindersUpdated = 0

        for item in cartItems {
            // 1. Create medication order
            let order = MedicationOrder(
                id: UUID(),
                prescriptionId: prescription.id,
                patientId: auth.currentUserId ?? UUID(),
                medicationName: item.name,
                quantityOrdered: item.selectedQuantity,
                paymentStatus: .pending,
                orderStatus: .placed,
                createdAt: Date(),
                updatedAt: Date()
            )

            // 2. Process payment via PaymentService
            if let invItem = item.inventoryItem {
                do {
                    let result = try await paymentService.processMedicationPayment(
                        card: paymentCard,
                        order: order,
                        amount: item.subtotal,
                        inventoryItemId: invItem.id
                    )
                    transactionIds.append(result.transactionId)

                    // 3. Add order to dataStore
                    var paidOrder = order
                    paidOrder.paymentStatus = PaymentStatus.paid
                    paidOrder.orderStatus = OrderStatus.placed
                    dataStore.medicationOrders.append(paidOrder)

                    // 4. Update inventory in dataStore
                    if let idx = dataStore.inventory.firstIndex(where: { $0.id == invItem.id }) {
                        dataStore.inventory[idx].stockQuantity -= item.selectedQuantity
                    }

                    // 5. Auto-link reminders — adjust end date based on purchase
                    remindersUpdated += adjustReminders(for: item)

                } catch {
                    errorMessage = error.localizedDescription
                    showError = true
                    return
                }
            }
        }

        // 6. Create billing records in dataStore
        let totalAmount = cartTotal

        purchaseResult = PurchaseResult(
            ordersCreated: cartItems.count,
            totalAmount: totalAmount,
            transactionIds: transactionIds,
            remindersUpdated: remindersUpdated
        )

        HapticService.success()

        withAnimation(.spring(response: 0.4)) {
            step = .confirmation
        }
    }

    /// Auto-adjust medication reminders based on purchased quantity
    private func adjustReminders(for item: PurchaseItem) -> Int {
        var updated = 0
        let matchingReminders = dataStore.reminders.indices.filter { idx in
            dataStore.reminders[idx].prescriptionItemId == item.prescriptionItemId &&
            dataStore.reminders[idx].type == .medication
        }

        for idx in matchingReminders {
            // Update purchased quantity
            dataStore.reminders[idx].purchasedQuantity += item.selectedQuantity

            // Recalculate end date
            let totalPurchased = dataStore.reminders[idx].purchasedQuantity
            let freqPerDay = max(item.frequencyPerDay, 1)
            let purchasedDays = totalPurchased / freqPerDay
            let newEndDate = Calendar.current.date(
                byAdding: .day,
                value: purchasedDays,
                to: dataStore.reminders[idx].startDate
            ) ?? dataStore.reminders[idx].endDate

            dataStore.reminders[idx].endDate = newEndDate
            updated += 1
        }

        return updated
    }
}

// MARK: - Preview

#Preview {
    MedicationPurchaseView(prescription: HMSPrescription.generateSamplePrescriptions().first!)
        .environmentObject(HMSDataStore())
        .environmentObject(AuthService())
        .environmentObject(PaymentService(database: MockDatabaseService()))
        .environmentObject(InventoryService(database: MockDatabaseService()))
        .environmentObject(ReminderService(database: MockDatabaseService()))
}
