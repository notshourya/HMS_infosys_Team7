//
//  AdminAnalyticsDashboardView.swift
//  HMS
//
//  Hospital Management System — Admin Analytics Dashboard
//  Phase 6: Operational analytics with appointment stats, revenue trends,
//  staff utilization, department metrics, and export capabilities.
//

import SwiftUI

struct AdminAnalyticsDashboardView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var pdfExportService: PDFExportService
    @Environment(\.dismiss) var dismiss

    @State private var selectedTimeRange: AnalyticsTimeRange = .week
    @State private var showExportSheet = false

    private let accentColor: Color = .teal

    // MARK: - Live Revenue Computation

    private var medicationRevenue: Decimal {
        dataStore.billingRecords
            .filter { $0.status == .completed && $0.orderType == .medication }
            .reduce(0) { $0 + $1.amount }
    }

    private var labRevenue: Decimal {
        dataStore.billingRecords
            .filter { $0.status == .completed && $0.orderType == .labTest }
            .reduce(0) { $0 + $1.amount }
    }

    private var totalRevenue: Decimal { dataStore.totalRevenue }

    private func percentage(of part: Decimal, in total: Decimal) -> Double {
        guard total > 0 else { return 0 }
        return Double(truncating: (part / total * 100) as NSDecimalNumber)
    }

    private func inrFormatted(_ value: Decimal) -> String {
        let fmt = NumberFormatter()
        fmt.numberStyle = .currency
        fmt.currencySymbol = "₹"
        fmt.maximumFractionDigits = 0
        return fmt.string(from: value as NSDecimalNumber) ?? "₹0"
    }

    enum AnalyticsTimeRange: String, CaseIterable {
        case week = "7D"
        case month = "30D"
        case quarter = "90D"

        var days: Int {
            switch self {
            case .week: 7
            case .month: 30
            case .quarter: 90
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                kpiCards
                revenueSection
                appointmentAnalytics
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
        .navigationTitle("Reports")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Close", role: .destructive) {
                    dismiss()
                }
                .tint(.red)
            }
            ToolbarItem(placement: .topBarTrailing) {
                timeRangePicker
            }
        }
    }

    // MARK: - Time Range Picker

    private var timeRangePicker: some View {
        Menu {
            ForEach(AnalyticsTimeRange.allCases, id: \.self) { range in
                Button {
                    selectedTimeRange = range
                } label: {
                    HStack {
                        Text(range.rawValue)
                        if selectedTimeRange == range {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(selectedTimeRange.rawValue)
                    .font(.caption.bold())
                Image(systemName: "chevron.down")
                    .font(.caption2)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(0.08), in: Capsule())
            .foregroundStyle(.primary)
        }
    }

    // MARK: - KPI Cards

    private var kpiCards: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            kpiCard(
                icon: "person.2.fill",
                title: "Total Patients",
                value: "\(dataStore.patients.count)",
                trend: "+12%",
                trendUp: true,
                color: .blue
            )
            kpiCard(
                icon: "calendar.badge.clock",
                title: "Appointments",
                value: "\(dataStore.appointments.count)",
                trend: "+8%",
                trendUp: true,
                color: .purple
            )
            kpiCard(
                icon: "dollarsign.circle.fill",
                title: "Revenue",
                value: inrFormatted(totalRevenue),
                trend: "Live",
                trendUp: true,
                color: .green
            )
            kpiCard(
                icon: "bed.double.fill",
                title: "Bed Occupancy",
                value: "78%",
                trend: "-3%",
                trendUp: false,
                color: .orange
            )
        }
        .padding(.horizontal, 20)
        .animateOnAppear(delay: 0.05)
    }

    @ViewBuilder
    private func kpiCard(icon: String, title: String, value: String, trend: String, trendUp: Bool, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: icon)
                    .font(.caption)
                    .foregroundStyle(color.gradient)
                    .accessibilityHidden(true)
                Spacer()
                HStack(spacing: 2) {
                    Image(systemName: trendUp ? "arrow.up.right" : "arrow.down.right")
                        .font(.system(size: 9, weight: .bold))
                    Text(trend)
                        .font(.system(size: 10, weight: .bold).monospacedDigit())
                }
                .foregroundStyle(trendUp ? .green : .orange)
                .accessibilityHidden(true)
            }
            Text(value)
                .font(.title2.bold().monospacedDigit())
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .glassCard()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title): \(value), \(trendUp ? "up" : "down") \(trend)")
    }

    // MARK: - Revenue Section

    private var revenueSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionHeader(title: "Revenue Breakdown", icon: "chart.bar.fill")
                .padding(.horizontal, 20)

            VStack(spacing: 12) {
                revenueRow(
                    label: "Medications",
                    amount: inrFormatted(medicationRevenue),
                    percentage: Int(percentage(of: medicationRevenue, in: totalRevenue)),
                    color: .green
                )
                revenueRow(
                    label: "Lab Tests",
                    amount: inrFormatted(labRevenue),
                    percentage: Int(percentage(of: labRevenue, in: totalRevenue)),
                    color: .teal
                )
                // Appointment fees are tracked separately (not in billing table)
                // Show total row
                Divider().padding(.vertical, 4)
                HStack {
                    Text("Total Revenue")
                        .font(.subheadline.bold())
                    Spacer()
                    Text(inrFormatted(totalRevenue))
                        .font(.subheadline.bold())
                        .foregroundStyle(.primary)
                }
            }
            .padding(16)
            .glassCard()
            .padding(.horizontal, 20)
        }
        .animateOnAppear(delay: 0.1)
    }

    @ViewBuilder
    private func revenueRow(label: String, amount: String, percentage: Int, color: Color) -> some View {
        VStack(spacing: 6) {
            HStack {
                Circle()
                    .fill(color.gradient)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
                Text(label)
                    .font(.subheadline)
                Spacer()
                Text(amount)
                    .font(.subheadline.bold().monospacedDigit())
                Text("\(percentage)%")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(label): \(amount), \(percentage) percent")
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.gray.opacity(0.15))
                    RoundedRectangle(cornerRadius: 3)
                        .fill(color.gradient)
                        .frame(width: geo.size.width * CGFloat(percentage) / 100)
                }
            }
            .frame(height: 6)
        }
    }

    // MARK: - Appointment Analytics

    private var appointmentAnalytics: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionHeader(title: "Appointment Analytics", icon: "chart.pie.fill")
                .padding(.horizontal, 20)

            VStack(spacing: 14) {
                appointmentAnalyticsContent
            }
            .padding(16)
            .glassCard()
            .padding(.horizontal, 20)
        }
        .animateOnAppear(delay: 0.15)
    }

    @ViewBuilder
    private var appointmentAnalyticsContent: some View {
        let total = max(dataStore.appointments.count, 1)
        let completed = dataStore.appointments.filter { $0.status == .completed }.count
        let cancelled = dataStore.appointments.filter { $0.status == .cancelled }.count
        let noShow = dataStore.appointments.filter { $0.status == .declined }.count
        let completionRate = total > 0 ? Double(completed) / Double(total) * 100 : 0

        HStack(spacing: 20) {
            // Completion ring
            ZStack {
                Circle()
                    .stroke(Color.gray.opacity(0.2), lineWidth: 10)
                Circle()
                    .trim(from: 0, to: completionRate / 100)
                    .stroke(Color.green.gradient, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 2) {
                    Text("\(Int(completionRate))%")
                        .font(.title3.bold().monospacedDigit())
                    Text("Complete")
                        .font(.system(size: 8))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 80, height: 80)

            VStack(alignment: .leading, spacing: 8) {
                appointmentStat(label: "Total", value: total, color: .blue)
                appointmentStat(label: "Completed", value: completed, color: .green)
                appointmentStat(label: "Cancelled", value: cancelled, color: .red)
                appointmentStat(label: "No-Show", value: noShow, color: .orange)
            }
            Spacer()
        }
    }

    @ViewBuilder
    private func appointmentStat(label: String, value: Int, color: Color) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(color.gradient)
                .frame(width: 6, height: 6)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Text("\(value)")
                .font(.caption.bold().monospacedDigit())
        }
    }



    // MARK: - Helpers

    private func utilizationColor(_ pct: Double) -> Color {
        switch pct {
        case 80...: .green
        case 50..<80: .orange
        default: .red
        }
    }
}

#Preview {
    AdminAnalyticsDashboardView()
        .environmentObject(HMSDataStore())
        .environmentObject(PDFExportService())
}
