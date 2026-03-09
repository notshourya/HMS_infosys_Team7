//
//  MLInsightService.swift
//  HMS
//
//  Hospital Management System — On-Device Health Progression Analysis
//
//  Two-tier inference:
//    1. CoreML models (HealthTrendClassifier, HealthRiskRegressor,
//       MedAssociationRegressor) when present in bundle + enough data
//       + confidence above threshold.
//    2. Heuristic fallback (rule-based) when models are unavailable,
//       data is sparse, or model confidence is low.
//
//  All 3 models are trained on synthetic data. Output is decision-support
//  only — never diagnosis. See ML/README.md for full pipeline details.
//

import Foundation
import Combine
import SwiftData
import CoreML
import os

// MARK: - Trend Classification

enum HealthTrend: String, Codable, CaseIterable {
    case improving = "Improving"
    case stable = "Stable"
    case needsAttention = "Needs Attention"

    var icon: String {
        switch self {
        case .improving: "arrow.down.right"
        case .stable: "equal"
        case .needsAttention: "exclamationmark.triangle.fill"
        }
    }

    var color: String {
        switch self {
        case .improving: "green"
        case .stable: "blue"
        case .needsAttention: "orange"
        }
    }

    /// Map from Python / CoreML label string to enum.
    init?(coreMLLabel: String) {
        switch coreMLLabel {
        case "improving":       self = .improving
        case "stable":          self = .stable
        case "needs_attention": self = .needsAttention
        default:                return nil
        }
    }
}

// MARK: - Metric Data Point

struct MetricDataPoint: Codable, Identifiable {
    let id: UUID
    let date: Date
    let value: Double
    let source: String // "healthkit", "lab", "manual"

    init(id: UUID = UUID(), date: Date, value: Double, source: String = "healthkit") {
        self.id = id
        self.date = date
        self.value = value
        self.source = source
    }
}

// MARK: - Metric Insight

struct MetricInsight: Identifiable {
    let id: UUID
    let metricType: HealthMetricType
    let trend: HealthTrend
    let trendConfidence: Double          // 0-1 — model class probability (or 1.0 for heuristic)
    let risk7Day: Double?                // 0-1  (nil when not computed)
    let medAssociationScore: Double?     // 0-1  (nil when no relevant med)
    let currentValue: Double
    let previousValue: Double?
    let average7Day: Double
    let average30Day: Double?
    let percentChange: Double?
    let dataPoints: [MetricDataPoint]
    let summary: String
    let recommendation: String?
    let inferenceSource: InferenceSource
    let computedAt: Date

    enum InferenceSource: String {
        case coreML = "CoreML"
        case heuristic = "Heuristic"
    }

    init(
        id: UUID = UUID(),
        metricType: HealthMetricType,
        trend: HealthTrend,
        trendConfidence: Double = 1.0,
        risk7Day: Double? = nil,
        medAssociationScore: Double? = nil,
        currentValue: Double,
        previousValue: Double? = nil,
        average7Day: Double,
        average30Day: Double? = nil,
        percentChange: Double? = nil,
        dataPoints: [MetricDataPoint],
        summary: String,
        recommendation: String? = nil,
        inferenceSource: InferenceSource = .heuristic
    ) {
        self.id = id
        self.metricType = metricType
        self.trend = trend
        self.trendConfidence = trendConfidence
        self.risk7Day = risk7Day
        self.medAssociationScore = medAssociationScore
        self.currentValue = currentValue
        self.previousValue = previousValue
        self.average7Day = average7Day
        self.average30Day = average30Day
        self.percentChange = percentChange
        self.dataPoints = dataPoints
        self.summary = summary
        self.recommendation = recommendation
        self.inferenceSource = inferenceSource
        self.computedAt = Date()
    }
}

// MARK: - Overall Health Status

struct OverallHealthStatus {
    let classification: HealthTrend
    let metricInsights: [MetricInsight]
    let adherencePercentage: Double
    let summary: String
    let computedAt: Date

