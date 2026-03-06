//
//  PatientLabTestsView.swift
//  HMS
//
//  Hospital Management System — Patient Lab Tests View
//

import SwiftUI

struct PatientLabTestsView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService

    @State private var selectedFilter: LabFilter = .all
    @State private var showPrescriptionPicker = false
    @State private var selectedPrescription: HMSPrescription?
    @State private var showBookingSheet = false
    @State private var selectedTest: HMSLabTest?

    private let accentColor: Color = .blue
    var embedded: Bool = false
    @Binding var externalShowPicker: Bool

    init(embedded: Bool = false, externalShowPicker: Binding<Bool> = .constant(false)) {
        self.embedded = embedded
        self._externalShowPicker = externalShowPicker
    }

    enum LabFilter: String, CaseIterable {
        case all = "All"
        case upcoming = "Upcoming"
        case processing = "Processing"
        case completed = "Completed"
    }

    private var filteredTests: [HMSLabTest] {
        let all = dataStore.labTests.sorted { $0.scheduledDate > $1.scheduledDate }
        switch selectedFilter {
        case .all: return all
        case .upcoming: return all.filter { $0.status == .booked }
        case .processing: return all.filter { $0.status == .sampleCollected || $0.status == .processing }
        case .completed: return all.filter { $0.status == .delivered || $0.status == .resultsReady }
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
                    .navigationTitle("Lab Tests")
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button {
                                showPrescriptionPicker = true
                            } label: {
                                Image(systemName: "testtube.2")
                                    .symbolRenderingMode(.hierarchical)
                                    .foregroundStyle(accentColor)
                            }
                        }
                    }
                }
            }
        }
        .sheet(item: $selectedTest) { test in
            LabTestDetailSheet(test: test)
        }
        .sheet(isPresented: $showPrescriptionPicker) {
            labPrescriptionPickerSheet
        }
        .sheet(isPresented: $showBookingSheet) {
            if let prescription = selectedPrescription {
                LabTestBookingView(prescription: prescription)
            }
        }
        .onChange(of: externalShowPicker) { _, newValue in
            if newValue {
                showPrescriptionPicker = true
                externalShowPicker = false
            }
        }
    }

    private var bodyContent: some View {
        VStack(spacing: 20) {
            if !embedded {
                // MARK: - Stats
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        DashboardStatPill(icon: "testtube.2", label: "Total Tests", value: "\(dataStore.labTests.count)", color: .purple)
                        DashboardStatPill(icon: "clock.fill", label: "Upcoming", value: "\(dataStore.upcomingLabTests.count)", color: .blue)
                        DashboardStatPill(icon: "gearshape.2.fill", label: "Processing", value: "\(dataStore.labTests.filter { $0.status == .processing }.count)", color: .orange)
                        DashboardStatPill(icon: "checkmark.seal.fill", label: "Completed", value: "\(dataStore.labTests.filter { $0.status == .delivered }.count)", color: .green)
                    }
                    .padding(.horizontal, 20)
                }
                .animateOnAppear(delay: 0)
            }

            // MARK: - Filters
            Picker("Filter", selection: $selectedFilter.animation(.spring(response: 0.3))) {
                ForEach(LabFilter.allCases, id: \.self) { filter in
                    Text(filter.rawValue).tag(filter)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 20)
            .animateOnAppear(delay: 0.05)

                    // MARK: - Test List
                    if filteredTests.isEmpty {
                        EmptyStateView(
                            icon: "testtube.2",
                            title: "No Lab Tests",
                            message: "Your lab tests will appear here once ordered."
                        )
                        .padding(.top, 30)
                    } else {
                        LazyVStack(spacing: 12) {
                            ForEach(Array(filteredTests.enumerated()), id: \.element.id) { index, test in
                                Button {
                                    selectedTest = test
                                } label: {
                                    labTestCard(test)
                                }
                                .buttonStyle(.plain)
                                .animateOnAppear(delay: 0.1 + Double(index) * 0.05)
                            }
                        }
                        .padding(.horizontal, 20)
                    }

                    Spacer(minLength: 40)
                }
    }

    // MARK: - Prescription Picker for Lab Booking

    private var labPrescriptionPickerSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    let active = dataStore.activePrescriptions.filter { $0.patientId == dataStore.currentPatient.id }

                    if active.isEmpty {
                        EmptyStateView(
                            icon: "doc.text",
                            title: "No Active Prescriptions",
                            message: "You need an active prescription with lab test recommendations to book tests."
                        )
                        .padding(.top, 40)
                    } else {
                        ForEach(active, id: \.id) { prescription in
                            let doctor = dataStore.doctor(for: prescription.doctorId)
                            Button {
                                selectedPrescription = prescription
                                showPrescriptionPicker = false
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                                    showBookingSheet = true
                                }
                            } label: {
                                HStack(spacing: 14) {
                                    ZStack {
                                        Circle()
                                            .fill(Color.purple.opacity(0.15))
                                            .frame(width: 48, height: 48)
                                        Image(systemName: "testtube.2")
                                            .font(.title3)
                                            .foregroundStyle(.purple.gradient)
                                    }
                                    .accessibilityHidden(true)

                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("Prescription v\(prescription.version)")
                                            .font(.headline)
                                            .foregroundStyle(.primary)
                                        Text("Dr. \(doctor?.name ?? "Unknown")")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        Text("Valid until \(prescription.validUntil.mediumDateString)")
                                            .font(.caption2)
                                            .foregroundStyle(prescription.validUntil < Date() ? .red : .secondary)
                                    }

                                    Spacer()

                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                        .accessibilityHidden(true)
                                }
                                .padding(16)
                                .glassCard()
                                .accessibilityElement(children: .combine)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Select Prescription")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showPrescriptionPicker = false }
                }
            }
        }
    }

    // MARK: - Lab Test Card (Improved)

    @ViewBuilder
    private func labTestCard(_ test: HMSLabTest) -> some View {
        let doctor = dataStore.doctor(for: test.prescribingDoctorId)

        VStack(alignment: .leading, spacing: 14) {
            // Header row
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(statusColor(test.status).opacity(0.15))
                        .frame(width: 52, height: 52)
                    Image(systemName: statusIcon(test.status))
                        .font(.title3)
                        .foregroundStyle(statusColor(test.status).gradient)
                }
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    Text(test.testName)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text("Dr. \(doctor?.name ?? "Unknown")")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Text(statusText(test.status))
                    .font(.caption.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .foregroundStyle(statusColor(test.status))
                    .background(Capsule().fill(statusColor(test.status).opacity(0.15)))
            }

            Divider().opacity(0.4)

            // Info row
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "calendar")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(test.scheduledDate.mediumDateString)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                HStack(spacing: 6) {
                    Image(systemName: test.collectionType == .home ? "house.fill" : "building.2.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(test.collectionType == .home ? "Home" : "Lab Visit")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                if test.sendToDoctor {
                    Spacer()
                    HStack(spacing: 4) {
                        Image(systemName: "paperplane.fill")
                            .font(.caption)
                        Text("Doctor")
                            .font(.caption)
                    }
                    .foregroundStyle(.teal)
                }

                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            // Extra status row for pending or completed
            if test.status == .booked || test.status == .processing || test.status == .sampleCollected {
                HStack(spacing: 6) {
                    Image(systemName: "clock.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Text("Turnaround: \(test.estimatedTurnaround ?? "2-3 days")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }

            if test.status == .delivered || test.status == .resultsReady {
                HStack(spacing: 6) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(.green)
                    Text("Results Available — Tap to View")
                        .font(.caption.bold())
                        .foregroundStyle(.green)
                    Spacer()
                }
            }
        }
        .glassCard()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(test.testName), prescribed by Dr. \(doctor?.name ?? "Unknown"), status: \(statusText(test.status))")
    }

    private func statusColor(_ status: LabTestStatus) -> Color {
        switch status {
        case .booked: .blue
        case .sampleCollected: .orange
        case .processing: .purple
        case .resultsReady: .green
        case .delivered: .teal
        case .deleted: .gray
        }
    }

    private func statusIcon(_ status: LabTestStatus) -> String {
        switch status {
        case .booked: "clock.fill"
        case .sampleCollected: "testtube.2"
        case .processing: "gearshape.2.fill"
        case .resultsReady: "checkmark.seal.fill"
        case .delivered: "checkmark.circle.fill"
        case .deleted: "trash.fill"
        }
    }

    private func statusText(_ status: LabTestStatus) -> String {
        switch status {
        case .booked: "Booked"
        case .sampleCollected: "Sample Collected"
        case .processing: "Processing"
        case .resultsReady: "Results Ready"
        case .delivered: "Delivered"
        case .deleted: "Deleted"
        }
    }
}

