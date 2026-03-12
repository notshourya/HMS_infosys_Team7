//
//  Extensions.swift
//  HMS
//
//  Hospital Management System — Shared Extensions
//

import SwiftUI

// MARK: - String

extension String {
    var isValidEmail: Bool {
        let emailRegex = #"^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$"#
        return self.range(of: emailRegex, options: .regularExpression) != nil
    }
}

// MARK: - Array Safe Subscript

extension Array {
    subscript(safe index: Index) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

// MARK: - Date Formatting

extension Date {
    var mediumDateString: String {
        formatted(date: .abbreviated, time: .omitted)
    }

    var timeString: String {
        formatted(date: .omitted, time: .shortened)
    }

    var relativeDateString: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(self) { return "Today" }
        if calendar.isDateInTomorrow(self) { return "Tomorrow" }
        if calendar.isDateInYesterday(self) { return "Yesterday" }
        return mediumDateString
    }

    var timeAgoString: String {
        let interval = Date().timeIntervalSince(self)
        if interval < 60 { return "Just now" }
        if interval < 3600 { return "\(Int(interval / 60))m ago" }
        if interval < 86400 { return "\(Int(interval / 3600))h ago" }
        let days = Int(interval / 86400)
        if days == 1 { return "Yesterday" }
        if days < 7 { return "\(days)d ago" }
        return mediumDateString
    }
}

// MARK: - Color Theme

extension Color {
    static let hmsBlue = Color.blue
    static let hmsCyan = Color.cyan
    static let hmsRed = Color.red
    static let hmsPink = Color.pink
    static let hmsGreen = Color.green
    static let hmsOrange = Color.orange
    static let hmsPurple = Color.purple
    static let hmsTeal = Color.teal

    /// Role-based accent color
    static func accent(for role: UserRole) -> Color {
        switch role {
        case .patient: .hmsBlue
        case .doctor: .hmsTeal
        case .nurse: .hmsGreen
        case .labStaff: .hmsPurple
        case .pharmacyStaff: .hmsGreen
        case .admin: .hmsRed
        }
    }
}