    init(
        classification: HealthTrend,
        metricInsights: [MetricInsight],
        adherencePercentage: Double,
        summary: String
    ) {
        self.classification = classification
        self.metricInsights = metricInsights
        self.adherencePercentage = adherencePercentage
        self.summary = summary
        self.computedAt = Date()
    }
}

// MARK: - Patient Context (for CoreML feature vector)

/// Lightweight struct to pass patient demographics + medication info
/// into the inference pipeline.
struct PatientMLContext {
    var ageBucket: String = "31-45"                  // "18-30", "31-45", "46-60", "60+"
    var hasDiabetes: Bool = false
    var hasHypertension: Bool = false
    var hasCardiac: Bool = false
    var activeMedClasses: Set<String> = []            // e.g. {"antihypertensive", "beta_blocker"}
    var medicationCount: Int = 0
    var medDaysSinceStart: Double = 0
    var medAdherencePct: Double = 0.85
}

// MARK: - CoreML Inference Engine

/// Loads 3 CoreML models from the app bundle and runs inference.
/// Returns nil results when models are not present → caller falls back to heuristics.
private final class CoreMLHealthEngine {

    private var trendModel: MLModel?
    private var riskModel: MLModel?
    private var medAssocModel: MLModel?
    private var featureNames: [String] = []

    var isAvailable: Bool {
        trendModel != nil && riskModel != nil && medAssocModel != nil && !featureNames.isEmpty
    }

    /// Minimum number of data points per metric to trust a ML prediction.
    static let minDataPoints = 14

    /// Minimum trend-classifier confidence to accept the ML prediction.
    static let confidenceThreshold: Double = 0.55

    /// Risk values above this trigger a "consult your doctor" recommendation.
    static let highRiskThreshold: Double = 0.85

    static let drugClasses = [
        "antihypertensive", "antidiabetic", "beta_blocker",
        "bronchodilator", "analgesic", "antibiotic",
    ]

    static let metricKeys = [
        "blood_oxygen", "blood_pressure_diastolic", "blood_pressure_systolic",
        "blood_sugar", "heart_rate", "respiratory_rate",
        "resting_heart_rate", "sleep_hours", "steps",
    ]

    static let ageBuckets = ["18-30", "31-45", "46-60", "60+"]

    init() {
        loadModels()
    }

    // MARK: Load Models

