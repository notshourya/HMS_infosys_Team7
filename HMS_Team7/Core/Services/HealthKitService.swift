//
//  HealthKitService.swift
//  HMS
//
//  Hospital Management System — HealthKit Integration
//
//  Privacy-first design:
//  - Read-only vitals from HealthKit (HR, BP, SpO2, steps, sleep)
//  - Data NEVER leaves device — stays in HealthKit + SwiftData
//  - Used only for on-device dashboard, trend visualization, and CoreML insights
//  - Even computed insights never sync to Supabase
//

import SwiftUI
import HealthKit
import Combine

// MARK: - Health Metric Types

enum HealthMetricType: String, CaseIterable, Identifiable, Codable {
    case heartRate = "Heart Rate"
    case bloodPressureSystolic = "Blood Pressure (Systolic)"
    case bloodPressureDiastolic = "Blood Pressure (Diastolic)"
    case bloodOxygen = "Blood Oxygen"
    case bloodSugar = "Blood Sugar"
    case steps = "Steps"
    case sleepHours = "Sleep"
    case restingHeartRate = "Resting Heart Rate"
    case respiratoryRate = "Respiratory Rate"
    // — Extended (Medical Profile) —
    case bodyTemperature = "Body Temperature"
    case hrv = "Heart Rate Variability"
    case vo2Max = "VO2 Max"
    case bodyFatPercentage = "Body Fat %"
    case bodyMassIndex = "BMI"
    case activeEnergy = "Active Energy"
    case exerciseTime = "Exercise Time"
    case distanceWalkingRunning = "Distance"
    case flightsClimbed = "Flights Climbed"
    case weight = "Weight"
    case height = "Height"

    var id: String { rawValue }

    var unit: String {
        switch self {
        case .heartRate, .restingHeartRate: "BPM"
        case .bloodPressureSystolic, .bloodPressureDiastolic: "mmHg"
        case .bloodOxygen, .bodyFatPercentage: "%"
        case .bloodSugar: "mg/dL"
        case .steps: "steps"
        case .sleepHours: "hrs"
        case .respiratoryRate: "breaths/min"
        case .bodyTemperature: "°F"
        case .hrv: "ms"
        case .vo2Max: "mL/kg/min"
        case .bodyMassIndex: ""
        case .activeEnergy: "kcal"
        case .exerciseTime: "min"
        case .distanceWalkingRunning: "km"
        case .flightsClimbed: "flights"
        case .weight: "kg"
        case .height: "cm"
        }
    }

    var icon: String {
        switch self {
        case .heartRate: "heart.fill"
        case .restingHeartRate: "heart.circle.fill"
        case .bloodPressureSystolic, .bloodPressureDiastolic: "heart.text.clipboard"
        case .bloodOxygen: "lungs.fill"
        case .bloodSugar: "drop.fill"
        case .steps: "figure.walk"
        case .sleepHours: "bed.double.fill"
        case .respiratoryRate: "wind"
        case .bodyTemperature: "thermometer.medium"
        case .hrv: "waveform.ecg"
        case .vo2Max: "flame.fill"
        case .bodyFatPercentage: "figure.arms.open"
        case .bodyMassIndex: "figure.stand"
        case .activeEnergy: "bolt.fill"
        case .exerciseTime: "timer"
        case .distanceWalkingRunning: "figure.walk.motion"
        case .flightsClimbed: "figure.stairs"
        case .weight: "scalemass"
        case .height: "ruler"
        }
    }

    var color: Color {
        switch self {
        case .heartRate: .red
        case .restingHeartRate: .pink
        case .bloodPressureSystolic: .orange
        case .bloodPressureDiastolic: .yellow
        case .bloodOxygen: .cyan
        case .bloodSugar: .purple
        case .steps: .green
        case .sleepHours: .indigo
        case .respiratoryRate: .teal
        case .bodyTemperature: .orange
        case .hrv: .pink
        case .vo2Max: .red
        case .bodyFatPercentage: .brown
        case .bodyMassIndex: .purple
        case .activeEnergy: .yellow
        case .exerciseTime: .green
        case .distanceWalkingRunning: .blue
        case .flightsClimbed: .mint
        case .weight: .gray
        case .height: .blue
        }
    }

