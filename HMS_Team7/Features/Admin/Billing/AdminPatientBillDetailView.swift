//
//  AdminPatientBillDetailView.swift
//  HMS_Team7
//
//  Admin read-only invoice drill-down backed by items_snapshot_json.
//

import SwiftUI

private struct InvoiceLineItem: Decodable, Identifiable, Sendable {
    let id: UUID
    let itemType: ConsultationBillItem.ItemType
    let description: String
    let quantity: Int
    let unitPrice: Decimal
    let totalPrice: Decimal

    enum CodingKeys: String, CodingKey {
        case id
        case itemType = "item_type"
        case description
        case quantity
        case unitPrice = "unit_price"
        case totalPrice = "total_price"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        itemType = try container.decode(ConsultationBillItem.ItemType.self, forKey: .itemType)
        description = try container.decode(String.self, forKey: .description)
        quantity = try container.decode(Int.self, forKey: .quantity)
        unitPrice = try container.decode(Decimal.self, forKey: .unitPrice)
        totalPrice = try container.decode(Decimal.self, forKey: .totalPrice)
    }
}

// MARK: - View

struct AdminPatientBillDetailView: View {
    private enum ItemFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case appointments = "Appointments"
        case labTests = "Lab Tests"
        case medication = "Medication"

        var id: String { rawValue }

        var icon: String {
            switch self {
            case .all: "line.3.horizontal.decrease.circle"
            case .appointments: "calendar"
            case .labTests: "testtube.2"
            case .medication: "pills.fill"
            }
        }
    }

    let invoice: AdminBillingInvoice

    private let lineItems: [InvoiceLineItem]

    private let accentColor: Color = .teal
    @State private var selectedFilter: ItemFilter = .all

    init(invoice: AdminBillingInvoice) {
        self.invoice = invoice
        lineItems = Self.decodeItems(from: invoice.itemsSnapshotJSON)
    }

    private var filteredLineItems: [InvoiceLineItem] {
        switch selectedFilter {
        case .all:
            return lineItems
        case .appointments:
            return lineItems.filter { $0.itemType == .consultation }
        case .labTests:
            return lineItems.filter { $0.itemType == .labTest }
        case .medication:
            return lineItems.filter { $0.itemType == .medicine }
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                VStack(spacing: 14) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(invoice.patientName)
                                .font(.headline)
                            Text(invoice.invoiceNumber)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 4) {
                            Text("₹\(invoice.finalAmount as NSDecimalNumber, formatter: amountFmt)")
                                .font(.title2.bold().monospacedDigit())
                                .foregroundStyle(accentColor.gradient)
                            statusBadge(invoice.billStatus)
                        }
                    }

                    Divider()

                    HStack {
                        Label(
                            invoice.createdAt.formatted(.dateTime.day().month(.wide).year()),
                            systemImage: "calendar"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        Spacer()
                    }
                }
                .padding(16)
                .glassCard()
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0)

                if lineItems.isEmpty {
                    EmptyStateView(
                        icon: "tray",
                        title: "No Items",
                        message: "This invoice has no recorded line items."
                    )
                    .padding(.top, 20)
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("Items")
                                .font(.subheadline.bold())
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(filteredLineItems.count)")
                                .font(.caption.bold().monospacedDigit())
                                .foregroundStyle(accentColor)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(accentColor.opacity(0.12)))
                        }
                        .padding(.horizontal, 20)

                        if filteredLineItems.isEmpty {
                            EmptyStateView(
                                icon: selectedFilter.icon,
                                title: "No \(selectedFilter.rawValue)",
                                message: "Try another filter to view the rest of this bill."
                            )
                            .padding(.horizontal, 20)
                        } else {
                            LazyVStack(spacing: 10) {
                                ForEach(Array(filteredLineItems.enumerated()), id: \.element.id) { idx, item in
                                    itemRow(item)
                                        .animateOnAppear(delay: 0.05 + Double(idx) * 0.04)
                                }
                            }
                            .padding(.horizontal, 20)
                        }
                    }
                }

                Spacer(minLength: 40)
            }
            .padding(.top, 16)
        }
        .background {
            RadialGradient(
                colors: [accentColor.opacity(0.10), Color(.systemGroupedBackground)],
                center: .top, startRadius: 10, endRadius: 800
            )
            .ignoresSafeArea()
        }
        .navigationTitle("Bill Detail")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    ForEach(ItemFilter.allCases) { filter in
                        Button {
                            selectedFilter = filter
                        } label: {
                            Label(filter.rawValue, systemImage: filter.icon)
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: selectedFilter.icon)
                        Text(selectedFilter.rawValue)
                            .font(.caption.bold())
                        Image(systemName: "chevron.down")
                            .font(.caption2)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .foregroundStyle(accentColor)
                    .background(Capsule().fill(accentColor.opacity(0.12)))
                }
            }
        }
    }

    // MARK: - Sub-views

    @ViewBuilder
    private func itemRow(_ item: InvoiceLineItem) -> some View {
        HStack(spacing: 12) {
            Text(itemTypeLabel(item.itemType))
                .font(.caption2.bold())
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .foregroundStyle(.white)
                .background(Capsule().fill(itemTypeColor(item.itemType)))

            VStack(alignment: .leading, spacing: 2) {
                Text(item.description)
                    .font(.subheadline)
                    .lineLimit(2)
                Text("Qty \(item.quantity)  ×  ₹\(item.unitPrice as NSDecimalNumber, formatter: amountFmt)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Text("₹\(item.totalPrice as NSDecimalNumber, formatter: amountFmt)")
                .font(.subheadline.bold().monospacedDigit())
        }
        .padding(12)
        .glassCard()
    }

    @ViewBuilder
    private func statusBadge(_ status: ConsultationBill.Status) -> some View {
        let (label, color): (String, Color) = switch status {
        case .paid:      ("Paid",       .green)
        case .open:      ("Pending",    .orange)
        case .locked:    ("Processing", .blue)
        case .cancelled: ("Refunded",   .red)
        }
        Text(label)
            .font(.caption2.bold())
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .foregroundStyle(color)
            .background(Capsule().fill(color.opacity(0.15)))
    }

    // MARK: - Helpers

    private func itemTypeLabel(_ t: ConsultationBillItem.ItemType) -> String {
        switch t {
        case .consultation: "Appointment"
        case .medicine:     "Medication"
        case .labTest:      "Lab Test"
        }
    }

    private func itemTypeColor(_ t: ConsultationBillItem.ItemType) -> Color {
        switch t {
        case .consultation: .blue
        case .medicine:     .purple
        case .labTest:      .teal
        }
    }

    private var amountFmt: NumberFormatter {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.minimumFractionDigits = 2
        f.maximumFractionDigits = 2
        return f
    }

    private static func decodeItems(from snapshot: [AnyCodable]) -> [InvoiceLineItem] {
        guard !snapshot.isEmpty else { return [] }
        do {
            let data = try JSONEncoder().encode(snapshot)
            return try JSONDecoder().decode([InvoiceLineItem].self, from: data)
        } catch {
            return []
        }
    }
}
