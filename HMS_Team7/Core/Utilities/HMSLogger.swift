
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
    private static let subsystem = Bundle.main.bundleIdentifier ?? "com.hms.team7"

    static let auth       = Logger(subsystem: subsystem, category: "Auth")
    static let calendar   = Logger(subsystem: subsystem, category: "Calendar")
    static let consent    = Logger(subsystem: subsystem, category: "Consent")
    static let inventory  = Logger(subsystem: subsystem, category: "Inventory")
    static let ml         = Logger(subsystem: subsystem, category: "MLInsight")
    static let pdf        = Logger(subsystem: subsystem, category: "PDFExport")
    static let reminder   = Logger(subsystem: subsystem, category: "Reminder")
    static let summary    = Logger(subsystem: subsystem, category: "Summary")
}
