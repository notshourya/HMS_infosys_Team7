import SwiftUI
import Combine

#if canImport(StripePaymentSheet)
import StripePaymentSheet
#endif

struct PatientBillDetailView: View {
    @EnvironmentObject var auth: AuthService
    let billId: UUID

    @StateObject private var model = PatientBillDetailViewModel()

    private let accentColor: Color = .blue

    var body: some View {
        Group {
            if auth.currentAccessToken == nil {
                EmptyStateView(
                    icon: "person.crop.circle.badge.exclamationmark",
                    title: "Sign in required",
                    message: "Billing requires an active session."
                )
            } else if model.isLoading && model.bill == nil {
                ProgressView("Loading…").padding(.top, 60)
            } else if let error = model.errorMessage, model.bill == nil {
                EmptyStateView(
                    icon: "exclamationmark.triangle",
                    title: "Error",
                    message: error
                )
            } else {
                ScrollView {
                    VStack(spacing: 14) {
                        headerCard
                            .animateOnAppear(delay: 0)
                        if model.appointment != nil || model.invoice != nil {
                            bookingDetailsCard
                                .animateOnAppear(delay: 0.06)
                        }
                        itemsAndTotalCard
                            .animateOnAppear(delay: 0.12)
                        payCard
                            .animateOnAppear(delay: 0.24)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                }
                .background {
                    RadialGradient(
                        colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                        center: .top, startRadius: 10, endRadius: 1000
                    )
                    .ignoresSafeArea()
                }
            }
        }
        .navigationTitle(billTypeTitle)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard auth.currentAccessToken != nil else { return }
            await model.load(accessToken: auth.currentAccessToken, billId: billId)
        }
    }

    // MARK: - Header Card

    private var headerCard: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                // Icon badge — same circle pattern as PatientDashboardView / PatientAppointmentsView
                ZStack {
                    Circle()
                        .fill(statusColor.opacity(0.12))
                        .frame(width: 48, height: 48)
                    Image(systemName: "creditcard.fill")
                        .font(.title3)
                        .foregroundStyle(statusColor.gradient)
                        .accessibilityHidden(true)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(billTypeTitle)
                        .font(.headline)
                    if let bill = model.bill {
                        Text(bill.createdAt.formatted(.dateTime.day().month(.wide).year()))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                // Capsule badge — same style used in PatientDashboardView appointment card
                if let bill = model.bill {
                    Text(statusLabel(bill.status))
                        .font(.caption2.bold())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .foregroundStyle(statusColor)
                        .background(Capsule().fill(statusColor.opacity(0.12)))
                }
            }

            if let bill = model.bill {
                Divider().opacity(0.4)
                HStack(spacing: 16) {
                    Label(
                        bill.createdAt.formatted(.dateTime.hour().minute()),
                        systemImage: "clock"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    if let paidAt = model.invoice?.paidAt {
                        Spacer()
                        Label(
                            "Paid " + paidAt.formatted(.dateTime.day().month(.abbreviated).year().hour().minute()),
                            systemImage: "checkmark.circle.fill"
                        )
                        .font(.caption)
                        .foregroundStyle(.green)
                    }

                    Spacer()
                }
            }
        }
        .padding(16)
        .glassCard()
    }

    // MARK: - Booking Details Card