// MARK: - Lab Test Detail Sheet

struct LabTestDetailSheet: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var pdfExportService: PDFExportService
    @Environment(\.dismiss) private var dismiss

    let test: HMSLabTest
    @State private var showCancelConfirmation = false
    @State private var showRescheduleSheet = false
    @State private var rescheduleDate = Calendar.current.date(byAdding: .day, value: 1, to: Date())!
    @State private var rescheduleTimeSlot = ""

    private let timeSlots = [
        "8:00 AM", "8:30 AM", "9:00 AM", "9:30 AM",
        "10:00 AM", "10:30 AM", "11:00 AM", "11:30 AM",
        "2:00 PM", "2:30 PM", "3:00 PM", "3:30 PM",
        "4:00 PM", "4:30 PM"
    ]
    private let accentColor: Color = .purple

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    let doctor = dataStore.doctor(for: test.prescribingDoctorId)

                    // Status Header
                    VStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(statusColor(test.status).opacity(0.15))
                                .frame(width: 72, height: 72)
                            Image(systemName: statusIcon(test.status))
                                .font(.title)
                                .foregroundStyle(statusColor(test.status).gradient)
                        }
                        .accessibilityHidden(true)

                        Text(test.testName)
                            .font(.title2.bold())
                        Text(statusText(test.status))
                            .font(.subheadline.bold())
                            .foregroundStyle(statusColor(test.status))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(statusColor(test.status).opacity(0.15)))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .glassCard()
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0)

                    // Prescribing Doctor
                    if let doctor {
                        HStack(spacing: 14) {
                            ProfileAvatarView(
                                initials: doctor.initials,
                                size: 48,
                                color: .teal
                            )
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Prescribed by")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text("Dr. \(doctor.name)")
                                    .font(.headline)
                            }
                            Spacer()
                        }
                        .padding(16)
                        .glassCard()
                        .padding(.horizontal, 20)
                        .animateOnAppear(delay: 0.05)
                    }

                    // Test Details
                    VStack(alignment: .leading, spacing: 4) {
                        SectionHeader(title: "Test Details", icon: "list.bullet.clipboard")
                            .padding(.horizontal, 20)

                        VStack(spacing: 0) {
                            sheetDetailRow(icon: "calendar", label: "Scheduled", value: test.scheduledDate.mediumDateString)
                            Divider().padding(.leading, 52)
                            sheetDetailRow(icon: test.collectionType == .home ? "house.fill" : "building.2.fill", label: "Collection", value: test.collectionType == .home ? "Home Collection" : "Lab Visit")
                            Divider().padding(.leading, 52)
                            sheetDetailRow(icon: "paperplane.fill", label: "Send to Doctor", value: test.sendToDoctor ? "Yes" : "No")
                            Divider().padding(.leading, 52)
                            sheetDetailRow(icon: "creditcard.fill", label: "Payment", value: test.paymentStatus.displayName)
                            if test.status == .booked || test.status == .processing {
                                Divider().padding(.leading, 52)
                                sheetDetailRow(icon: "clock.fill", label: "Turnaround", value: test.estimatedTurnaround ?? "2-3 days")
                            }
                        }
                        .glassCard()
                        .padding(.horizontal, 20)
                    }
                    .animateOnAppear(delay: 0.1)

                    // Results Section
                    if test.status == .delivered || test.status == .resultsReady {
                        VStack(alignment: .leading, spacing: 4) {
                            SectionHeader(title: "Results", icon: "chart.bar.doc.horizontal")
                                .padding(.horizontal, 20)

                            // E2EE info
                            VStack(spacing: 10) {
                                HStack(spacing: 8) {
                                    Image(systemName: "lock.shield.fill")
                                        .foregroundStyle(.green)
                                        .accessibilityHidden(true)
                                    Text("End-to-End Encrypted")
                                        .font(.subheadline.bold())
                                }
                                Text("Results are encrypted with your personal key. Only you and your authorized doctor can view them.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)

                                Divider()

                                // Placeholder for actual result values
                                HStack(spacing: 8) {
                                    Image(systemName: "info.circle.fill")
                                        .foregroundStyle(.blue)
                                        .accessibilityHidden(true)
                                    Text("Full result data is decrypted on-device. Structured data and PDF will be shown when decryption modules are active.")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(16)
                            .glassCard()
                            .padding(.horizontal, 20)
                        }
                        .animateOnAppear(delay: 0.15)
                    }

                    // Actions
                    VStack(spacing: 12) {
                        if test.status == .delivered || test.status == .resultsReady {
                            Button {
                                Task {
                                    let doctor = dataStore.doctor(for: test.prescribingDoctorId)
                                    let dept = doctor.flatMap { dataStore.department(for: $0.departmentId) }
                                    if let url = await pdfExportService.generateLabResultPDF(
                                        labTest: test,
                                        patient: dataStore.currentPatient,
                                        doctor: doctor,
                                        department: dept
                                    ) {
                                        dismiss()
                                        try? await Task.sleep(nanoseconds: 300_000_000)
                                        pdfExportService.sharePDF(url: url)
                                    }
                                }
                            } label: {
                                HStack {
                                    Image(systemName: "square.and.arrow.up")
                                    Text("Export Results")
                                        .font(.headline.weight(.semibold))
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .controlSize(.large)
                            .buttonStyle(.glassProminent)
                            .tint(Color.green.gradient)
                        }

                        if test.status == .booked {
                            Button {
                                rescheduleDate = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
                                rescheduleTimeSlot = test.timeSlot ?? ""
                                showRescheduleSheet = true
                            } label: {
                                HStack {
                                    Image(systemName: "calendar.badge.clock")
                                    Text("Reschedule")
                                        .font(.headline.weight(.semibold))
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .controlSize(.large)
                            .buttonStyle(.glassProminent)
                            .tint(Color.blue.gradient)

                            Button(role: .destructive) {
                                showCancelConfirmation = true
                            } label: {
                                HStack {
                                    Image(systemName: "xmark.circle")
                                    Text("Cancel Booking")
                                        .font(.headline.weight(.semibold))
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .controlSize(.large)
                            .buttonStyle(.glassProminent)
                            .tint(Color.red.gradient)
                        }
                    }
                    .padding(.horizontal, 20)
                    .animateOnAppear(delay: 0.2)

                    Spacer(minLength: 40)
                }
                .padding(.top, 10)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Lab Test")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog("Cancel this lab test booking?", isPresented: $showCancelConfirmation, titleVisibility: .visible) {
                Button("Cancel Booking", role: .destructive) {
                    if let idx = dataStore.labTests.firstIndex(where: { $0.id == test.id }) {
                        withAnimation(.spring(response: 0.3)) {
                            dataStore.labTests[idx].status = .deleted
                            dataStore.labTests[idx].updatedAt = Date()
                        }
                        HapticService.success()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                            dismiss()
                        }
                    }
                }
            } message: {
                Text("This will cancel your \(test.testName) booking. You can book again at any time.")
            }
            .sheet(isPresented: $showRescheduleSheet) {
                rescheduleSheet
            }
        }
    }

    // MARK: - Reschedule Sheet

    private var rescheduleSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // Date picker
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: "New Date", icon: "calendar")
                            .padding(.horizontal, 20)
                        DatePicker("", selection: $rescheduleDate, in: Date()..., displayedComponents: .date)
                            .datePickerStyle(.graphical)
                            .tint(accentColor)
                            .padding(.horizontal, 20)
                    }

                    // Time slots
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: "New Time Slot", icon: "clock.fill")
                            .padding(.horizontal, 20)

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
                            ForEach(timeSlots, id: \.self) { slot in
                                Button {
                                    withAnimation(.spring(response: 0.3)) { rescheduleTimeSlot = slot }
                                } label: {
                                    Text(slot)
                                        .font(.caption.bold())
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                        .foregroundStyle(rescheduleTimeSlot == slot ? .white : .primary)
                                        .background {
                                            if rescheduleTimeSlot == slot {
                                                RoundedRectangle(cornerRadius: 10)
                                                    .glassEffect(.clear.tint(accentColor), in: .rect(cornerRadius: 10))
                                            } else {
                                                RoundedRectangle(cornerRadius: 10)
                                                    .glassEffect(in: .rect(cornerRadius: 10))
                                            }
                                        }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 20)
                    }

                    // Confirm button
                    Button {
                        if let idx = dataStore.labTests.firstIndex(where: { $0.id == test.id }) {
                            withAnimation(.spring(response: 0.3)) {
                                dataStore.labTests[idx].scheduledDate = rescheduleDate
                                dataStore.labTests[idx].timeSlot = rescheduleTimeSlot.isEmpty ? nil : rescheduleTimeSlot
                                dataStore.labTests[idx].updatedAt = Date()
                            }
                            HapticService.success()
                        }
                        showRescheduleSheet = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            dismiss()
                        }
                    } label: {
                        HStack {
                            Image(systemName: "checkmark.circle.fill")
                            Text("Confirm Reschedule")
                                .font(.headline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glassProminent)
                    .tint(accentColor.gradient)
                    .disabled(rescheduleTimeSlot.isEmpty)
                    .padding(.horizontal, 20)

                    Spacer(minLength: 40)
                }
                .padding(.top, 10)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Reschedule \(test.testName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showRescheduleSheet = false }
                }
            }
        }
    }

    @ViewBuilder
    private func sheetDetailRow(icon: String, label: String, value: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(Color.blue.gradient)
                .frame(width: 28)
                .accessibilityHidden(true)
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.subheadline.bold())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func statusColor(_ status: LabTestStatus) -> Color {
        switch status {
        case .booked: .blue
        case .sampleCollected: .orange
        case .processing: .purple
        case .resultsReady: .green
        case .delivered: .teal
        case .deleted: .gray
        }
    }

    private func statusIcon(_ status: LabTestStatus) -> String {
        switch status {
        case .booked: "clock.fill"
        case .sampleCollected: "testtube.2"
        case .processing: "gearshape.2.fill"
        case .resultsReady: "checkmark.seal.fill"
        case .delivered: "checkmark.circle.fill"
        case .deleted: "trash.fill"
        }
    }

    private func statusText(_ status: LabTestStatus) -> String {
        switch status {
        case .booked: "Booked"
        case .sampleCollected: "Sample Collected"
        case .processing: "Processing"
        case .resultsReady: "Results Ready"
        case .delivered: "Delivered"
        case .deleted: "Deleted"
        }
    }
}

#Preview {
    PatientLabTestsView()
        .environmentObject(HMSDataStore())
        .environmentObject(AuthService())
}