    /// Normal range (low, high) for adult reference
    var normalRange: (low: Double, high: Double) {
        switch self {
        case .heartRate: (60, 100)
        case .bloodPressureSystolic: (90, 120)
        case .bloodPressureDiastolic: (60, 80)
        case .bloodOxygen: (95, 100)
        case .bloodSugar: (70, 100)
        case .respiratoryRate: (12, 20)
        case .restingHeartRate: (50, 80)
        case .steps: (5000, 15000)
        case .sleepHours: (7, 9)
        case .bodyTemperature: (97, 99)
        case .hrv: (20, 100)
        case .vo2Max: (30, 60)
        case .bodyFatPercentage: (10, 30)
        case .bodyMassIndex: (18.5, 25)
        case .activeEnergy: (200, 800)
        case .exerciseTime: (20, 60)
        case .distanceWalkingRunning: (3, 10)
        case .flightsClimbed: (3, 15)
        case .weight: (50, 100)
        case .height: (150, 200)
        }
    }

    /// For steps, higher is better. For most vitals, in-range is best.
    var higherIsBetter: Bool {
        self == .steps
    }
}

// MARK: - HealthKit Characteristics (pre-fill onboarding)

struct HKCharacteristicsData {
    var bloodType: String?
    var biologicalSex: String?   // "Male" | "Female" | "Other"
    var dateOfBirth: Date?
    var heightCm: Double?
    var weightKg: Double?

    var hasAnyData: Bool {
        bloodType != nil || biologicalSex != nil || dateOfBirth != nil
        || heightCm != nil || weightKg != nil
    }
}

// MARK: - Health Data Point

struct HealthDataPoint: Identifiable, Sendable {
    let id = UUID()
    let metric: HealthMetricType
    let value: Double
    let date: Date
    let source: HealthMetricSource
}

// MARK: - Health Summary

struct HealthSummary: Sendable {
    var latestHeartRate: Double?
    var latestBloodOxygen: Double?
    var latestSystolic: Double?
    var latestDiastolic: Double?
    var todaySteps: Double?
    var lastNightSleep: Double?
    var restingHeartRate: Double?
    var respiratoryRate: Double?

    var weeklyHeartRates: [HealthDataPoint] = []
    var weeklySteps: [HealthDataPoint] = []
    var weeklySleep: [HealthDataPoint] = []
}

// MARK: - HealthKit Service

@MainActor
class HealthKitService: ObservableObject {

    // MARK: - Published State

    @Published var isAuthorized: Bool = false
    @Published var isLoading: Bool = false
    @Published var authorizationError: String?
    @Published var healthSummary: HealthSummary = HealthSummary()
    @Published var recentDataPoints: [HealthDataPoint] = []
    @Published var hkCharacteristics: HKCharacteristicsData = HKCharacteristicsData()

    // MARK: - Private

    private let healthStore: HKHealthStore?
    private let isAvailable: Bool

    // MARK: - HKQuantityTypes we read

    private let readTypes: Set<HKSampleType> = {
        var types = Set<HKSampleType>()
        // Existing vitals
        if let hr = HKQuantityType.quantityType(forIdentifier: .heartRate) { types.insert(hr) }
        if let rhr = HKQuantityType.quantityType(forIdentifier: .restingHeartRate) { types.insert(rhr) }
        if let sys = HKQuantityType.quantityType(forIdentifier: .bloodPressureSystolic) { types.insert(sys) }
        if let dia = HKQuantityType.quantityType(forIdentifier: .bloodPressureDiastolic) { types.insert(dia) }
        if let spo2 = HKQuantityType.quantityType(forIdentifier: .oxygenSaturation) { types.insert(spo2) }
        if let steps = HKQuantityType.quantityType(forIdentifier: .stepCount) { types.insert(steps) }
        if let rr = HKQuantityType.quantityType(forIdentifier: .respiratoryRate) { types.insert(rr) }
        if let sleep = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) { types.insert(sleep) }

