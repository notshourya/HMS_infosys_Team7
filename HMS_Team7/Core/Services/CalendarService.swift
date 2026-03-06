//
//  CalendarService.swift
//  HMS
//
//  Hospital Management System — In-App Calendar Service
//
//  Manages HMSCalendarEvent CRUD via the HMSDatabaseService protocol.
//  Aggregates appointments, reminders, and custom events into a unified calendar.
//  All data stored in SwiftData / Supabase (mock) — no Apple Calendar access needed.
//

import SwiftUI
import Combine
import os

// MARK: - Calendar Day Summary

struct CalendarDaySummary: Identifiable {
    let id = UUID()
    let date: Date
    var appointments: [HMSAppointment]
    var reminders: [HMSReminder]
    var calendarEvents: [HMSCalendarEvent]

    var totalEvents: Int { appointments.count + reminders.count + calendarEvents.count }
    var isEmpty: Bool { totalEvents == 0 }

    /// Color tags for date indicator dots
    var colorDots: [Color] {
        var colors: [Color] = []
        if !appointments.isEmpty { colors.append(.blue) }
        if !reminders.filter({ $0.type == .medication }).isEmpty { colors.append(.green) }
        if !reminders.filter({ $0.type == .followUp }).isEmpty { colors.append(.purple) }
        if !calendarEvents.filter({ $0.eventType == .custom }).isEmpty { colors.append(.orange) }
        return colors
    }
}

// MARK: - Calendar Service

@MainActor
class CalendarService: ObservableObject {

    // MARK: - Published State

    @Published var events: [HMSCalendarEvent] = []
    @Published var isLoading: Bool = false
    @Published var selectedMonth: Date = Date()

    // MARK: - Dependencies

    private var database: (any HMSDatabaseService)?

    init(database: (any HMSDatabaseService)? = nil) {
        self.database = database
    }

    func configure(database: any HMSDatabaseService) {
        self.database = database
    }

    // MARK: - CRUD Operations

    /// Fetch calendar events for a patient within a date range
    func fetchEvents(patientId: UUID, from startDate: Date, to endDate: Date) async {
        guard let db = database else { return }
        isLoading = true
        defer { isLoading = false }

        do {
            events = try await db.fetchCalendarEvents(patientId: patientId, from: startDate, to: endDate)
        } catch {
            Logger.calendar.error("Failed to fetch events: \(error)")
        }
    }

    /// Fetch events for the currently selected month
    func fetchCurrentMonthEvents(patientId: UUID) async {
        let calendar = Calendar.current
        let components = calendar.dateComponents([.year, .month], from: selectedMonth)
        guard let startOfMonth = calendar.date(from: components),
              let endOfMonth = calendar.date(byAdding: DateComponents(month: 1, day: -1), to: startOfMonth) else { return }
        await fetchEvents(patientId: patientId, from: startOfMonth, to: endOfMonth)
    }

    /// Create a new calendar event
    func createEvent(_ event: HMSCalendarEvent) async {
        guard let db = database else { return }
        do {
            try await db.createCalendarEvent(event)
            events.append(event)
        } catch {
            Logger.calendar.error("Failed to create event: \(error)")
        }
    }

    /// Update an existing calendar event
    func updateEvent(_ event: HMSCalendarEvent) async {
        guard let db = database else { return }
        do {
            try await db.updateCalendarEvent(event)
            if let index = events.firstIndex(where: { $0.id == event.id }) {
                events[index] = event
            }
        } catch {
            Logger.calendar.error("Failed to update event: \(error)")
        }
    }

    /// Delete a calendar event
    func deleteEvent(id: UUID) async {
        guard let db = database else { return }
        do {
            try await db.deleteCalendarEvent(id: id)
            events.removeAll { $0.id == id }
        } catch {
            Logger.calendar.error("Failed to delete event: \(error)")
        }
    }

