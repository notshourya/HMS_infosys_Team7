//
//  AdminReportsView.swift
//  HMS
//
//  Hospital Management System — Admin Reports & Analytics
//

import SwiftUI

struct AdminReportsView: View {
    @EnvironmentObject var dataStore: HMSDataStore

    private let accentColor: Color = .teal

    private func inrFormatted(_ value: Decimal) -> String {
        let fmt = NumberFormatter()
        fmt.numberStyle = .currency
        fmt.currencySymbol = "₹"
        fmt.maximumFractionDigits = 0
        return fmt.string(from: value as NSDecimalNumber) ?? "₹0"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    // Quick stats
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        reportStat(icon: "person.2.fill", title: "Total Patients", value: "\(dataStore.patients.count)", color: .blue)
                        reportStat(icon: "stethoscope", title: "Doctors", value: "\(dataStore.doctors.count)", color: .teal)
                        reportStat(icon: "calendar.badge.clock", title: "Appointments", value: "\(dataStore.appointments.count)", color: .orange)
                        reportStat(icon: "creditcard.fill", title: "Revenue", value: inrFormatted(dataStore.totalRevenue), color: .green)
                    }
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0)

                    // Appointment Distribution
                    VStack(alignment: .leading, spacing: 16) {
                        SectionHeader(title: "Appointment Status", icon: "chart.pie.fill")
                            .padding(.horizontal, 20)

                        let statusCounts = appointmentStatusCounts()
                        VStack(spacing: 10) {
                            ForEach(statusCounts, id: \.0) { status, count in
                                HStack(spacing: 12) {
                                    Circle()
                                        .fill(appointmentColor(status).gradient)
                                        .frame(width: 10, height: 10)
                                    Text(status.displayName)
                                        .font(.subheadline)
                                    Spacer()
                                    Text("\(count)")
                                        .font(.subheadline.bold().monospacedDigit())
                                    GeometryReader { geo in
                                        RoundedRectangle(cornerRadius: 4)
                                            .fill(appointmentColor(status).gradient)
                                            .frame(width: max(geo.size.width * CGFloat(count) / max(CGFloat(dataStore.appointments.count), 1), 4))
                                    }
                                    .frame(width: 80, height: 8)
                                }
                            }
                        }
                        .padding(16)
                        .glassCard()
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.1)

                    // Department Overview
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: "Department Overview", icon: "building.2.fill")
                            .padding(.horizontal, 20)

                        ForEach(Array(dataStore.departments.enumerated()), id: \.element.id) { index, dept in
                            let deptDoctors = dataStore.doctors.filter { $0.departmentId == dept.id }
                            HStack(spacing: 14) {
                                Image(systemName: "building.2.fill")
                                    .font(.body)
                                    .foregroundStyle(.purple.gradient)
                                    .frame(width: 32)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(dept.name)
                                        .font(.headline)
                                    Text("\(deptDoctors.count) doctor\(deptDoctors.count == 1 ? "" : "s")")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(14)
                            .glassCard()
                            .padding(.horizontal, 20)
                            .animateOnAppear(delay: 0.15 + Double(index) * 0.03)
                        }
                    }

                    // Inventory Report
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: "Inventory Status", icon: "shippingbox.fill")
                            .padding(.horizontal, 20)

                        HStack(spacing: 12) {
                            inventoryStat(label: "Items", value: "\(dataStore.inventory.count)", icon: "shippingbox.fill", color: .blue)
                            inventoryStat(label: "Low Stock", value: "\(dataStore.lowStockItems.count)", icon: "exclamationmark.triangle.fill", color: .orange)
                            inventoryStat(label: "Total Qty", value: "\(dataStore.inventory.reduce(0) { $0 + $1.stockQuantity })", icon: "number", color: .green)
                        }
                        .padding(16)
                        .glassCard()
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.25)

                    // Export button
                    Button {
                        // Export report
                    } label: {
                        HStack {
                            Image(systemName: "square.and.arrow.up")
                            Text("Export Report")
                                .font(.headline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glass)
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0.3)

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
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink {
                        AdminAnalyticsDashboardView()
                            .navigationTitle("Analytics")
                    } label: {
                        Image(systemName: "chart.xyaxis.line")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func reportStat(icon: String, title: String, value: String, color: Color) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(color.gradient)
            Text(value)
                .font(.title3.bold().monospacedDigit())
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .glassCard()
    }

    @ViewBuilder
    private func inventoryStat(label: String, value: String, icon: String, color: Color) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(color.gradient)
            Text(value)
                .font(.headline.monospacedDigit())
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func appointmentStatusCounts() -> [(AppointmentStatus, Int)] {
        var counts: [AppointmentStatus: Int] = [:]
        for appt in dataStore.appointments {
            counts[appt.status, default: 0] += 1
        }
        return counts.sorted { $0.value > $1.value }
    }

    private func appointmentColor(_ status: AppointmentStatus) -> Color {
        switch status {
        case .pending: .orange
        case .confirmed: .blue
        case .declined: .red
        case .inProgress: .purple
        case .completed: .green
        case .followUpPending: .teal
        case .cancelled: .gray
        case .rescheduled: .orange
        }
    }
}

#Preview {
    AdminReportsView()
        .environmentObject(HMSDataStore())
}