    private func loadModels() {
        trendModel    = Self.loadModel(named: "HealthTrendClassifier")
        riskModel     = Self.loadModel(named: "HealthRiskRegressor")
        medAssocModel = Self.loadModel(named: "MedAssociationRegressor")

        if let url = Bundle.main.url(forResource: "feature_names", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let names = try? JSONDecoder().decode([String].self, from: data) {
            featureNames = names
        }

        if isAvailable {
            Logger.ml.info("CoreML models loaded (\(self.featureNames.count) features)")
        } else {
            Logger.ml.info("CoreML models not found — using heuristic fallback")
        }
    }

    private static func loadModel(named name: String) -> MLModel? {
        // Xcode compiles .mlmodel → .mlmodelc at build time
        guard let url = Bundle.main.url(forResource: name, withExtension: "mlmodelc") else {
            return nil
        }
        return try? MLModel(contentsOf: url)
    }

    // MARK: Build Feature Dictionary

    func buildFeatures(
        metricType: HealthMetricType,
        current: Double,
        avg7: Double,
        avg30: Double,
        std7: Double,
        pctChange7: Double,
        pctChange30: Double,
        min7: Double,
        max7: Double,
        distanceFromNormal: Double,
        readingsCount: Int,
        ctx: PatientMLContext
    ) -> [String: Double] {
        var f: [String: Double] = [
            "metric_current": current,
            "metric_avg_7d": avg7,
            "metric_avg_30d": avg30,
            "metric_std_7d": std7,
            "metric_pct_change_7d": pctChange7,
            "metric_pct_change_30d": pctChange30,
            "metric_min_7d": min7,
            "metric_max_7d": max7,
            "metric_distance_from_normal": distanceFromNormal,
            "readings_count": Double(readingsCount),
            "medication_count": Double(ctx.medicationCount),
            "med_days_since_start": ctx.medDaysSinceStart,
            "med_adherence_pct": ctx.medAdherencePct,
            "has_comorbidity_diabetes": ctx.hasDiabetes ? 1 : 0,
            "has_comorbidity_hypertension": ctx.hasHypertension ? 1 : 0,
            "has_comorbidity_cardiac": ctx.hasCardiac ? 1 : 0,
        ]

        // One-hot: drug classes
        for dc in Self.drugClasses {
            f["med_\(dc)"] = ctx.activeMedClasses.contains(dc) ? 1 : 0
        }

        // One-hot: metric type  (Swift enum → Python snake_case key)
        let metricKey = metricType.mlKey
        for mk in Self.metricKeys {
            f["metric_type_\(mk)"] = (mk == metricKey) ? 1 : 0
        }

        // One-hot: age bucket
        for ab in Self.ageBuckets {
            f["age_bucket_\(ab)"] = (ab == ctx.ageBucket) ? 1 : 0
        }

        return f
    }

    // MARK: Predict

    struct Prediction {
        let trend: HealthTrend
        let trendConfidence: Double
        let risk7Day: Double
        let medAssociation: Double
    }

    func predict(features: [String: Double]) -> Prediction? {
        guard isAvailable else { return nil }

        // Build ordered array matching featureNames
        let orderedValues = featureNames.map { features[$0] ?? 0.0 }

        // Create MLMultiArray or use DictionaryFeatureProvider
        guard let provider = try? MLDictionaryFeatureProvider(
            dictionary: Dictionary(
                uniqueKeysWithValues: zip(featureNames, orderedValues.map { MLFeatureValue(double: $0) })
            )
        ) else { return nil }

        // ── Trend ──
        guard let trendResult = try? trendModel?.prediction(from: provider) else { return nil }
        let trendLabel = trendResult.featureValue(for: "trend")?.stringValue ?? "stable"
        let trend = HealthTrend(coreMLLabel: trendLabel) ?? .stable

        // Confidence from class probabilities
        var confidence: Double = 1.0
        if let probs = trendResult.featureValue(for: "trendProbability")?.dictionaryValue as? [String: NSNumber] {
            confidence = probs[trendLabel]?.doubleValue ?? 0.5
        }

        // ── Risk ──
        var risk: Double = 0.0
        if let riskResult = try? riskModel?.prediction(from: provider),
           let val = riskResult.featureValue(for: "risk_7d")?.doubleValue {
            risk = min(max(val, 0), 1)   // clamp [0, 1]
        }

        // ── Med association ──
        var medAssoc: Double = 0.0
        if let medResult = try? medAssocModel?.prediction(from: provider),
           let val = medResult.featureValue(for: "med_association")?.doubleValue {
            medAssoc = min(max(val, 0), 1)
        }

        return Prediction(
            trend: trend,
            trendConfidence: confidence,
            risk7Day: risk,
            medAssociation: medAssoc
        )
    }
}

// MARK: - HealthMetricType → ML key mapping

extension HealthMetricType {
    /// Converts Swift enum case to Python / CoreML feature key.
    var mlKey: String {
        switch self {
        case .heartRate:              "heart_rate"
        case .bloodPressureSystolic:  "blood_pressure_systolic"
        case .bloodPressureDiastolic: "blood_pressure_diastolic"
        case .bloodOxygen:            "blood_oxygen"
        case .bloodSugar:             "blood_sugar"
        case .steps:                  "steps"
        case .sleepHours:             "sleep_hours"
        case .restingHeartRate:       "resting_heart_rate"
        case .respiratoryRate:        "respiratory_rate"
        case .bodyTemperature:        "body_temperature"
        case .hrv:                    "hrv_sdnn"
        case .vo2Max:                 "vo2_max"
        case .bodyFatPercentage:      "body_fat_percentage"
        case .bodyMassIndex:          "bmi"
        case .activeEnergy:           "active_energy"
        case .exerciseTime:           "exercise_time"
        case .distanceWalkingRunning: "distance_walking_running"
        case .flightsClimbed:         "flights_climbed"
        case .weight:                 "weight"
        case .height:                 "height"
        }
    }
}

// MARK: - MLInsightService

@MainActor
class MLInsightService: ObservableObject {

