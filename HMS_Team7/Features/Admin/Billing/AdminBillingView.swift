//
//  AdminBillingView.swift
//  HMS_Team7
//
//  Admin invoice list powered by invoices + embedded bill/profile data.
//

import SwiftUI
import os

// MARK: - Display model

struct AdminBillingInvoice: Identifiable, Sendable {
    let invoiceId: UUID
    let invoiceNumber: String
    let patientName: String
    let patientId: UUID
    let billStatus: ConsultationBill.Status
    let finalAmount: Decimal
    let createdAt: Date
    let itemsSnapshotJSON: [AnyCodable]

    var id: UUID { invoiceId }
}

// MARK: - ViewModel

@MainActor
@Observable
final class AdminBillingViewModel { 
    var invoices: [AdminBillingInvoice] = []
    var isLoading = false
    var error: String?
    var totalRevenue: Decimal = 0
    var pendingCount = 0
    var transactionCount = 0

    private static let logger = Logger(subsystem: "HMS", category: "AdminBilling")

    func load(accessToken: String?) async {
        guard !isLoading else { return }
        guard let token = accessToken, !token.isEmpty else {
            error = "Not signed in."
            return
        }
        isLoading = true
        error = nil
        defer { isLoading = false }

        do {
            let svc = try SupabaseBillingService(accessTokenProvider: { token })
            let fetchedInvoices = try await svc.fetchAdminInvoices()
            invoices = fetchedInvoices
            totalRevenue = fetchedInvoices.reduce(0) { $0 + $1.finalAmount }
            pendingCount = fetchedInvoices.filter { $0.billStatus == .open }.count
            transactionCount = fetchedInvoices.filter { $0.billStatus == .paid }.count
        } catch {
            self.error = error.localizedDescription
            Self.logger.error("[AdminBillingVM] \(error.localizedDescription, privacy: .public)")
        }
    }
}

// MARK: - View

struct AdminBillingView: View {
    @EnvironmentObject var auth: AuthService

    @State private var vm = AdminBillingViewModel()

    private let accentColor: Color = .teal

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {


                    // ── Stats Card ─────────────────────────────────────────
                    HStack(spacing: 0) {
                        statCell(label: "Revenue",      value: "₹\(formattedRevenue)", color: .green)
                        Divider().frame(height: 40)
                        statCell(label: "Pending",      value: "\(vm.pendingCount)",     color: .orange)
                        Divider().frame(height: 40)
                        statCell(label: "Transactions", value: "\(vm.transactionCount)", color: .blue)

              
                    }
                    .padding(16)
                    .glassCard()
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0)


                    // ── Bill list ──────────────────────────────────────────
                    if vm.isLoading {
                        ProgressView("Loading bills…")
                            .padding(.top, 40)

                    } else if let err = vm.error {
                        EmptyStateView(icon: "exclamationmark.triangle", title: "Error", message: err)
                            .padding(.top, 20)

                    } else if vm.invoices.isEmpty {
                        EmptyStateView(
                            icon: "creditcard",
                            title: "No Records",
                            message: "No invoices match the selected filter."
                        )
                        .padding(.top, 20)

                    } else {
                        LazyVStack(spacing: 12) {
                            ForEach(Array(vm.invoices.enumerated()), id: \.element.id) { index, invoice in
                                NavigationLink(destination: AdminPatientBillDetailView(invoice: invoice)) {
                                    billCard(invoice)
                                        .animateOnAppear(delay: 0.05 + Double(index) * 0.04)
                                }
                                .buttonStyle(.plain)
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
                    center: .top, startRadius: 10, endRadius: 1000
                )
                .ignoresSafeArea()
            }
            .navigationTitle("Billing")
            .task {
                await vm.load(accessToken: auth.currentAccessToken)
            }
            .refreshable {
                await vm.load(accessToken: auth.currentAccessToken)
            }
        }
    }

    // MARK: - Bill card

    @ViewBuilder
    private func billCard(_ invoice: AdminBillingInvoice) -> some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(statusColor(invoice.billStatus).opacity(0.15))
                    .frame(width: 44, height: 44)
                Image(systemName: "doc.text.fill")
                    .font(.body)
                    .foregroundStyle(statusColor(invoice.billStatus).gradient)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(invoice.patientName)
                    .font(.headline)
                    .lineLimit(1)
                Text(invoice.invoiceNumber)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                Text(invoice.createdAt, format: .dateTime.day().month(.abbreviated).year())
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            Spacer()


            VStack(alignment: .trailing, spacing: 5) {
                Text("₹\(invoice.finalAmount as NSDecimalNumber, formatter: inrFormatter)")

            
                    .font(.headline.monospacedDigit())
                statusBadge(invoice.billStatus)
            }
        }
        .padding(14)
        .glassCard()
    }

    @ViewBuilder
    private func statusBadge(_ status: ConsultationBill.Status) -> some View {
        let (label, color): (String, Color) = switch status {
        case .paid:      ("Paid",      .green)
        case .locked:    ("Processing", .blue)
        case .open:      ("Pending",   .orange)
        case .cancelled: ("Refunded",  .red)
        }
        Text(label)
            .font(.caption2.bold())
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(color)
            .background(Capsule().fill(color.opacity(0.15)))
    }

    // MARK: - Stat cell

    @ViewBuilder
    private func statCell(label: String, value: String, color: Color) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.title3.bold().monospacedDigit())
                .foregroundStyle(color.gradient)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Helpers

    private func statusColor(_ status: ConsultationBill.Status) -> Color {
        switch status {
        case .paid:      .green
        case .locked:    .blue
        case .open:      .orange
        case .cancelled: .red
        }
    }

    private var formattedRevenue: String {
        inrFormatter.string(from: vm.totalRevenue as NSDecimalNumber) ?? "0.00"
    }

    private var inrFormatter: NumberFormatter {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.minimumFractionDigits = 2
        f.maximumFractionDigits = 2
        return f
    }
}

#Preview {
    AdminBillingView()
        .environmentObject(AuthService())
}
