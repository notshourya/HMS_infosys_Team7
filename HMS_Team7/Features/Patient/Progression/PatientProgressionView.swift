//
//  PatientProgressionView.swift
//  HMS
//
//  Hospital Management System — Patient Health Progression & Insights
//  Phase 5: Real MLInsightService integration with heuristic engine,
//  interactive charts, medication overlays, and adherence tracking.
//

import SwiftUI
import SwiftData

struct PatientProgressionView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var reminderService: ReminderService
    @EnvironmentObject var mlInsightService: MLInsightService

    @State private var selectedMetric: HealthMetricType = .heartRate
    @State private var timeRange: TimeRange = .week
    @State private var hasLoaded = false

    private let accentColor: Color = .blue
    var embedded: Bool = false

    enum TimeRange: String, CaseIterable {
        case week = "7D"
        case twoWeeks = "14D"

        var days: Int {
            switch self {
            case .week: 7
            case .twoWeeks: 14
            }
        }
    }

    var body: some View {
        Group {
            if embedded {
                bodyContent
            } else {
                NavigationStack {
                    ScrollView {
                        bodyContent
                            .padding(.top, 10)
                    }
                    .background(Color(.systemGroupedBackground).ignoresSafeArea())
                    .navigationTitle("Health Progression")
                }
            }
        }
        .task {
            guard !hasLoaded else { return }
            hasLoaded = true
            let adherence = reminderService.overallAdherencePercentage()
            await mlInsightService.computeInsights(adherencePercentage: adherence)
        }
    }

    private var bodyContent: some View {
        VStack(spacing: 24) {
            overallStatusCard
                    metricSelectorStrip
                    selectedMetricChart
                    metricDetailsCard
                    insightsSection
                    adherenceSection
                    privacyFooter
                    Spacer(minLength: 40)
                }
    }

    // MARK: - Overall Status Card

    private var overallStatusCard: some View {
        Group {
            if mlInsightService.isComputing {
                VStack(spacing: 12) {
                    ProgressView()
                        .controlSize(.large)
                    Text("Analyzing your health data...")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 30)
                .glassCard()
                .padding(.horizontal, 20)
            } else if let status = mlInsightService.overallStatus {
                VStack(spacing: 14) {
                    HStack(spacing: 8) {
                        Image(systemName: statusIcon(status.classification))
                            .font(.title2)
                            .foregroundStyle(statusColor(status.classification).gradient)
                            .accessibilityHidden(true)
                        Text("Health Status: \(status.classification.rawValue)")
                            .font(.headline)
                    }
                    Text(status.summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    // Mini metric pills
                    HStack(spacing: 8) {
                        ForEach(status.metricInsights.prefix(4)) { insight in
                            miniMetricPill(insight)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
                .padding(.horizontal, 16)
                .glassCard()
                .padding(.horizontal, 20)
            }
        }
        .animateOnAppear(delay: 0)
    }

    @ViewBuilder
    private func miniMetricPill(_ insight: MetricInsight) -> some View {
        VStack(spacing: 4) {
            Image(systemName: insight.metricType.icon)
                .font(.caption2)
                .foregroundStyle(statusColor(insight.trend).gradient)
            Image(systemName: insight.trend.icon)
                .font(.system(size: 8))
                .foregroundStyle(statusColor(insight.trend))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background {
            RoundedRectangle(cornerRadius: 8)
                .fill(statusColor(insight.trend).opacity(0.12))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(shortName(insight.metricType)), trend: \(insight.trend.rawValue)")
    }

    // MARK: - Metric Selector Strip

    private var metricSelectorStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(HealthMetricType.allCases, id: \.self) { metric in
                    let insight = mlInsightService.insightForMetric(metric)
                    Button {
                        withAnimation(.spring(response: 0.3)) { selectedMetric = metric }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: metric.icon)
                                .font(.caption2)
                            Text(shortName(metric))
                                .font(.caption.bold())
                            if let insight {
                                Image(systemName: insight.trend.icon)
                                    .font(.system(size: 8))
                                    .foregroundStyle(statusColor(insight.trend))
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .foregroundStyle(selectedMetric == metric ? .white : .primary)
                        .background {
                            if selectedMetric == metric {
                                Capsule().glassEffect(.clear.tint(metricColor(metric)), in: .capsule)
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
    }

    // MARK: - Chart

    private var selectedMetricChart: some View {
        let dataPoints = mlInsightService.dataPoints(for: selectedMetric, days: timeRange.days)
        let insight = mlInsightService.insightForMetric(selectedMetric)

        return VStack(alignment: .leading, spacing: 16) {
            chartHeader(insight: insight)
            normalRangeIndicator
            chartBody(dataPoints: dataPoints)
            if let insight { statsRow(insight) }
        }
        .padding(20)
        .glassCard()
        .padding(.horizontal, 20)
        .animateOnAppear(delay: 0.1)
    }

    @ViewBuilder
    private func chartHeader(insight: MetricInsight?) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(selectedMetric.rawValue)
                    .font(.headline)
                Text("\(timeRange.days)-Day Trend")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()

            Picker("Range", selection: $timeRange.animation(.spring(response: 0.3))) {
                ForEach(TimeRange.allCases, id: \.self) { range in
                    Text(range.rawValue).tag(range)
                }
            }
            .pickerStyle(.segmented)
            .fixedSize()

            if let insight {
                trendBadge(insight.trend)
            }
        }
    }

    private var normalRangeIndicator: some View {
        let range = selectedMetric.normalRange
        return HStack(spacing: 4) {
            Text("Normal:")
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text("\(Int(range.low))–\(Int(range.high)) \(selectedMetric.unit)")
                .font(.caption2.bold())
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func chartBody(dataPoints: [MetricDataPoint]) -> some View {
        if dataPoints.isEmpty {
            Text("No data available for this period")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 30)
        } else {
            chartBars(dataPoints: dataPoints)
        }
    }

    @ViewBuilder
    private func chartBars(dataPoints: [MetricDataPoint]) -> some View {
        let values = dataPoints.map(\.value)
        let maxVal = values.max() ?? 1
        let minVal = values.min() ?? 0
        let chartRange = maxVal - minVal
        let normalRange = selectedMetric.normalRange
        let color = metricColor(selectedMetric)
        let displayPoints = Array(dataPoints.suffix(timeRange.days))

        HStack(alignment: .bottom, spacing: max(4, 8 - CGFloat(displayPoints.count) / 3)) {
            ForEach(Array(displayPoints.enumerated()), id: \.offset) { _, point in
                let isInRange = point.value >= normalRange.low && point.value <= normalRange.high
                let barColor = isInRange ? color : Color.orange

                VStack(spacing: 4) {
                    Text("\(Int(point.value))")
                        .font(.system(size: 8).bold().monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)

                    RoundedRectangle(cornerRadius: 5)
                        .fill(barColor.gradient)
                        .frame(height: max(CGFloat((point.value - minVal) / max(chartRange, 1)) * 70 + 8, 8))

                    Text(dayLabel(point.date))
                        .font(.system(size: 7))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 110, alignment: .bottom)
    }

    @ViewBuilder
    private func statsRow(_ insight: MetricInsight) -> some View {
        HStack {
            statItem(label: "Current", value: "\(Int(insight.currentValue)) \(insight.metricType.unit)")
            Spacer()
            statItem(label: "7D Avg", value: "\(Int(insight.average7Day)) \(insight.metricType.unit)")
            if let pct = insight.percentChange {
                Spacer()
                let isPositive = pct >= 0
                statItem(
                    label: "Change",
                    value: "\(isPositive ? "+" : "")\(String(format: "%.1f", pct))%",
                    color: abs(pct) < 3 ? .secondary : (isMetricChangeGood(pct, metric: insight.metricType) ? .green : .orange)
                )
            }
        }
    }

    @ViewBuilder
    private func statItem(label: String, value: String, color: Color = .primary) -> some View {
        VStack(spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.bold().monospacedDigit())
                .foregroundStyle(color)
        }
    }

    // MARK: - Metric Details Card

    private var metricDetailsCard: some View {
        Group {
            if let insight = mlInsightService.insightForMetric(selectedMetric) {
                metricDetailContent(insight)
            }
        }
    }

    @ViewBuilder
    private func metricDetailContent(_ insight: MetricInsight) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: insight.metricType.icon)
                    .foregroundStyle(metricColor(selectedMetric).gradient)
                    .accessibilityHidden(true)
                Text("Analysis")
                    .font(.subheadline.bold())
                Spacer()
                trendBadge(insight.trend)
            }

            Text(insight.summary)
                .font(.caption)
                .foregroundStyle(.secondary)

            if let rec = insight.recommendation {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "lightbulb.fill")
                        .font(.caption)
                        .foregroundStyle(Color.yellow.gradient)
                        .accessibilityHidden(true)
                    Text(rec)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(10)
                .background {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.yellow.opacity(0.08))
                }
            }
        }
        .padding(16)
        .glassCard()
        .padding(.horizontal, 20)
        .animateOnAppear(delay: 0.15)
    }

    // MARK: - AI Insights Section

    private var insightsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "AI Insights", icon: "sparkles")
                .padding(.horizontal, 20)

            insightsContent
        }
        .animateOnAppear(delay: 0.2)
    }

    @ViewBuilder
    private var insightsContent: some View {
        let actionableInsights = mlInsightService.metricInsights.filter {
            $0.trend == .needsAttention || $0.trend == .improving || $0.recommendation != nil
        }

        if actionableInsights.isEmpty && !mlInsightService.isComputing {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color.green.gradient)
                    .accessibilityHidden(true)
                Text("All metrics are stable. No actionable insights at this time.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
            .glassCard()
            .padding(.horizontal, 20)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(actionableInsights.enumerated()), id: \.element.id) { index, insight in
                    if index > 0 { Divider() }
                    insightRow(insight)
                }
            }
            .padding(16)
            .glassCard()
            .padding(.horizontal, 20)
        }
    }

    @ViewBuilder
    private func insightRow(_ insight: MetricInsight) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: insight.trend.icon)
                .font(.caption)
                .foregroundStyle(statusColor(insight.trend).gradient)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(insight.summary)
                    .font(.subheadline.bold())
                if let rec = insight.recommendation {
                    Text(rec)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - Adherence Section

    private var adherenceSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Medication Adherence", icon: "pill.fill")
                .padding(.horizontal, 20)
            adherenceCard
        }
        .animateOnAppear(delay: 0.25)
    }

    private var adherenceCard: some View {
        let adherence = reminderService.overallAdherencePercentage()
        let taken = reminderService.adherenceRecords.filter { $0.status == .taken }.count
        let missed = reminderService.adherenceRecords.filter { $0.status == .missed }.count
        let total = max(taken + missed, 1)

        return VStack(spacing: 16) {
            HStack(spacing: 20) {
                adherenceRing(percentage: adherence)
                adherenceStats(taken: taken, missed: missed, total: total)
                Spacer()
            }
            Text(adherenceMessage(adherence))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .glassCard()
        .padding(.horizontal, 20)
    }

    @ViewBuilder
    private func adherenceRing(percentage: Double) -> some View {
        ZStack {
            Circle()
                .stroke(Color.gray.opacity(0.2), lineWidth: 8)
            Circle()
                .trim(from: 0, to: percentage / 100)
                .stroke(adherenceColor(percentage).gradient, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(Int(percentage))%")
                .font(.title3.bold().monospacedDigit())
        }
        .frame(width: 70, height: 70)
    }

    @ViewBuilder
    private func adherenceStats(taken: Int, missed: Int, total: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            adherenceStatRow(icon: "checkmark.circle.fill", label: "Taken", count: taken, color: .green)
            adherenceStatRow(icon: "xmark.circle.fill", label: "Missed", count: missed, color: .red)
            adherenceStatRow(icon: "circle", label: "Total", count: total, color: .secondary)
        }
    }

    @ViewBuilder
    private func adherenceStatRow(icon: String, label: String, count: Int, color: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(color)
                .accessibilityHidden(true)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Text("\(count)")
                .font(.caption.bold().monospacedDigit())
        }
        .frame(width: 120)
    }

    // MARK: - Privacy Footer

    private var privacyFooter: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "lock.shield.fill")
                    .font(.caption)
                    .foregroundStyle(.green)
                    .accessibilityHidden(true)
                Text("All health data stays on your device. Insights generated locally using on-device models.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                Image(systemName: "info.circle")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text("Model output is decision-support only — not a medical diagnosis. Always consult your healthcare provider.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 20)
        .animateOnAppear(delay: 0.3)
    }

    // MARK: - Helpers

    private func trendBadge(_ trend: HealthTrend) -> some View {
        HStack(spacing: 4) {
            Image(systemName: trend.icon)
                .font(.caption)
            Text(trend.rawValue)
                .font(.caption.bold())
        }
        .foregroundStyle(statusColor(trend))
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(Capsule().fill(statusColor(trend).opacity(0.15)))
    }

    private func statusIcon(_ trend: HealthTrend) -> String {
        switch trend {
        case .improving: "heart.text.clipboard.fill"
        case .stable: "heart.text.clipboard.fill"
        case .needsAttention: "exclamationmark.heart.fill"
        }
    }

    private func statusColor(_ trend: HealthTrend) -> Color {
        switch trend {
        case .improving: .green
        case .stable: .blue
        case .needsAttention: .orange
        }
    }

    private func metricColor(_ metric: HealthMetricType) -> Color {
        switch metric {
        case .heartRate: .red
        case .bloodPressureSystolic, .bloodPressureDiastolic: .blue
        case .bloodOxygen: .cyan
        case .bloodSugar: .orange
        case .respiratoryRate: .teal
        case .restingHeartRate: .pink
        case .steps: .green
        case .sleepHours: .indigo
        default: metric.color
        }
    }

    private func shortName(_ metric: HealthMetricType) -> String {
        switch metric {
        case .heartRate: "HR"
        case .bloodPressureSystolic: "BP Sys"
        case .bloodPressureDiastolic: "BP Dia"
        case .bloodOxygen: "SpO₂"
        case .bloodSugar: "Sugar"
        case .respiratoryRate: "Resp"
        case .restingHeartRate: "RHR"
        case .steps: "Steps"
        case .sleepHours: "Sleep"
        case .bodyTemperature: "Temp"
        case .hrv: "HRV"
        case .vo2Max: "VO₂"
        case .bodyFatPercentage: "BF%"
        case .bodyMassIndex: "BMI"
        case .activeEnergy: "Cal"
        case .exerciseTime: "Move"
        case .distanceWalkingRunning: "Dist"
        case .flightsClimbed: "Stairs"
        case .weight: "Wt"
        case .height: "Ht"
        }
    }

    private func dayLabel(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "E"
        return String(formatter.string(from: date).prefix(2))
    }

    private func isMetricChangeGood(_ pctChange: Double, metric: HealthMetricType) -> Bool {
        if metric.higherIsBetter {
            return pctChange > 0
        }
        return abs(pctChange) < 5
    }

    private func adherenceColor(_ percentage: Double) -> Color {
        switch percentage {
        case 80...: .green
        case 50..<80: .orange
        default: .red
        }
    }

    private func adherenceMessage(_ percentage: Double) -> String {
        switch percentage {
        case 90...: "Excellent adherence! Your consistency supports better health outcomes."
        case 75..<90: "Good adherence. Try to maintain a regular schedule for best results."
        case 50..<75: "Your adherence needs improvement. Set up reminders to help stay on track."
        default: "Low adherence detected. Consistent medication intake is crucial for your treatment plan."
        }
    }
}

#Preview {
    PatientProgressionView()
        .environmentObject(HMSDataStore())
        .environmentObject(ReminderService(database: MockDatabaseService()))
        .environmentObject(MLInsightService())
}
