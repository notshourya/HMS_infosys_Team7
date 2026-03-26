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

    // MARK: - Persisted prefs (UserDefaults-backed @Published)

    @Published var largeTextEnabled: Bool {
        didSet { UserDefaults.standard.set(largeTextEnabled, forKey: "a11y_largeText") }
    }

    @Published var colorblindModeEnabled: Bool {
        didSet { UserDefaults.standard.set(colorblindModeEnabled, forKey: "a11y_colorblind") }
    }

    init() {
        self.largeTextEnabled      = UserDefaults.standard.bool(forKey: "a11y_largeText")
        self.colorblindModeEnabled = UserDefaults.standard.bool(forKey: "a11y_colorblind")
    }

    // MARK: - Derived helpers

    /// The DynamicTypeSize to apply to the patient tab shell.
    var dynamicTypeSize: DynamicTypeSize {
        largeTextEnabled ? .accessibility1 : .large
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

