//
//  PatientMedicationView.swift
//  HMS
//
//  Hospital Management System — Patient Medication Purchase & Reminders
//

import SwiftUI

struct PatientMedicationView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService

    @State private var selectedTab: MedTab = .orders
    @State private var showPrescriptionPicker = false
    @State private var selectedPrescription: HMSPrescription?
    @State private var showPurchaseSheet = false
    private let accentColor: Color = .blue
    var embedded: Bool = false
    @Binding var externalShowPicker: Bool
    @Binding var externalTab: MedTab

    init(embedded: Bool = false, externalShowPicker: Binding<Bool> = .constant(false), externalTab: Binding<MedTab> = .constant(.orders)) {
        self.embedded = embedded
        self._externalShowPicker = externalShowPicker
        self._externalTab = externalTab
    }

    enum MedTab: String, CaseIterable {
        case orders = "Orders"
        case reminders = "Reminders"
        case adherence = "Adherence"
    }

    private var activeTab: MedTab {
        embedded ? externalTab : selectedTab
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
                    .navigationTitle("Medication")
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button {
                                showPrescriptionPicker = true
                            } label: {
                                Image(systemName: "cart.badge.plus")
                                    .symbolRenderingMode(.hierarchical)
                                    .foregroundStyle(accentColor)
                            }
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showPrescriptionPicker) {
            prescriptionPickerSheet
        }
        .sheet(isPresented: $showPurchaseSheet) {
            if let prescription = selectedPrescription {
                MedicationPurchaseView(prescription: prescription)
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
                        DashboardStatPill(icon: "pills.fill", label: "Active Meds", value: "\(dataStore.medicationReminders.count)", color: .green)
                        DashboardStatPill(icon: "cart.fill", label: "Orders", value: "\(dataStore.medicationOrders.count)", color: .blue)
                        DashboardStatPill(icon: "clock.fill", label: "Pending", value: "\(dataStore.pendingOrders.count)", color: .orange)
                    }
                    .padding(.horizontal, 20)
                }
                .animateOnAppear(delay: 0)
            }

            if !embedded {
                // MARK: - Tabs
                Picker("Tab", selection: $selectedTab.animation(.spring(response: 0.3))) {
                    ForEach(MedTab.allCases, id: \.self) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 20)
                .animateOnAppear(delay: 0.05)
            }

                    // MARK: - Content
                    switch activeTab {
                    case .orders:
                        ordersSection
                    case .reminders:
                        remindersSection
                    case .adherence:
                        adherenceSection
                    }

                    Spacer(minLength: 40)
                }
    }

    // MARK: - Prescription Picker

    private var prescriptionPickerSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    let active = dataStore.activePrescriptions.filter { $0.patientId == dataStore.currentPatient.id }

                    if active.isEmpty {
                        EmptyStateView(
                            icon: "doc.text",
                            title: "No Active Prescriptions",
                            message: "You need an active prescription to purchase medication."
                        )
                        .padding(.top, 40)
                    } else {
                        ForEach(active, id: \.id) { prescription in
                            let doctor = dataStore.doctor(for: prescription.doctorId)
                            Button {
                                selectedPrescription = prescription
                                showPrescriptionPicker = false
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                                    showPurchaseSheet = true
                                }
                            } label: {
                                HStack(spacing: 14) {
                                    ZStack {
                                        Circle()
                                            .fill(Color.green.opacity(0.15))
                                            .frame(width: 48, height: 48)
                                        Image(systemName: "doc.text.fill")
                                            .font(.title3)
                                            .foregroundStyle(.green.gradient)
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
            .background {
                RadialGradient(
                    colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                    center: .top, startRadius: 10, endRadius: 1000
                )
                .ignoresSafeArea()
            }
            .navigationTitle("Select Prescription")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { showPrescriptionPicker = false }
                        .foregroundStyle(.red)
                }
            }
        }
    }

    // MARK: - Orders Section

    private var ordersSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Medication Orders", icon: "cart.fill")
                .padding(.horizontal, 20)

            if dataStore.medicationOrders.isEmpty {
                EmptyStateView(
                    icon: "cart",
                    title: "No Orders",
                    message: "Purchase medication from your active prescriptions."
                )
            } else {
                ForEach(Array(dataStore.medicationOrders.enumerated()), id: \.element.id) { index, order in
                    orderCard(order)
                        .animateOnAppear(delay: 0.1 + Double(index) * 0.05)
                }
            }
        }
    }

    @ViewBuilder
    private func orderCard(_ order: MedicationOrder) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(orderStatusColor(order.orderStatus).opacity(0.15))
                        .frame(width: 52, height: 52)
                    Image(systemName: "pills.fill")
                        .font(.title3)
                        .foregroundStyle(orderStatusColor(order.orderStatus).gradient)
                }
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    Text(order.medicationName)
                        .font(.headline)
                    Text("Qty: \(order.quantityOrdered)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Text(orderStatusText(order.orderStatus))
                    .font(.caption.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .foregroundStyle(orderStatusColor(order.orderStatus))
                    .background(Capsule().fill(orderStatusColor(order.orderStatus).opacity(0.15)))
            }

            Divider().opacity(0.4)

            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "calendar")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(order.createdAt.relativeDateString)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                HStack(spacing: 6) {
                    Image(systemName: "creditcard")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(order.paymentStatus.displayName)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .glassCard()
        .padding(.horizontal, 20)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(order.medicationName), quantity \(order.quantityOrdered), status: \(orderStatusText(order.orderStatus)), payment: \(order.paymentStatus.displayName)")
    }

    // MARK: - Reminders Section

    private var remindersSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Medication Reminders", icon: "bell.fill")
                .padding(.horizontal, 20)

            let medReminders = dataStore.medicationReminders

            if medReminders.isEmpty {
                EmptyStateView(
                    icon: "bell.slash",
                    title: "No Reminders",
                    message: "Set up medication reminders from your prescriptions."
                )
            } else {
                ForEach(Array(medReminders.enumerated()), id: \.element.id) { index, reminder in
                    reminderCard(reminder)
                        .animateOnAppear(delay: 0.1 + Double(index) * 0.05)
                }
            }
        }
    }

    @ViewBuilder
    private func reminderCard(_ reminder: HMSReminder) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(Color.green.opacity(0.15))
                        .frame(width: 48, height: 48)
                    Image(systemName: "pill.fill")
                        .font(.title3)
                        .foregroundStyle(.green.gradient)
                }
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    Text(reminder.title)
                        .font(.headline)
                    Text(reminder.recurrence.replacingOccurrences(of: "_", with: " ").capitalized)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("Until \(reminder.endDate.mediumDateString)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 4) {
                    Text(reminder.timeOfDay)
                        .font(.caption.bold().monospacedDigit())
                    if reminder.prescribedQuantity != nil {
                        Text("\(reminder.purchasedQuantity)/\(reminder.prescribedQuantity!)")
                            .font(.caption2)
                            .foregroundStyle(reminder.purchasedQuantity < (reminder.prescribedQuantity ?? 0) ? .orange : .green)
                    }
                }
            }
            .padding(16)

            // Low stock warning
            if let prescribed = reminder.prescribedQuantity, reminder.purchasedQuantity < prescribed {
                Divider()
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .accessibilityHidden(true)
                    Text("Purchased \(reminder.purchasedQuantity) of \(prescribed) prescribed. Consider purchasing remaining medication.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
        }
        .glassCard()
        .padding(.horizontal, 20)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(reminder.title), \(reminder.recurrence.replacingOccurrences(of: "_", with: " ").capitalized), \(reminder.timeOfDay)")
    }

    private var adherenceSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionHeader(title: "Adherence Tracking", icon: "chart.bar.fill")
                .padding(.horizontal, 20)

            // Adherence summary card
            VStack(spacing: 16) {
                HStack(spacing: 20) {
                    adherenceStat(label: "This Week", value: "86%", color: .green)
                    adherenceStat(label: "This Month", value: "91%", color: .blue)
                    adherenceStat(label: "Overall", value: "88%", color: .purple)
                }

                Divider()

                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text("Adherence is tracked when you mark medications as taken within the reminder window.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(16)
            .glassCard()
            .padding(.horizontal, 20)
            .animateOnAppear(delay: 0.1)

            // Weekly breakdown
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Weekly Breakdown", icon: "calendar")
                    .padding(.horizontal, 20)

                let days = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
                let values: [CGFloat] = [1.0, 1.0, 0.5, 1.0, 0.0, 1.0, 1.0]

                HStack(spacing: 8) {
                    ForEach(Array(zip(days, values)), id: \.0) { day, value in
                        VStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(value == 1.0 ? Color.green.gradient : value > 0 ? Color.orange.gradient : Color.red.opacity(0.3).gradient)
                                .frame(height: max(value * 40, 4))
                            Text(day)
                                .font(.caption2.bold())
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 60, alignment: .bottom)
                .padding(16)
                .glassCard()
                .padding(.horizontal, 20)
            }
            .animateOnAppear(delay: 0.15)
        }
    }

    @ViewBuilder
    private func adherenceStat(label: String, value: String, color: Color) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.title2.bold().monospacedDigit())
                .foregroundStyle(color.gradient)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Helpers

    private func orderStatusColor(_ status: OrderStatus) -> Color {
        switch status {
        case .placed: .blue
        case .processing: .orange
        case .ready: .green
        case .dispensed: .teal
        case .cancelled: .red
        }
    }

    private func orderStatusText(_ status: OrderStatus) -> String {
        switch status {
        case .placed: "Placed"
        case .processing: "Processing"
        case .ready: "Ready"
        case .dispensed: "Dispensed"
        case .cancelled: "Cancelled"
        }
    }
}

#Preview {
    PatientMedicationView()
        .environmentObject(HMSDataStore())
        .environmentObject(AuthService())
}