    @Published var overallStatus: OverallHealthStatus?
    @Published var metricInsights: [MetricInsight] = []
    @Published var isComputing: Bool = false

    /// Whether CoreML models are loaded and available for inference.
    @Published var coreMLAvailable: Bool = false

    /// Patient context for CoreML feature building.
    /// Views or services should update this when patient data is known.
    var patientContext = PatientMLContext()

    // ── Private ──
    private var metricHistory: [HealthMetricType: [MetricDataPoint]] = [:]
    private let coreML = CoreMLHealthEngine()

    init() {
        coreMLAvailable = coreML.isAvailable
        seedSampleData()
    }

    // MARK: - Public API

    /// Compute insights for all tracked metrics.
    func computeInsights(adherencePercentage: Double = 85) async {
        isComputing = true

        // Offload feature computation (safe — inputs are value types)
        try? await Task.sleep(for: .milliseconds(200))

        var insights: [MetricInsight] = []

        for metric in HealthMetricType.allCases {
            if let dataPoints = metricHistory[metric], dataPoints.count >= 3 {
                let insight = analyzeMetric(metric, dataPoints: dataPoints)
                insights.append(insight)
            }
        }

        metricInsights = insights

        let overall = computeOverallStatus(from: insights, adherence: adherencePercentage)
        overallStatus = overall

        isComputing = false
    }

    func insightForMetric(_ metric: HealthMetricType) -> MetricInsight? {
        metricInsights.first { $0.metricType == metric }
    }

    func dataPoints(for metric: HealthMetricType, days: Int = 7) -> [MetricDataPoint] {
        let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? Date()
        return (metricHistory[metric] ?? [])
            .filter { $0.date >= cutoff }
            .sorted { $0.date < $1.date }
    }

    func addDataPoint(_ metric: HealthMetricType, value: Double, source: String = "healthkit") {
        let point = MetricDataPoint(date: Date(), value: value, source: source)
        metricHistory[metric, default: []].append(point)
    }

    func integrateLabResult(testName: String, value: Double, date: Date) {
        let metric: HealthMetricType? = switch testName.lowercased() {
        case let s where s.contains("glucose") || s.contains("blood sugar") || s.contains("hba1c"):
            .bloodSugar
        case let s where s.contains("heart") || s.contains("pulse"):
            .heartRate
        case let s where s.contains("spo2") || s.contains("oxygen"):
            .bloodOxygen
        default:
            nil
        }
        if let metric {
            let point = MetricDataPoint(date: date, value: value, source: "lab")
            metricHistory[metric, default: []].append(point)
        }
    }

    // MARK: - Two-Tier Inference

