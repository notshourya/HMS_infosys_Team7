//
//  AdminBillingView.swift
//  HMS
//
//  Hospital Management System — Admin Billing Overview
//

import SwiftUI

struct AdminBillingView: View {
    @EnvironmentObject var dataStore: HMSDataStore

    @State private var selectedFilter: BillFilter = .all
    private let accentColor: Color = .teal

    enum BillFilter: String, CaseIterable {
        case all = "All"
        case completed = "Completed"
        case pending = "Pending"
        case refunded = "Refunded"
    }

    private var filteredBilling: [BillingRecord] {
        let sorted = dataStore.billingRecords.sorted { $0.createdAt > $1.createdAt }
        switch selectedFilter {
        case .all: return sorted
        case .completed: return sorted.filter { $0.status == .completed }
        case .pending: return sorted.filter { $0.status == .pending }
        case .refunded: return sorted.filter { $0.status == .refunded }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // Revenue Summary
                    VStack(spacing: 16) {
                        HStack(spacing: 20) {
                            revenueStat(label: "Total Revenue", value: "$\(String(describing: dataStore.totalRevenue))", color: .green)
                            revenueStat(label: "Pending", value: "\(String(describing: dataStore.billingRecords.filter { $0.status == .pending }.count))", color: .orange)
                            revenueStat(label: "Transactions", value: "\(String(describing: dataStore.billingRecords.count))", color: .blue)
                        }
                    }
                    .padding(16)
                    .glassCard()
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0)

                    // Filter pills
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(BillFilter.allCases, id: \.self) { filter in
                                Button {
                                    withAnimation(.spring(response: 0.3)) { selectedFilter = filter }
                                } label: {
                                    Text(filter.rawValue)
                                        .font(.caption.bold())
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .foregroundStyle(selectedFilter == filter ? .white : .primary)
                                        .background {
                                            if selectedFilter == filter {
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

                    // Billing records
                    if filteredBilling.isEmpty {
                        EmptyStateView(
                            icon: "creditcard",
                            title: "No Records",
                            message: "No billing records match the selected filter."
                        )
                        .padding(.top, 20)
                    } else {
                        LazyVStack(spacing: 12) {
                            ForEach(Array(filteredBilling.enumerated()), id: \.element.id) { index, record in
                                billingCard(record)
                                    .animateOnAppear(delay: 0.1 + Double(index) * 0.05)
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
            .navigationTitle("Billing")
        }
    }

    @ViewBuilder
    private func billingCard(_ record: BillingRecord) -> some View {
        let patient = dataStore.patient(for: record.patientId)

        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(billingColor(record.status).opacity(0.15))
                    .frame(width: 44, height: 44)
                Image(systemName: record.orderType == .medication ? "pills.fill" : "testtube.2")
                    .font(.body)
                    .foregroundStyle(billingColor(record.status).gradient)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(patient?.name ?? "Unknown Patient")
                    .font(.headline)
                Text(record.orderType == .medication ? "Medication" : "Lab Test")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(record.createdAt.relativeDateString)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 4) {
                Text("$\(String(describing: record.amount))")
                    .font(.headline.monospacedDigit())
                Text(record.status.rawValue.capitalized)
                    .font(.caption2.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .foregroundStyle(billingColor(record.status))
                    .background(Capsule().fill(billingColor(record.status).opacity(0.15)))
            }
        }
        .padding(14)
        .glassCard()
    }

    @ViewBuilder
    private func revenueStat(label: String, value: String, color: Color) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.title3.bold().monospacedDigit())
                .foregroundStyle(color.gradient)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func billingColor(_ status: BillingStatus) -> Color {
        switch status {
        case .completed: .green
        case .pending: .orange
        case .refunded: .blue
        case .failed: .red
        }
    }
}

#Preview {
    AdminBillingView()
        .environmentObject(HMSDataStore())
}
