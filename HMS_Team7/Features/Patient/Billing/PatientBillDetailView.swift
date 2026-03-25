import SwiftUI
import Combine

#if canImport(StripePaymentSheet)
import StripePaymentSheet
#endif

struct PatientBillDetailView: View {
    @EnvironmentObject var auth: AuthService
    let billId: UUID

    @StateObject private var model = PatientBillDetailViewModel()

    var body: some View {
        Group {
            if auth.currentAccessToken == nil {
                ContentUnavailableView(
                    "Sign in required",
                    systemImage: "person.crop.circle.badge.exclamationmark",
                    description: Text("Billing requires a Supabase session. Please sign out and sign in again (Patient: Google sign-in).")
                )
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        statusCard

                        itemsCard

                        totalCard

                        payCard
                    }
                    .padding(16)
                }
            }
        }
        .navigationTitle("Bill")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard auth.currentAccessToken != nil else { return }
            await model.load(accessToken: auth.currentAccessToken, billId: billId)
        }
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Status").font(.headline)
            if let bill = model.bill {
                Text(bill.status.rawValue.capitalized)
                    .font(.title3.bold())
                Text("Created \(bill.createdAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if model.isLoading {
                ProgressView()
            } else if let error = model.errorMessage {
                Text(error).foregroundStyle(.red)
            }
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private var itemsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Items").font(.headline)

            if model.items.isEmpty {
                Text("No items.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(model.items) { item in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.description).font(.subheadline.weight(.semibold))
                            Text("\(item.itemType.rawValue) • \(item.status.rawValue)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(model.money(item.totalPrice))
                                .font(.subheadline.monospacedDigit().weight(.semibold))
                            Text("\(item.quantity) × \(model.money(item.unitPrice))")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    Divider()
                }
            }
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private var totalCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Total (computed)").font(.headline)
            Text(model.money(model.total))
                .font(.title2.bold().monospacedDigit())
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private var payCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Payment").font(.headline)

            if let msg = model.paymentMessage {
                Text(msg)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Button {
                    Task { await model.startPayment(accessToken: auth.currentAccessToken, billId: billId) }
                } label: {
                    Text(model.isPaying ? "Starting…" : "Pay with card")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
#if canImport(StripePaymentSheet)
                .disabled(model.isPaying || model.isPresentingSheet || model.bill?.status == .paid || model.total <= 0)
#else
                .disabled(model.isPaying || model.bill?.status == .paid || model.total <= 0)
#endif
            }

#if !canImport(StripePaymentSheet)
            Text("StripePaymentSheet not available in this build. Add Stripe iOS SDK to enable payment UI.")
                .font(.caption2)
                .foregroundStyle(.secondary)
#endif
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }
}

@MainActor
final class PatientBillDetailViewModel: ObservableObject {
    @Published var bill: ConsultationBill?
    @Published var items: [ConsultationBillItem] = []
    @Published var total: Decimal = 0
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?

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
            bill = try await service.fetchBill(billId: billId)
            items = try await service.fetchBillItems(billId: billId)
            total = try await service.computeBillTotal(billId: billId)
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
            paymentMessage = "Payment processing. If this doesn’t update soon, pull to refresh."
        } catch {
            paymentMessage = "Waiting for confirmation failed: \(error.localizedDescription)"
        }
    }

    func money(_ value: Decimal) -> String {
        let number = NSDecimalNumber(decimal: value)
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = "USD"
        formatter.maximumFractionDigits = 2
        formatter.minimumFractionDigits = 2
        return formatter.string(from: number) ?? "$\(number)"
    }
}