    /// Analyse a single metric: try CoreML first, fall back to heuristic.
    private func analyzeMetric(
        _ metric: HealthMetricType,
        dataPoints: [MetricDataPoint]
    ) -> MetricInsight {
        let sorted = dataPoints.sorted { $0.date < $1.date }
        let values = sorted.map(\.value)
        let count  = values.count

        guard count >= 3 else {
            return makeInsight(metric, sorted: sorted, values: values, trend: .stable,
                               summary: "Insufficient data for trend analysis.", source: .heuristic)
        }

        guard let current = values.last else {
            return makeInsight(metric, sorted: sorted, values: values, trend: .stable,
                               summary: "No recent data available.", source: .heuristic)
        }
        let previous = values[count - 2]
        let avg7     = average(Array(values.suffix(7)))
        let avg30    = count >= 14 ? average(Array(values.suffix(min(count, 30)))) : nil
        let pctChange = previous != 0 ? ((current - previous) / previous) * 100 : nil

        // ── Attempt CoreML ──
        if coreML.isAvailable && count >= CoreMLHealthEngine.minDataPoints {
            let std7  = standardDeviation(Array(values.suffix(7)))
            let min7  = values.suffix(7).min() ?? current
            let max7  = values.suffix(7).max() ?? current
            let range = metric.normalRange
            let mid   = (range.low + range.high) / 2
            let halfSpan = max((range.high - range.low) / 2, 1e-6)
            let distNorm = (current - mid) / halfSpan

            // pct-change over prior 7d window
            let prev7Avg = count >= 14 ? average(Array(values.suffix(14).prefix(7))) : avg7
            let pct7 = prev7Avg != 0 ? (avg7 - prev7Avg) / abs(prev7Avg) * 100 : 0
            let pct30: Double = 0   // simplified — would need deeper history

            let features = coreML.buildFeatures(
                metricType: metric,
                current: current,
                avg7: avg7,
                avg30: avg30 ?? avg7,
                std7: std7,
                pctChange7: pct7,
                pctChange30: pct30,
                min7: min7,
                max7: max7,
                distanceFromNormal: distNorm,
                readingsCount: count,
                ctx: patientContext
            )

            if let pred = coreML.predict(features: features),
               pred.trendConfidence >= CoreMLHealthEngine.confidenceThreshold {

                let summary = buildSummary(metric: metric, trend: pred.trend, current: current)
                var recommendation = buildRecommendation(trend: pred.trend, metric: metric)

                // Clamp risky predictions — high risk triggers a doctor-consult prompt
                if pred.risk7Day >= CoreMLHealthEngine.highRiskThreshold {
                    recommendation = "Your \(metric.rawValue.lowercased()) may move outside the normal range soon. Consider consulting your doctor."
                }

                return MetricInsight(
                    metricType: metric,
                    trend: pred.trend,
                    trendConfidence: pred.trendConfidence,
                    risk7Day: pred.risk7Day,
                    medAssociationScore: pred.medAssociation,
                    currentValue: current,
                    previousValue: previous,
                    average7Day: avg7,
                    average30Day: avg30,
                    percentChange: pctChange,
                    dataPoints: sorted,
                    summary: summary,
                    recommendation: recommendation,
                    inferenceSource: .coreML
                )
            }
            // Confidence too low → fall through to heuristic
        }

        // ── Heuristic Fallback ──
        return heuristicAnalysis(
            metric: metric,
            sorted: sorted,
            values: values,
            current: current,
            previous: previous,
            avg7: avg7,
            avg30: avg30,
            pctChange: pctChange
        )
    }

    // MARK: - Heuristic Engine (unchanged logic, now explicit fallback)

