
//
//  HMSLogger.swift
//  HMS_Team7
//
//  Structured logging via os.Logger — replaces ad-hoc print() calls.
//  Usage: Logger.auth.info("Sign in successful")
//

import Foundation
import os

extension Logger {
    nonisolated private static let subsystem = Bundle.main.bundleIdentifier ?? "com.hms.team7"

    nonisolated static let auth       = Logger(subsystem: subsystem, category: "Auth")
    nonisolated static let calendar   = Logger(subsystem: subsystem, category: "Calendar")
    nonisolated static let consent    = Logger(subsystem: subsystem, category: "Consent")
    nonisolated static let inventory  = Logger(subsystem: subsystem, category: "Inventory")
    nonisolated static let ml         = Logger(subsystem: subsystem, category: "MLInsight")
    nonisolated static let pdf        = Logger(subsystem: subsystem, category: "PDFExport")
    nonisolated static let reminder   = Logger(subsystem: subsystem, category: "Reminder")
    nonisolated static let summary    = Logger(subsystem: subsystem, category: "Summary")
}