        // Extended — Body Measurements
        if let wt = HKQuantityType.quantityType(forIdentifier: .bodyMass) { types.insert(wt) }
        if let ht = HKQuantityType.quantityType(forIdentifier: .height) { types.insert(ht) }
        if let bmi = HKQuantityType.quantityType(forIdentifier: .bodyMassIndex) { types.insert(bmi) }
        if let bf = HKQuantityType.quantityType(forIdentifier: .bodyFatPercentage) { types.insert(bf) }
        if let lbm = HKQuantityType.quantityType(forIdentifier: .leanBodyMass) { types.insert(lbm) }

        // Extended — Vital Signs
        if let temp = HKQuantityType.quantityType(forIdentifier: .bodyTemperature) { types.insert(temp) }
        if let hrv = HKQuantityType.quantityType(forIdentifier: .heartRateVariabilitySDNN) { types.insert(hrv) }

        // Extended — Metabolic
        if let gl = HKQuantityType.quantityType(forIdentifier: .bloodGlucose) { types.insert(gl) }
        if let vo2 = HKQuantityType.quantityType(forIdentifier: .vo2Max) { types.insert(vo2) }

        // Extended — Activity
        if let ae = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned) { types.insert(ae) }
        if let ex = HKQuantityType.quantityType(forIdentifier: .appleExerciseTime) { types.insert(ex) }
        if let dist = HKQuantityType.quantityType(forIdentifier: .distanceWalkingRunning) { types.insert(dist) }
        if let fc = HKQuantityType.quantityType(forIdentifier: .flightsClimbed) { types.insert(fc) }

        return types
    }()

    init() {
        if HKHealthStore.isHealthDataAvailable() {
            self.healthStore = HKHealthStore()
            self.isAvailable = true
        } else {
            self.healthStore = nil
            self.isAvailable = false
        }
    }

    // MARK: - Authorization

    /// Lightweight authorization for just characteristics (DOB, sex, blood type).
    /// Called early in onboarding (Personal step) so fields can be pre-filled
    /// before the full Health step requests vitals permissions.
    func requestCharacteristicsAuthorization() async {
        guard let healthStore, isAvailable else { return }
        var types: Set<HKObjectType> = []
        for id: HKCharacteristicTypeIdentifier in [.bloodType, .biologicalSex, .dateOfBirth] {
            if let t = HKCharacteristicType.characteristicType(forIdentifier: id) {
                types.insert(t)
            }
        }
        try? await healthStore.requestAuthorization(toShare: [], read: types)
    }

    /// Request HealthKit read authorization. Returns true if granted.
    func requestAuthorization() async -> Bool {
        guard let healthStore, isAvailable else {
            authorizationError = "HealthKit is not available on this device."
            return false
        }

        do {
            // Combine sample types + characteristic types into Set<HKObjectType>
            var allReadTypes: Set<HKObjectType> = []
            for type in readTypes { allReadTypes.insert(type) }
            for id: HKCharacteristicTypeIdentifier in [.bloodType, .biologicalSex, .dateOfBirth] {
                if let t = HKCharacteristicType.characteristicType(forIdentifier: id) {
                    allReadTypes.insert(t)
                }
            }
            try await healthStore.requestAuthorization(toShare: [], read: allReadTypes)
            isAuthorized = true
            authorizationError = nil
            return true
        } catch {
            authorizationError = error.localizedDescription
            return false
        }
    }

    /// Fetch user characteristics (blood type, DOB, height, weight) for onboarding pre-fill.
    func fetchCharacteristics() async {
        guard let healthStore, isAvailable else { return }

        var chars = HKCharacteristicsData()

        // Synchronous characteristic reads
        if let btObj = try? healthStore.bloodType() {
            chars.bloodType = bloodTypeString(btObj.bloodType)
        }
        if let sexObj = try? healthStore.biologicalSex() {
            chars.biologicalSex = biologicalSexString(sexObj.biologicalSex)
        }
        if let dobComponents = try? healthStore.dateOfBirthComponents(),
           let dob = Calendar.current.date(from: dobComponents) {
            chars.dateOfBirth = dob
        }

        // Quantity samples for height & weight
        let cmUnit = HKUnit.meterUnit(with: .centi)
        let kgUnit = HKUnit.gramUnit(with: .kilo)
        chars.heightCm = await fetchLatestQuantity(store: healthStore, identifier: .height, unit: cmUnit)
        chars.weightKg = await fetchLatestQuantity(store: healthStore, identifier: .bodyMass, unit: kgUnit)

        self.hkCharacteristics = chars
    }

    private func biologicalSexString(_ sex: HKBiologicalSex) -> String? {
        switch sex {
        case .male:   return "Male"
        case .female: return "Female"
        case .other:  return "Other"
        default: return nil
        }
    }

    private func bloodTypeString(_ type: HKBloodType) -> String? {
        switch type {
        case .aPositive:  return "A+"
        case .aNegative:  return "A-"
        case .bPositive:  return "B+"
        case .bNegative:  return "B-"
        case .abPositive: return "AB+"
        case .abNegative: return "AB-"
        case .oPositive:  return "O+"
        case .oNegative:  return "O-"
        default: return nil
        }
    }

    /// Check current authorization status for a key type
    func checkAuthorizationStatus() -> HKAuthorizationStatus {
        guard let healthStore,
              let hrType = HKQuantityType.quantityType(forIdentifier: .heartRate) else {
            return .notDetermined
        }
        return healthStore.authorizationStatus(for: hrType)
    }

    // MARK: - Fetch All Vitals

    /// Fetch latest vitals and populate healthSummary. All data stays on-device.
    func fetchAllVitals() async {
        guard let healthStore, isAvailable, isAuthorized else { return }

        isLoading = true
        defer { isLoading = false }

        var summary = HealthSummary()

        // Fetch latest values in parallel
        async let heartRate = fetchLatestQuantity(store: healthStore, identifier: .heartRate, unit: HKUnit.count().unitDivided(by: .minute()))
        async let restingHR = fetchLatestQuantity(store: healthStore, identifier: .restingHeartRate, unit: HKUnit.count().unitDivided(by: .minute()))
        async let systolic = fetchLatestQuantity(store: healthStore, identifier: .bloodPressureSystolic, unit: HKUnit.millimeterOfMercury())
        async let diastolic = fetchLatestQuantity(store: healthStore, identifier: .bloodPressureDiastolic, unit: HKUnit.millimeterOfMercury())
        async let spo2 = fetchLatestQuantity(store: healthStore, identifier: .oxygenSaturation, unit: HKUnit.percent())
        async let respRate = fetchLatestQuantity(store: healthStore, identifier: .respiratoryRate, unit: HKUnit.count().unitDivided(by: .minute()))

        summary.latestHeartRate = await heartRate
        summary.restingHeartRate = await restingHR
        summary.latestSystolic = await systolic
        summary.latestDiastolic = await diastolic
        summary.latestBloodOxygen = await spo2.map { $0 * 100 }  // Convert 0.0-1.0 → 0-100
        summary.respiratoryRate = await respRate

        // Fetch today's step count
        summary.todaySteps = await fetchTodaySteps(store: healthStore)

        // Fetch last night's sleep
        summary.lastNightSleep = await fetchLastNightSleep(store: healthStore)

        // Fetch weekly data for trends
        summary.weeklyHeartRates = await fetchWeeklyData(store: healthStore, identifier: .heartRate, unit: HKUnit.count().unitDivided(by: .minute()), metric: .heartRate)
        summary.weeklySteps = await fetchWeeklySteps(store: healthStore)
        summary.weeklySleep = await fetchWeeklySleep(store: healthStore)

        self.healthSummary = summary

        // Build recent data points for display
        var dataPoints: [HealthDataPoint] = []
        if let hr = summary.latestHeartRate {
            dataPoints.append(HealthDataPoint(metric: .heartRate, value: hr, date: Date(), source: .healthkit))
        }
        if let spo2Val = summary.latestBloodOxygen {
            dataPoints.append(HealthDataPoint(metric: .bloodOxygen, value: spo2Val, date: Date(), source: .healthkit))
        }
        if let sys = summary.latestSystolic {
            dataPoints.append(HealthDataPoint(metric: .bloodPressureSystolic, value: sys, date: Date(), source: .healthkit))
        }
        if let steps = summary.todaySteps {
            dataPoints.append(HealthDataPoint(metric: .steps, value: steps, date: Date(), source: .healthkit))
        }
        if let sleep = summary.lastNightSleep {
            dataPoints.append(HealthDataPoint(metric: .sleepHours, value: sleep, date: Date(), source: .healthkit))
        }
        if let rhr = summary.restingHeartRate {
            dataPoints.append(HealthDataPoint(metric: .restingHeartRate, value: rhr, date: Date(), source: .healthkit))
        }
        self.recentDataPoints = dataPoints
    }

    // MARK: - Extended Vitals for Medical Profile

    /// Fetch all vitals into a VitalsSnapshot for PatientMedicalProfile integration.
    func fetchExtendedVitals() async -> VitalsSnapshot? {
        guard let healthStore, isAvailable, isAuthorized else { return nil }

        let bpm = HKUnit.count().unitDivided(by: .minute())
        let mmHg = HKUnit.millimeterOfMercury()
        let pct = HKUnit.percent()
        let mgDL = HKUnit.gramUnit(with: .milli).unitDivided(by: HKUnit.literUnit(with: .deci))
        let degF = HKUnit.degreeFahrenheit()
        let ms = HKUnit.secondUnit(with: .milli)
        let kg = HKUnit.gramUnit(with: .kilo)
        let cm = HKUnit.meterUnit(with: .centi)
        let kcal = HKUnit.kilocalorie()
        let min = HKUnit.minute()

        async let hr = fetchLatestQuantity(store: healthStore, identifier: .heartRate, unit: bpm)
        async let rhr = fetchLatestQuantity(store: healthStore, identifier: .restingHeartRate, unit: bpm)
        async let sys = fetchLatestQuantity(store: healthStore, identifier: .bloodPressureSystolic, unit: mmHg)
        async let dia = fetchLatestQuantity(store: healthStore, identifier: .bloodPressureDiastolic, unit: mmHg)
        async let spo2 = fetchLatestQuantity(store: healthStore, identifier: .oxygenSaturation, unit: pct)
        async let gl = fetchLatestQuantity(store: healthStore, identifier: .bloodGlucose, unit: mgDL)
        async let temp = fetchLatestQuantity(store: healthStore, identifier: .bodyTemperature, unit: degF)
        async let rr = fetchLatestQuantity(store: healthStore, identifier: .respiratoryRate, unit: bpm)
        async let hrv = fetchLatestQuantity(store: healthStore, identifier: .heartRateVariabilitySDNN, unit: ms)
        async let wt = fetchLatestQuantity(store: healthStore, identifier: .bodyMass, unit: kg)
        async let ht = fetchLatestQuantity(store: healthStore, identifier: .height, unit: cm)
        async let bf = fetchLatestQuantity(store: healthStore, identifier: .bodyFatPercentage, unit: pct)
        async let lbm = fetchLatestQuantity(store: healthStore, identifier: .leanBodyMass, unit: kg)
        async let vo2 = fetchLatestQuantity(store: healthStore, identifier: .vo2Max, unit: HKUnit.literUnit(with: .milli).unitDivided(by: kg.unitDivided(by: min)))
        async let ae = fetchLatestQuantity(store: healthStore, identifier: .activeEnergyBurned, unit: kcal)
        async let ex = fetchLatestQuantity(store: healthStore, identifier: .appleExerciseTime, unit: min)
        async let dist = fetchLatestQuantity(store: healthStore, identifier: .distanceWalkingRunning, unit: HKUnit.meter())
        async let fc = fetchLatestQuantity(store: healthStore, identifier: .flightsClimbed, unit: HKUnit.count())
        async let steps = fetchTodaySteps(store: healthStore)
        async let sleep = fetchLastNightSleep(store: healthStore)

        let snapshot = VitalsSnapshot(
            heartRate: await hr,
            restingHeartRate: await rhr,
            bpSystolic: await sys,
            bpDiastolic: await dia,
            bloodOxygen: await spo2.map { $0 * 100 },
            bloodGlucose: await gl,
            bodyTemperature: await temp,
            respiratoryRate: await rr,
            hrv: await hrv,
            atrialFibBurden: nil,
            weight: await wt,
            height: await ht,
            bodyFatPct: await bf.map { $0 * 100 },
            leanBodyMass: await lbm,
            waistCircumference: nil,
            vo2Max: await vo2,
            steps: await steps,
            sleepHours: await sleep,
            activeEnergy: await ae,
            exerciseMinutes: await ex,
            distanceWalkRun: await dist.map { $0 / 1000 },
            flightsClimbed: await fc,
            dietaryEnergy: nil,
            timestamp: Date()
        )
        return snapshot
    }

    // MARK: - Individual Fetch Helpers

    /// Fetch the most recent sample for a given quantity type
    private func fetchLatestQuantity(store: HKHealthStore, identifier: HKQuantityTypeIdentifier, unit: HKUnit) async -> Double? {
        guard let quantityType = HKQuantityType.quantityType(forIdentifier: identifier) else { return nil }

        let sortDescriptor = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)
        let predicate = HKQuery.predicateForSamples(withStart: Calendar.current.date(byAdding: .day, value: -7, to: Date()), end: Date(), options: .strictEndDate)

        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: quantityType,
                predicate: predicate,
                limit: 1,
                sortDescriptors: [sortDescriptor]
            ) { _, samples, _ in
                guard let sample = samples?.first as? HKQuantitySample else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: sample.quantity.doubleValue(for: unit))
            }
            store.execute(query)
        }
    }

    /// Fetch today's total step count
    private func fetchTodaySteps(store: HKHealthStore) async -> Double? {
        guard let stepsType = HKQuantityType.quantityType(forIdentifier: .stepCount) else { return nil }

        let calendar = Calendar.current
        let startOfDay = calendar.startOfDay(for: Date())
        let predicate = HKQuery.predicateForSamples(withStart: startOfDay, end: Date(), options: .strictStartDate)

        return await withCheckedContinuation { continuation in
            let query = HKStatisticsQuery(
                quantityType: stepsType,
                quantitySamplePredicate: predicate,
                options: .cumulativeSum
            ) { _, result, _ in
                guard let sum = result?.sumQuantity() else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: sum.doubleValue(for: .count()))
            }
            store.execute(query)
        }
    }

    /// Fetch last night's sleep duration in hours
    private func fetchLastNightSleep(store: HKHealthStore) async -> Double? {
        guard let sleepType = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) else { return nil }

        let calendar = Calendar.current
        let now = Date()
        // Look back 24 hours
        let startDate = calendar.date(byAdding: .hour, value: -24, to: now) ?? now
        let predicate = HKQuery.predicateForSamples(withStart: startDate, end: now, options: .strictEndDate)
        let sortDescriptor = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)

        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: sleepType,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [sortDescriptor]
            ) { _, samples, _ in
                guard let sleepSamples = samples as? [HKCategorySample] else {
                    continuation.resume(returning: nil)
                    return
                }

                // Sum asleep categories (not inBed)
                let asleepValues: Set<Int> = [
                    HKCategoryValueSleepAnalysis.asleepCore.rawValue,
                    HKCategoryValueSleepAnalysis.asleepDeep.rawValue,
                    HKCategoryValueSleepAnalysis.asleepREM.rawValue,
                    HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue
                ]

                let totalSeconds = sleepSamples
                    .filter { asleepValues.contains($0.value) }
                    .reduce(0.0) { $0 + $1.endDate.timeIntervalSince($1.startDate) }

                let hours = totalSeconds / 3600.0
                continuation.resume(returning: hours > 0 ? hours : nil)
            }
            store.execute(query)
        }
    }

    /// Fetch weekly data points for a quantity type
    private func fetchWeeklyData(store: HKHealthStore, identifier: HKQuantityTypeIdentifier, unit: HKUnit, metric: HealthMetricType) async -> [HealthDataPoint] {
        guard let quantityType = HKQuantityType.quantityType(forIdentifier: identifier) else { return [] }

        let calendar = Calendar.current
        let endDate = Date()
        guard let startDate = calendar.date(byAdding: .day, value: -7, to: endDate) else { return [] }

        let predicate = HKQuery.predicateForSamples(withStart: startDate, end: endDate, options: .strictEndDate)
        let sortDescriptor = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)

        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: quantityType,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [sortDescriptor]
            ) { _, samples, _ in
                guard let quantitySamples = samples as? [HKQuantitySample] else {
                    continuation.resume(returning: [])
                    return
                }

                let dataPoints = quantitySamples.map { sample in
                    HealthDataPoint(
                        metric: metric,
                        value: sample.quantity.doubleValue(for: unit),
                        date: sample.startDate,
                        source: .healthkit
                    )
                }
                continuation.resume(returning: dataPoints)
            }
            store.execute(query)
        }
    }

    /// Fetch daily step totals for the past week
    private func fetchWeeklySteps(store: HKHealthStore) async -> [HealthDataPoint] {
        guard let stepsType = HKQuantityType.quantityType(forIdentifier: .stepCount) else { return [] }

        let calendar = Calendar.current
        let endDate = Date()
        var dataPoints: [HealthDataPoint] = []

        for dayOffset in (0..<7).reversed() {
            guard let date = calendar.date(byAdding: .day, value: -dayOffset, to: endDate) else { continue }
            let startOfDay = calendar.startOfDay(for: date)
            guard let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) else { continue }

            let predicate = HKQuery.predicateForSamples(withStart: startOfDay, end: endOfDay, options: .strictStartDate)

            let steps: Double? = await withCheckedContinuation { continuation in
                let query = HKStatisticsQuery(
                    quantityType: stepsType,
                    quantitySamplePredicate: predicate,
                    options: .cumulativeSum
                ) { _, result, _ in
                    continuation.resume(returning: result?.sumQuantity()?.doubleValue(for: .count()))
                }
                store.execute(query)
            }

            if let steps {
                dataPoints.append(HealthDataPoint(metric: .steps, value: steps, date: startOfDay, source: .healthkit))
            }
        }

        return dataPoints
    }

    /// Fetch daily sleep totals for the past week
    private func fetchWeeklySleep(store: HKHealthStore) async -> [HealthDataPoint] {
        guard let sleepType = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) else { return [] }

        let calendar = Calendar.current
        let endDate = Date()
        var dataPoints: [HealthDataPoint] = []

        let asleepValues: Set<Int> = [
            HKCategoryValueSleepAnalysis.asleepCore.rawValue,
            HKCategoryValueSleepAnalysis.asleepDeep.rawValue,
            HKCategoryValueSleepAnalysis.asleepREM.rawValue,
            HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue
        ]

        for dayOffset in (0..<7).reversed() {
            guard let date = calendar.date(byAdding: .day, value: -dayOffset, to: endDate) else { continue }
            let startOfDay = calendar.startOfDay(for: date)
            guard let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) else { continue }

            let predicate = HKQuery.predicateForSamples(withStart: startOfDay, end: endOfDay, options: .strictEndDate)
            let sortDescriptor = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)

            let hours: Double? = await withCheckedContinuation { continuation in
                let query = HKSampleQuery(
                    sampleType: sleepType,
                    predicate: predicate,
                    limit: HKObjectQueryNoLimit,
                    sortDescriptors: [sortDescriptor]
                ) { _, samples, _ in
                    guard let sleepSamples = samples as? [HKCategorySample] else {
                        continuation.resume(returning: nil)
                        return
                    }
                    let totalSeconds = sleepSamples
                        .filter { asleepValues.contains($0.value) }
                        .reduce(0.0) { $0 + $1.endDate.timeIntervalSince($1.startDate) }
                    let hrs = totalSeconds / 3600.0
                    continuation.resume(returning: hrs > 0 ? hrs : nil)
                }
                store.execute(query)
            }

            if let hours {
                dataPoints.append(HealthDataPoint(metric: .sleepHours, value: hours, date: startOfDay, source: .healthkit))
            }
        }

        return dataPoints
    }

    // MARK: - HealthKit Availability

    var healthKitAvailable: Bool { isAvailable }

    /// Generate mock data for Simulator / preview
    func loadMockData() {
        var summary = HealthSummary()
        summary.latestHeartRate = 72
        summary.restingHeartRate = 62
        summary.latestBloodOxygen = 98
        summary.latestSystolic = 118
        summary.latestDiastolic = 76
        summary.todaySteps = 6842
        summary.lastNightSleep = 7.3
        summary.respiratoryRate = 16

        let calendar = Calendar.current
        let now = Date()

        // Generate weekly mock HR data
        summary.weeklyHeartRates = (0..<7).map { dayOffset in
            let date = calendar.date(byAdding: .day, value: -dayOffset, to: now) ?? now
            return HealthDataPoint(metric: .heartRate, value: Double.random(in: 65...85), date: date, source: .healthkit)
        }.reversed()

        // Generate weekly mock steps
        summary.weeklySteps = (0..<7).map { dayOffset in
            let date = calendar.date(byAdding: .day, value: -dayOffset, to: now) ?? now
            return HealthDataPoint(metric: .steps, value: Double.random(in: 3000...12000), date: date, source: .healthkit)
        }.reversed()

        // Generate weekly mock sleep
        summary.weeklySleep = (0..<7).map { dayOffset in
            let date = calendar.date(byAdding: .day, value: -dayOffset, to: now) ?? now
            return HealthDataPoint(metric: .sleepHours, value: Double.random(in: 5.5...9.0), date: date, source: .healthkit)
        }.reversed()

        self.healthSummary = summary

        self.recentDataPoints = [
            HealthDataPoint(metric: .heartRate, value: 72, date: now, source: .healthkit),
            HealthDataPoint(metric: .bloodOxygen, value: 98, date: now, source: .healthkit),
            HealthDataPoint(metric: .bloodPressureSystolic, value: 118, date: now, source: .healthkit),
            HealthDataPoint(metric: .steps, value: 6842, date: now, source: .healthkit),
            HealthDataPoint(metric: .sleepHours, value: 7.3, date: now, source: .healthkit),
            HealthDataPoint(metric: .restingHeartRate, value: 62, date: now, source: .healthkit),
        ]

        self.isAuthorized = true
    }
}