    private func heuristicAnalysis(
        metric: HealthMetricType,
        sorted: [MetricDataPoint],
        values: [Double],
        current: Double,
        previous: Double,
        avg7: Double,
        avg30: Double?,
        pctChange: Double?
    ) -> MetricInsight {
        let range = metric.normalRange
        let last3 = Array(values.suffix(3))
        let movingToward = isMovingTowardNormal(last3, range: range, metric: metric)
        let movingAway   = isMovingAwayFromNormal(last3, range: range, metric: metric)

        let mean = average(values)
        let isStable = values.suffix(5).allSatisfy { abs($0 - mean) / max(mean, 1e-6) < 0.05 }

        let trend: HealthTrend
        let summary: String
        var recommendation: String?

        if movingToward && !isInNormalRange(current, range: range) {
            trend = .improving
            summary = "\(metric.rawValue) is trending toward normal range."
            recommendation = "Continue your current regimen. Values are moving in the right direction."
        } else if isInNormalRange(current, range: range) && isStable {
            trend = .stable
            summary = "\(metric.rawValue) is stable and within normal range."
        } else if movingAway || !isInNormalRange(current, range: range) {
            trend = .needsAttention
            let direction = current > range.high ? "above" : "below"
            summary = "\(metric.rawValue) is \(direction) normal range (\(Int(range.low))–\(Int(range.high)) \(metric.unit))."
            recommendation = "Consider consulting your doctor about your \(metric.rawValue.lowercased()) readings."
        } else if isStable {
            trend = .stable
            summary = "\(metric.rawValue) has been consistent over recent readings."
        } else {
            trend = .stable
            summary = "\(metric.rawValue) is within expected variation."
        }

        return MetricInsight(
            metricType: metric,
            trend: trend,
            trendConfidence: 1.0,   // heuristic is deterministic
            currentValue: current,
            previousValue: previous,
            average7Day: avg7,
            average30Day: avg30,
            percentChange: pctChange,
            dataPoints: sorted,
            summary: summary,
            recommendation: recommendation,
            inferenceSource: .heuristic
        )
    }

    // MARK: - Overall Status

    private func computeOverallStatus(
        from insights: [MetricInsight],
        adherence: Double
    ) -> OverallHealthStatus {
        let attentionCount  = insights.filter { $0.trend == .needsAttention }.count
        let improvingCount  = insights.filter { $0.trend == .improving }.count

        let classification: HealthTrend
        let summary: String

        if attentionCount >= 2 || adherence < 50 {
            classification = .needsAttention
            summary = "Multiple health metrics need attention. Please review your vitals and medication adherence."
        } else if attentionCount == 1 {
            if adherence >= 80 {
                classification = .stable
                summary = "Most metrics are stable. One area needs monitoring. Good medication adherence."
            } else {
                classification = .needsAttention
                summary = "A metric needs attention and medication adherence could improve."
            }
        } else if improvingCount >= 2 {
            classification = .improving
            summary = "Your health metrics are showing positive trends. Keep up the good work!"
        } else {
            classification = .stable
            summary = "Your vitals are stable and within normal ranges. Continue your current health routine."
        }

        return OverallHealthStatus(
            classification: classification,
            metricInsights: insights,
            adherencePercentage: adherence,
            summary: summary
        )
    }

    // MARK: - Helpers

    private func buildSummary(metric: HealthMetricType, trend: HealthTrend, current: Double) -> String {
        let range = metric.normalRange
        switch trend {
        case .improving:
            return "\(metric.rawValue) is trending toward normal range (model-assessed)."
        case .stable:
            return "\(metric.rawValue) is holding steady within expected bounds."
        case .needsAttention:
            let dir = current > range.high ? "above" : "below"
            return "\(metric.rawValue) is \(dir) normal range (\(Int(range.low))–\(Int(range.high)) \(metric.unit))."
        }
    }

    private func buildRecommendation(trend: HealthTrend, metric: HealthMetricType) -> String? {
        switch trend {
        case .improving:
            return "Keep up your current routine — values are moving in the right direction."
        case .stable:
            return nil
        case .needsAttention:
            return "Consider discussing your \(metric.rawValue.lowercased()) readings with your doctor."
        }
    }

    private func makeInsight(
        _ metric: HealthMetricType,
        sorted: [MetricDataPoint],
        values: [Double],
        trend: HealthTrend,
        summary: String,
        source: MetricInsight.InferenceSource
    ) -> MetricInsight {
        MetricInsight(
            metricType: metric,
            trend: trend,
            currentValue: values.last ?? 0,
            average7Day: average(values),
            dataPoints: sorted,
            summary: summary,
            inferenceSource: source
        )
    }

    private func isInNormalRange(_ value: Double, range: (low: Double, high: Double)) -> Bool {
        value >= range.low && value <= range.high
    }