    @ViewBuilder
    private var bookingDetailsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "calendar.badge.checkmark")
                    .font(.subheadline)
                    .foregroundStyle(Color.teal.gradient)
                    .accessibilityHidden(true)
                Text("Booking Details")
                    .font(.headline.bold())
            }

            if let appt = model.appointment {
                Divider().opacity(0.4)

                // Doctor
                if let name = model.doctorName, !name.isEmpty {
                    infoRow(
                        icon: "stethoscope",
                        label: "Doctor",
                        value: name,
                        color: .blue
                    )
                }

                // Appointment Date
                infoRow(
                    icon: "calendar",
                    label: "Booked On",
                    value: appt.scheduledAt.formatted(.dateTime.day().month(.wide).year()),
                    color: .indigo
                )

                // Slot Time
                let slotStr = appt.timeSlot
                    ?? appt.scheduledAt.formatted(.dateTime.hour().minute())
                infoRow(
                    icon: "clock",
                    label: "Slot",
                    value: slotStr,
                    color: .orange
                )
            }

            if let inv = model.invoice {
                Divider().opacity(0.4)

                // Invoice number
                infoRow(
                    icon: "doc.text",
                    label: "Invoice #",
                    value: inv.invoiceNumber,
                    color: .purple
                )

                // Paid At
                infoRow(
                    icon: "checkmark.seal.fill",
                    label: "Paid At",
                    value: inv.paidAt.formatted(.dateTime.day().month(.abbreviated).year().hour().minute()),
                    color: .green
                )
            }
        }
        .padding(16)
        .glassCard()
    }

    // Reusable label-value row
    private func infoRow(icon: String, label: String, value: String, color: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(color.gradient)
                .frame(width: 20)
                .accessibilityHidden(true)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.trailing)
        }
    }

    // MARK: - Items + Total Card (unified)

    private var itemsAndTotalCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "list.bullet.rectangle")
                    .font(.subheadline)
                    .foregroundStyle(accentColor.gradient)
                    .accessibilityHidden(true)
                Text("Items")
                    .font(.headline.bold())
            }

            if model.items.isEmpty && !model.isLoading {
                Text("No items.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { Divider() }

                    HStack(alignment: .top, spacing: 12) {
                        Text(itemTypeLabel(item.itemType))
                            .font(.caption2.bold())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .foregroundStyle(itemTypeColor(item.itemType))
                            .background(Capsule().fill(itemTypeColor(item.itemType).opacity(0.12)))

                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.description)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text("\(item.quantity) × \(model.money(item.unitPrice))")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Text(model.money(item.totalPrice))
                            .font(.subheadline.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.primary)
                    }
                }
            }

            // Total — merged at the bottom of the same card
            Rectangle()
                .fill(.separator)
                .frame(height: 1)
                .padding(.horizontal, -16) // bleed to card edges

            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Total")
                        .font(.title3.bold())
                    Text("All items combined")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(model.money(model.total))
                    .font(.largeTitle.bold().monospacedDigit())
                    .foregroundStyle(accentColor.gradient)
            }
        }
        .padding(16)
        .glassCard()
    }

    // MARK: - Pay Card — hidden when bill is paid or locked

    @ViewBuilder
    private var payCard: some View {
        // Constraint: hide Payment section when bill is paid
        if let bill = model.bill, bill.status != .paid, bill.status != .locked {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: "creditcard")
                        .font(.subheadline)
                        .foregroundStyle(accentColor.gradient)
                        .accessibilityHidden(true)
                    Text("Payment")
                        .font(.headline.bold())
                }

                if let msg = model.paymentMessage {
                    Text(msg)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Button {
                    Task { await model.startPayment(accessToken: auth.currentAccessToken, billId: billId) }
                } label: {
                    Text(model.isPaying ? "Starting…" : "Pay with card")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(accentColor)
#if canImport(StripePaymentSheet)
                .disabled(model.isPaying || model.isPresentingSheet || model.total <= 0)
#else
                .disabled(model.isPaying || model.total <= 0)
#endif

#if !canImport(StripePaymentSheet)
                Text("StripePaymentSheet not available in this build.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
#endif
            }
            .padding(16)
            .glassCard()
        }
    }

    // MARK: - Helpers

    private var billTypeTitle: String {
        switch model.items.first?.itemType.rawValue {
        case "lab_test":     "Lab Test"
        case "consultation": "Appointment"
        case "medicine":     "Medication"
        default:             "Bill"
        }
    }

    private var statusColor: Color {
        guard let bill = model.bill else { return .orange }
        return switch bill.status {
        case .paid:             .green
        case .open, .locked:   .orange
        case .cancelled:        .red
        }
    }

    private func statusLabel(_ status: ConsultationBill.Status) -> String {
        switch status {
        case .paid:      "Paid ✓"
        case .open:      "Pending"
        case .locked:    "Pending"
        case .cancelled: "Cancelled"
        }
    }

    private func itemTypeLabel(_ type: ConsultationBillItem.ItemType) -> String {
        switch type.rawValue {
        case "lab_test":     "Lab Test"
        case "consultation": "Appointment"
        case "medicine":     "Medicine"
        default:             type.rawValue
        }
    }

    private func itemTypeColor(_ type: ConsultationBillItem.ItemType) -> Color {
        switch type.rawValue {
        case "lab_test":     .purple
        case "consultation": .blue
        case "medicine":     .teal
        default:             .secondary
        }
    }
}

// MARK: - ViewModel (untouched)

@MainActor
final class PatientBillDetailViewModel: ObservableObject {
    @Published var bill: ConsultationBill?
    @Published var items: [ConsultationBillItem] = []
    @Published var total: Decimal = 0
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?

    // Enriched detail fields
    @Published var appointment: BillAppointmentBrief?
    @Published var invoice: ConsultationInvoice?
    @Published var doctorName: String?