    /// Mark a calendar event as completed
    func markCompleted(id: UUID) async {
        guard var event = events.first(where: { $0.id == id }) else { return }
        event = HMSCalendarEvent(
            id: event.id,
            patientId: event.patientId,
            reminderId: event.reminderId,
            appointmentId: event.appointmentId,
            title: event.title,
            eventType: event.eventType,
            date: event.date,
            time: event.time,
            isAllDay: event.isAllDay,
            colorTag: event.colorTag,
            notes: event.notes,
            isCompleted: true,
            createdAt: event.createdAt
        )
        await updateEvent(event)
    }

    // MARK: - Auto-Generate Events

    /// Create calendar events from an appointment booking
    func createEventsFromAppointment(_ appointment: HMSAppointment, doctorName: String, departmentName: String) async {
        let event = HMSCalendarEvent(
            id: UUID(),
            patientId: appointment.patientId,
            reminderId: nil,
            appointmentId: appointment.id,
            title: "\(departmentName) — Dr. \(doctorName)",
            eventType: .appointment,
            date: appointment.scheduledDate,
            time: appointment.timeSlot,
            isAllDay: false,
            colorTag: "blue",
            notes: appointment.reasonText,
            isCompleted: false,
            createdAt: Date()
        )
        await createEvent(event)
    }

    /// Create calendar events from active reminders
    func createEventsFromReminders(_ reminders: [HMSReminder]) async {
        for reminder in reminders where reminder.isActive {
            let eventType: CalendarEventType = {
                switch reminder.type {
                case .medication: .medication
                case .followUp: .followUp
                case .appointment: .appointment
                case .custom: .custom
                }
            }()

            let colorTag: String = {
                switch reminder.type {
                case .medication: "green"
                case .followUp: "purple"
                case .appointment: "blue"
                case .custom: "orange"
                }
            }()

            let event = HMSCalendarEvent(
                id: UUID(),
                patientId: reminder.patientId,
                reminderId: reminder.id,
                appointmentId: nil,
                title: reminder.title,
                eventType: eventType,
                date: reminder.startDate,
                time: reminder.timeOfDay,
                isAllDay: false,
                colorTag: colorTag,
                notes: nil,
                isCompleted: false,
                createdAt: Date()
            )
            await createEvent(event)
        }
    }

    // MARK: - Aggregation

    /// Build a day summary combining appointments, reminders, and calendar events
    func buildDaySummary(for date: Date, appointments: [HMSAppointment], reminders: [HMSReminder]) -> CalendarDaySummary {
        let calendar = Calendar.current

        let dayAppointments = appointments.filter {
            calendar.isDate($0.scheduledDate, inSameDayAs: date)
        }

        let dayReminders = reminders.filter { reminder in
            guard reminder.isActive else { return false }
            return reminder.startDate <= date && reminder.endDate >= date
        }

        let dayEvents = events.filter {
            calendar.isDate($0.date, inSameDayAs: date)
        }

        return CalendarDaySummary(
            date: date,
            appointments: dayAppointments,
            reminders: dayReminders,
            calendarEvents: dayEvents
        )
    }

    /// Build summaries for all days in a given month
    func buildMonthSummaries(for month: Date, appointments: [HMSAppointment], reminders: [HMSReminder]) -> [CalendarDaySummary] {
        let calendar = Calendar.current
        let components = calendar.dateComponents([.year, .month], from: month)
        guard let startOfMonth = calendar.date(from: components),
              let range = calendar.range(of: .day, in: .month, for: month) else { return [] }

        return range.compactMap { day -> CalendarDaySummary? in
            guard let date = calendar.date(byAdding: .day, value: day - 1, to: startOfMonth) else { return nil }
            return buildDaySummary(for: date, appointments: appointments, reminders: reminders)
        }
    }

    // MARK: - Date Helpers

    /// Get events for a specific date
    func eventsForDate(_ date: Date) -> [HMSCalendarEvent] {
        let calendar = Calendar.current
        return events.filter { calendar.isDate($0.date, inSameDayAs: date) }
            .sorted { ($0.time ?? "") < ($1.time ?? "") }
    }

    /// Color for an event type
    static func color(for eventType: CalendarEventType) -> Color {
        switch eventType {
        case .appointment: .blue
        case .medication: .green
        case .followUp: .purple
        case .labTest: .orange
        case .custom: .teal
        }
    }
}