    private func isMovingTowardNormal(_ values: [Double], range: (low: Double, high: Double), metric: HealthMetricType) -> Bool {
        guard values.count >= 3 else { return false }
        let mid = (range.low + range.high) / 2
        let distances = values.map { abs($0 - mid) }
        return zip(distances.dropFirst(), distances).allSatisfy { $0.0 < $0.1 }
    }

    private func isMovingAwayFromNormal(_ values: [Double], range: (low: Double, high: Double), metric: HealthMetricType) -> Bool {
        guard values.count >= 3 else { return false }
        let mid = (range.low + range.high) / 2
        let distances = values.map { abs($0 - mid) }
        return zip(distances.dropFirst(), distances).allSatisfy { $0.0 > $0.1 }
    }

    private func average(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        return values.reduce(0, +) / Double(values.count)
    }

    private func standardDeviation(_ values: [Double]) -> Double {
        guard values.count > 1 else { return 0 }
        let avg = average(values)
        let variance = values.reduce(0) { $0 + ($1 - avg) * ($1 - avg) } / Double(values.count)
        return variance.squareRoot()
    }

    // MARK: - Persist Insights to SwiftData

    func persistInsights(to context: ModelContext) {
        for insight in metricInsights {
            let dpData = (try? JSONEncoder().encode(insight.dataPoints)) ?? Data()
            let entry = ProgressionInsight(
                patientId: UUID(),
                metricType: insight.metricType.rawValue,
                trend: insight.trend.rawValue,
                dataPoints: dpData
            )
            context.insert(entry)
        }
        try? context.save()
    }

    // MARK: - Sample Data Seeding

    private func seedSampleData() {
        let calendar = Calendar.current
        let now = Date()

        metricHistory[.heartRate] = (0..<14).map { dayOffset in
            let date = calendar.date(byAdding: .day, value: -(13 - dayOffset), to: now) ?? now
            let base: Double = 82 - Double(dayOffset) * 0.5
            let noise = Double.random(in: -2...2)
            return MetricDataPoint(date: date, value: max(60, base + noise))
        }

        metricHistory[.bloodPressureSystolic] = (0..<14).map { dayOffset in
            let date = calendar.date(byAdding: .day, value: -(13 - dayOffset), to: now)!
            return MetricDataPoint(date: date, value: 118 + Double.random(in: -4...4))
        }

        metricHistory[.bloodOxygen] = (0..<14).map { dayOffset in
            let date = calendar.date(byAdding: .day, value: -(13 - dayOffset), to: now)!
            return MetricDataPoint(date: date, value: min(100, 97.5 + Double.random(in: -1...0.5)))
        }

        metricHistory[.bloodSugar] = (0..<14).map { dayOffset in
            let date = calendar.date(byAdding: .day, value: -(13 - dayOffset), to: now)!
            let base: Double = 130 - Double(dayOffset) * 2.5
            return MetricDataPoint(date: date, value: max(70, base + Double.random(in: -3...3)))
        }

        metricHistory[.steps] = (0..<14).map { dayOffset in
            let date = calendar.date(byAdding: .day, value: -(13 - dayOffset), to: now)!
            return MetricDataPoint(date: date, value: Double.random(in: 3500...9000))
        }

        metricHistory[.restingHeartRate] = (0..<14).map { dayOffset in
            let date = calendar.date(byAdding: .day, value: -(13 - dayOffset), to: now)!
            return MetricDataPoint(date: date, value: 65 + Double.random(in: -2...2))
        }

        metricHistory[.respiratoryRate] = (0..<14).map { dayOffset in
            let date = calendar.date(byAdding: .day, value: -(13 - dayOffset), to: now)!
            return MetricDataPoint(date: date, value: 16 + Double.random(in: -1...1))
        }

        metricHistory[.sleepHours] = (0..<14).map { dayOffset in
            let date = calendar.date(byAdding: .day, value: -(13 - dayOffset), to: now)!
            return MetricDataPoint(date: date, value: 7.5 + Double.random(in: -0.5...0.5))
        }
    }
}
