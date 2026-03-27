//
//  PatientAccessibilitySettings.swift
//  HMS_Team7
//
//  Persisted accessibility preferences for the patient side.
//  Injected as an EnvironmentObject at PatientContentView level.
//

import SwiftUI
import Combine

final class PatientAccessibilitySettings: ObservableObject {

    private enum StorageKey {
        static let largeText = "a11y_largeText"
        static let colorblind = "a11y_colorblind"
        static let reduceMotion = "a11y_reduceMotion"
        static let reduceTransparency = "a11y_reduceTransparency"
        static let plainLanguage = "a11y_plainLanguage"
        static let largerTouchTargets = "a11y_largerTouchTargets"
        static let readAloud = "a11y_readAloud"
    }

    // MARK: - Persisted prefs (UserDefaults-backed @Published)

    @Published var largeTextEnabled: Bool {
        didSet { UserDefaults.standard.set(largeTextEnabled, forKey: StorageKey.largeText) }
    }

    @Published var colorblindModeEnabled: Bool {
        didSet { UserDefaults.standard.set(colorblindModeEnabled, forKey: StorageKey.colorblind) }
    }

    @Published var reduceMotionEnabled: Bool {
        didSet { UserDefaults.standard.set(reduceMotionEnabled, forKey: StorageKey.reduceMotion) }
    }

    @Published var reduceTransparencyEnabled: Bool {
        didSet { UserDefaults.standard.set(reduceTransparencyEnabled, forKey: StorageKey.reduceTransparency) }
    }

    @Published var plainLanguageEnabled: Bool {
        didSet { UserDefaults.standard.set(plainLanguageEnabled, forKey: StorageKey.plainLanguage) }
    }

    @Published var largerTouchTargetsEnabled: Bool {
        didSet { UserDefaults.standard.set(largerTouchTargetsEnabled, forKey: StorageKey.largerTouchTargets) }
    }

    @Published var readAloudEnabled: Bool {
        didSet { UserDefaults.standard.set(readAloudEnabled, forKey: StorageKey.readAloud) }
    }

    init() {
        self.largeTextEnabled = UserDefaults.standard.bool(forKey: StorageKey.largeText)
        self.colorblindModeEnabled = UserDefaults.standard.bool(forKey: StorageKey.colorblind)
        self.reduceMotionEnabled = UserDefaults.standard.bool(forKey: StorageKey.reduceMotion)
        self.reduceTransparencyEnabled = UserDefaults.standard.bool(forKey: StorageKey.reduceTransparency)
        self.plainLanguageEnabled = UserDefaults.standard.bool(forKey: StorageKey.plainLanguage)
        self.largerTouchTargetsEnabled = UserDefaults.standard.bool(forKey: StorageKey.largerTouchTargets)
        self.readAloudEnabled = UserDefaults.standard.bool(forKey: StorageKey.readAloud)
    }

    // MARK: - Derived helpers

    /// The DynamicTypeSize to apply to the patient tab shell.
    var dynamicTypeSize: DynamicTypeSize {
        largeTextEnabled ? .xxLarge : .large
    }

    var minimumTouchTargetSize: CGFloat {
        largerTouchTargetsEnabled ? 52 : 44
    }

    func scaledSize(_ base: CGFloat) -> CGFloat {
        largeTextEnabled ? base * 1.05 : base
    }

    func copy(_ standard: String, plain: String) -> String {
        plainLanguageEnabled ? plain : standard
    }

    func appointmentStatusColor(_ status: AppointmentStatus) -> Color {
        guard colorblindModeEnabled else {
            return switch status {
            case .pending: Color.blue
            case .confirmed: Color.green
            case .inProgress: Color.orange
            case .completed: Color.teal
            case .cancelled, .declined: Color.red
            case .followUpPending: Color.purple
            case .rescheduled: Color.orange
            }
        }

        return switch status {
        case .pending: Color.orange
        case .confirmed: Color(red: 0.0, green: 0.45, blue: 0.7)
        case .inProgress: Color.teal
        case .completed: Color.indigo
        case .cancelled, .declined: Color(red: 0.8, green: 0.4, blue: 0.0)
        case .followUpPending: Color.purple
        case .rescheduled: Color.cyan
        }
    }

    func billStatusColor(_ status: ConsultationBill.Status) -> Color {
        guard colorblindModeEnabled else {
            return switch status {
            case .paid: Color.green
            case .open, .locked: Color.orange
            case .cancelled: Color.red
            }
        }

        return switch status {
        case .paid: Color.blue
        case .open, .locked: Color.orange
        case .cancelled: Color(red: 0.8, green: 0.4, blue: 0.0)
        }
    }

    func labTestStatusColor(_ status: LabTestStatus) -> Color {
        guard colorblindModeEnabled else {
            return switch status {
            case .pending: Color.blue
            case .processing: Color.purple
            case .completed: Color.green
            case .cancelled: Color.red
            }
        }

        return switch status {
        case .pending: Color.orange
        case .processing: Color.indigo
        case .completed: Color.teal
        case .cancelled: Color(red: 0.8, green: 0.4, blue: 0.0)
        }
    }

    func healthTrendColor(_ trend: HealthTrend) -> Color {
        guard colorblindModeEnabled else {
            return switch trend {
            case .improving: Color.green
            case .stable: Color.blue
            case .needsAttention: Color.orange
            }
        }

        return switch trend {
        case .improving: Color.teal
        case .stable: Color(red: 0.0, green: 0.45, blue: 0.7)
        case .needsAttention: Color.orange
        }
    }

    /// Returns a colorblind-safe colour for a `LabParamFlag`.
    func flagColor(for flag: LabParamFlag) -> Color {
        guard colorblindModeEnabled else { return flag.color }
        switch flag {
        case .high, .borderlineHigh:          return Color(red: 0.9,  green: 0.6, blue: 0.0)  // amber
        case .low,  .borderlineLow:           return Color(red: 0.0,  green: 0.45, blue: 0.7) // blue
        case .critical, .positive, .reactive: return Color(red: 0.8,  green: 0.4, blue: 0.0)  // orange-red
        case .normal, .negative, .nonReactive: return .secondary
        }
    }

    /// Short supplemental label shown next to flag values in colorblind mode.
    func flagSuffix(for flag: LabParamFlag) -> String? {
        guard colorblindModeEnabled else { return nil }
        switch flag {
        case .high:                return "HIGH"
        case .borderlineHigh:      return "H↑"
        case .low:                 return "LOW"
        case .borderlineLow:       return "L↓"
        case .critical:            return "CRIT"
        case .positive, .reactive: return "POS"
        case .normal, .negative, .nonReactive: return nil
        }
    }
}