    @Published var isPaying: Bool = false
    @Published var paymentMessage: String?

#if canImport(StripePaymentSheet)
    @Published var paymentSheet: PaymentSheet?
    @Published var isPresentingSheet: Bool = false
#endif

    private var currentAccessToken: String?
    private var currentBillId: UUID?

    func load(accessToken: String?, billId: UUID) async {
        guard let accessToken else {
            bill = nil
            items = []
            total = 0
            errorMessage = nil
            return
        }

        currentAccessToken = accessToken
        currentBillId = billId

        isLoading = true
        defer { isLoading = false }

        do {
            let service = try SupabaseBillingService(accessTokenProvider: { accessToken })
            bill  = try await service.fetchBill(billId: billId)
            items = try await service.fetchBillItems(billId: billId)
            total = try await service.computeBillTotal(billId: billId)

            // Fetch appointment brief (doctor name + slot)
            if let consultationId = bill?.consultationId {
                appointment = try? await service.fetchAppointmentBrief(appointmentId: consultationId)
                // Resolve doctor name from profiles using doctorId
                if let doctorId = appointment?.doctorId {
                    doctorName = try? await service.fetchDoctorName(byId: doctorId)
                }
            }

            // Fetch invoice (paidAt) only when bill is paid
            if bill?.status == .paid {
                invoice = try? await service.fetchInvoice(billId: billId)
            }

            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func startPayment(accessToken: String?, billId: UUID) async {
        guard let accessToken else {
            paymentMessage = "You must be signed in."
            return
        }
        guard let publishableKey = StripeClientConfig.publishableKey, !publishableKey.isEmpty else {
            paymentMessage = "Missing STRIPE_PUBLISHABLE_KEY in app config."
            return
        }

        currentAccessToken = accessToken
        currentBillId = billId

        isPaying = true
        defer { isPaying = false }
        paymentMessage = "Creating payment intent…"

        do {
            let service = try SupabaseBillingService(accessTokenProvider: { accessToken })
            let response = try await service.createStripePaymentIntent(billId: billId)

#if canImport(StripePaymentSheet)
            STPAPIClient.shared.publishableKey = publishableKey
            var configuration = PaymentSheet.Configuration()
            configuration.merchantDisplayName = "HMS"

            paymentSheet = PaymentSheet(paymentIntentClientSecret: response.clientSecret, configuration: configuration)
            paymentMessage = "Presenting PaymentSheet…"
            if let sheet = paymentSheet {
                presentPaymentSheet(sheet)
            }
#else
            paymentMessage = "Created Stripe client secret, but StripePaymentSheet SDK is not linked."
#endif

            // Refresh current total/bill status after locking.
            await load(accessToken: accessToken, billId: billId)
        } catch {
            paymentMessage = error.localizedDescription
        }
    }

#if canImport(StripePaymentSheet)
    func presentPaymentSheet(_ sheet: PaymentSheet) {
        guard let root = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)?.rootViewController else {
            paymentMessage = "Unable to present payment UI."
            return
        }

        isPresentingSheet = true
        sheet.present(from: root) { result in
            Task { @MainActor in
                self.isPresentingSheet = false
                switch result {
                case .completed:
                    self.paymentMessage = "Payment submitted. Waiting for webhook confirmation…"
                    await self.waitForPaidStatus()
                case .canceled:
                    self.paymentMessage = "Payment canceled."
                case .failed(let error):
                    self.paymentMessage = "Payment failed: \(error.localizedDescription)"
                }
            }
        }
    }
#endif

    private func waitForPaidStatus(timeoutSeconds: TimeInterval = 30, pollEverySeconds: TimeInterval = 2) async {
        guard let accessToken = currentAccessToken, let billId = currentBillId else { return }
        let start = Date()

        do {
            let service = try SupabaseBillingService(accessTokenProvider: { accessToken })
            while Date().timeIntervalSince(start) < timeoutSeconds {
                if let latest = try await service.fetchBill(billId: billId) {
                    bill = latest
                    if latest.status == .paid {
                        paymentMessage = "Payment confirmed. Invoice generated."
                        await load(accessToken: accessToken, billId: billId)
                        return
                    }
                }
                try await Task.sleep(nanoseconds: UInt64(pollEverySeconds * 1_000_000_000))
            }
            paymentMessage = "Payment processing. If this doesn't update soon, pull to refresh."
        } catch {
            paymentMessage = "Waiting for confirmation failed: \(error.localizedDescription)"
        }
    }

    func money(_ value: Decimal) -> String {
        let number = NSDecimalNumber(decimal: value)
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 2
        formatter.minimumFractionDigits = 2
        return "₹" + (formatter.string(from: number) ?? "\(number)")
    }
}
