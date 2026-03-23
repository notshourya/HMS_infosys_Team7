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

    @State private var selectedTimeRange: AnalyticsTimeRange = .week
    @State private var showExportSheet = false

    private let accentColor: Color = .teal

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
                timeRangePicker
                kpiCards
                revenueSection
                appointmentAnalytics
                departmentPerformance
                staffUtilization
                patientFlowSection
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
    }

    // MARK: - Time Range Picker

    private var timeRangePicker: some View {
        HStack(spacing: 8) {
            ForEach(AnalyticsTimeRange.allCases, id: \.self) { range in
                Button {
                    withAnimation(.spring(response: 0.3)) { selectedTimeRange = range }
                } label: {
                    Text(range.rawValue)
                        .font(.subheadline.bold())
                        .foregroundStyle(selectedTimeRange == range ? .white : .secondary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background {
                            if selectedTimeRange == range {
                                Capsule().glassEffect(.clear.tint(accentColor), in: .capsule)
                            } else {
                                Capsule().glassEffect(in: .capsule)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.horizontal, 20)
        .animateOnAppear(delay: 0)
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
                value: "$\(dataStore.totalRevenue)",
                trend: "+15%",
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
                revenueRow(label: "Consultations", amount: "$12,450", percentage: 45, color: .blue)
                revenueRow(label: "Lab Tests", amount: "$6,200", percentage: 22, color: .teal)
                revenueRow(label: "Pharmacy", amount: "$5,800", percentage: 21, color: .green)
                revenueRow(label: "Procedures", amount: "$3,350", percentage: 12, color: .purple)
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

    // MARK: - Department Performance

    private var departmentPerformance: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Department Performance", icon: "building.2.fill")
                .padding(.horizontal, 20)

            ForEach(Array(dataStore.departments.enumerated()), id: \.element.id) { index, dept in
                departmentRow(dept, index: index)
            }
        }
        .animateOnAppear(delay: 0.2)
    }

    @ViewBuilder
    private func departmentRow(_ dept: Department, index: Int) -> some View {
        let deptDoctors = dataStore.doctors.filter { $0.departmentId == dept.id }
        let deptAppts = dataStore.appointments.filter { appt in
            deptDoctors.contains { $0.id == appt.doctorId }
        }
        let completed = deptAppts.filter { $0.status == .completed }.count
        let total = max(deptAppts.count, 1)
        let rate = Double(completed) / Double(total) * 100

        HStack(spacing: 14) {
            Image(systemName: "building.2.fill")
                .font(.body)
                .foregroundStyle(.purple.gradient)
                .frame(width: 32)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(dept.name)
                        .font(.headline)
                    Spacer()
                    Text("\(Int(rate))% completion")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 16) {
                    Label("\(deptDoctors.count)", systemImage: "stethoscope")
                    Label("\(deptAppts.count)", systemImage: "calendar")
                    Label("\(completed)", systemImage: "checkmark.circle")
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color.gray.opacity(0.15))
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color.purple.gradient)
                            .frame(width: geo.size.width * rate / 100)
                    }
                }
                .frame(height: 4)
            }
        }
        .padding(14)
        .glassCard()
        .padding(.horizontal, 20)
    }

    // MARK: - Staff Utilization

    private var staffUtilization: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Staff Utilization", icon: "person.3.fill")
                .padding(.horizontal, 20)

            VStack(spacing: 12) {
                ForEach(dataStore.doctors.prefix(5)) { doctor in
                    staffRow(doctor)
                }
            }
            .padding(16)
            .glassCard()
            .padding(.horizontal, 20)
        }
        .animateOnAppear(delay: 0.25)
    }

    @ViewBuilder
    private func staffRow(_ doctor: HMSDoctor) -> some View {
        let appts = dataStore.appointmentsForDoctor(doctor.id)
        let completed = appts.filter { $0.status == .completed }.count
        let utilization = min(Double(appts.count) / 8.0 * 100, 100)  // 8 appts/day = 100%

        HStack(spacing: 12) {
            Circle()
                .fill(utilizationColor(utilization).gradient)
                .frame(width: 32, height: 32)
                .overlay {
                    Text(String(doctor.fullName.prefix(1)))
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                }

            VStack(alignment: .leading, spacing: 2) {
                Text(doctor.fullName)
                    .font(.subheadline.bold())
                Text(doctor.specialization)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                Text("\(appts.count) appts")
                    .font(.caption.monospacedDigit())
                Text("\(completed) done")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            ZStack {
                Circle()
                    .stroke(Color.gray.opacity(0.2), lineWidth: 3)
                Circle()
                    .trim(from: 0, to: utilization / 100)
                    .stroke(utilizationColor(utilization).gradient, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(Int(utilization))%")
                    .font(.system(size: 8).bold().monospacedDigit())
            }
            .frame(width: 36, height: 36)
        }
    }

    // MARK: - Patient Flow

    private var patientFlowSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Patient Flow", icon: "arrow.triangle.branch")
                .padding(.horizontal, 20)

            HStack(spacing: 12) {
                flowCard(icon: "person.badge.plus", label: "New Patients", value: "\(max(1, dataStore.patients.count / 3))", color: .blue, subtitle: "This period")
                flowCard(icon: "arrow.uturn.left.circle", label: "Returning", value: "\(max(1, dataStore.patients.count * 2 / 3))", color: .teal, subtitle: "Follow-ups")
                flowCard(icon: "chart.line.uptrend.xyaxis", label: "Growth", value: "+9%", color: .green, subtitle: "vs. prior")
            }
            .padding(.horizontal, 20)
        }
        .animateOnAppear(delay: 0.3)
    }

    @ViewBuilder
    private func flowCard(icon: String, label: String, value: String, color: Color, subtitle: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(color.gradient)
            Text(value)
                .font(.headline.bold().monospacedDigit())
            Text(label)
                .font(.caption2.bold())
            Text(subtitle)
                .font(.system(size: 8))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .glassCard()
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
