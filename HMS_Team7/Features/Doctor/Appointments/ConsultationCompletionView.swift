//
//  ConsultationCompletionView.swift
//  HMS
//
//  Hospital Management System — Consultation Completion Flow (Section 4.4)
//
//  After an in-person/virtual consultation, the doctor must either:
//    1. Upload a prescription (scan or digital form)
//    2. Mark "No Prescription Needed"
//  Then mark the appointment as Complete or Follow-Up Required.
//  Appointment cannot be completed without fulfilling one of the above.
//

import SwiftUI

struct ConsultationCompletionView: View {
    @EnvironmentObject var dataStore: HMSDataStore
    @EnvironmentObject var auth: AuthService
    @Environment(\.dismiss) private var dismiss

    let appointment: HMSAppointment

    @State private var prescriptionAction: PrescriptionAction? = nil
    @State private var completionAction: CompletionAction? = nil
    @State private var followUpReason: String = ""
    @State private var showPrescriptionUpload = false
    @State private var prescriptionUploaded = false
    @State private var isSaving = false
    @State private var savedSuccessfully = false

    private let accentColor: Color = .teal

    enum PrescriptionAction: String, CaseIterable {
        case upload = "Upload Prescription"
        case noPrescription = "No Prescription Needed"

        var icon: String {
            switch self {
            case .upload: "doc.text.fill"
            case .noPrescription: "hand.raised.fill"
            }
        }

        var description: String {
            switch self {
            case .upload: "Scan or manually enter prescription with medications and/or lab tests"
            case .noPrescription: "Consultation only — no medications or tests recommended"
            }
        }
    }

    enum CompletionAction: String, CaseIterable {
        case complete = "Complete"
        case followUp = "Follow-Up Required"

        var icon: String {
            switch self {
            case .complete: "checkmark.seal.fill"
            case .followUp: "arrow.uturn.backward.circle.fill"
            }
        }

        var description: String {
            switch self {
            case .complete: "Mark consultation as completed. Patient and Admin will be notified."
            case .followUp: "Schedule a follow-up. Record a reason (e.g., awaiting lab results)."
            }
        }
    }

    private var canSave: Bool {
        guard prescriptionAction != nil else { return false }
        if prescriptionAction == .upload && !prescriptionUploaded { return false }
        guard completionAction != nil else { return false }
        if completionAction == .followUp && followUpReason.trimmingCharacters(in: .whitespaces).isEmpty { return false }
        return true
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    // Patient + appointment banner
                    appointmentBanner
                        .animateOnAppear(delay: 0)

                    // Step 1: Prescription action
                    prescriptionSection
                        .animateOnAppear(delay: 0.05)

                    // Step 2: Completion action
                    completionSection
                        .animateOnAppear(delay: 0.1)

                    // Follow-up reason
                    if completionAction == .followUp {
                        followUpSection
                            .animateOnAppear(delay: 0.15)
                    }

                    // Save
                    if savedSuccessfully {
                        successBanner
                            .animateOnAppear(delay: 0)
                    } else {
                        saveButton
                            .animateOnAppear(delay: 0.2)
                    }

                    Spacer(minLength: 40)
                }
                .padding(.top, 10)
            }
            .background {
                RadialGradient(
                    colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                    center: .top,
                    startRadius: 10,
                    endRadius: 1000
                )
                .ignoresSafeArea()
            }
            .navigationTitle("Complete Consultation")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(savedSuccessfully ? "Done" : "Cancel") {
                        dismiss()
                    }
                }
            }
            .sheet(isPresented: $showPrescriptionUpload, onDismiss: {
                // Check if a prescription was added for this appointment
                if dataStore.prescriptions.contains(where: { $0.appointmentId == appointment.id }) {
                    prescriptionUploaded = true
                }
            }) {
                if let patient = dataStore.patient(for: appointment.patientId) {
                    PrescriptionUploadView(
                        patient: patient,
                        appointment: appointment
                    )
                }
            }
        }
    }

    // MARK: - Appointment Banner

    private var appointmentBanner: some View {
        let patient = dataStore.patient(for: appointment.patientId)
        let dept = dataStore.department(for: appointment.departmentId)

        return HStack(spacing: 14) {
            ProfileAvatarView(
                initials: patient?.initials ?? "?",
                size: 52,
                color: .blue
            )
            VStack(alignment: .leading, spacing: 4) {
                Text(patient?.fullName ?? "Patient")
                    .font(.headline)
                if let dept {
                    Text(dept.name)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 4) {
                    Image(systemName: "clock")
                        .font(.caption2)
                    Text("\(appointment.scheduledDate.mediumDateString) • \(appointment.timeSlot)")
                        .font(.caption)
                }
                .foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: appointment.status.icon)
                .font(.title3)
                .foregroundStyle(accentColor.gradient)
        }
        .padding(16)
        .glassCard()
        .padding(.horizontal, 20)
    }

    // MARK: - Step 1: Prescription

    private var prescriptionSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(title: "Step 1: Prescription", icon: "doc.text.fill")
                Spacer()
                if prescriptionAction != nil {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            }
            .padding(.horizontal, 20)

            ForEach(PrescriptionAction.allCases, id: \.self) { action in
                Button {
                    withAnimation(.spring(response: 0.3)) {
                        prescriptionAction = action
                        if action == .noPrescription {
                            prescriptionUploaded = false
                        }
                        if action == .upload {
                            showPrescriptionUpload = true
                        }
                    }
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: action.icon)
                            .font(.title2)
                            .foregroundStyle(prescriptionAction == action ? accentColor.gradient : Color.gray.gradient)
                            .frame(width: 36)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(action.rawValue)
                                .font(.subheadline.bold())
                            Text(action.description)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        if prescriptionAction == action {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(accentColor.gradient)
                        } else {
                            Image(systemName: "circle")
                                .foregroundStyle(.quaternary)
                        }
                    }
                    .foregroundStyle(.primary)
                    .padding(14)
                    .glassCard()
                    .padding(.horizontal, 20)
                }
            }

            // Upload status
            if prescriptionAction == .upload {
                HStack(spacing: 8) {
                    Image(systemName: prescriptionUploaded ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .foregroundStyle(prescriptionUploaded ? .green : .orange)
                    Text(prescriptionUploaded ? "Prescription uploaded successfully" : "Prescription not yet uploaded — tap \"Upload Prescription\" above")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if prescriptionUploaded {
                        Button("Re-upload") {
                            showPrescriptionUpload = true
                        }
                        .font(.caption.bold())
                        .foregroundStyle(accentColor)
                    }
                }
                .padding(.horizontal, 24)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    // MARK: - Step 2: Completion

    private var completionSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(title: "Step 2: Appointment Status", icon: "flag.fill")
                Spacer()
                if completionAction != nil {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            }
            .padding(.horizontal, 20)

            ForEach(CompletionAction.allCases, id: \.self) { action in
                Button {
                    withAnimation(.spring(response: 0.3)) {
                        completionAction = action
                    }
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: action.icon)
                            .font(.title2)
                            .foregroundStyle(completionAction == action ?
                                (action == .complete ? Color.green : Color.purple).gradient :
                                    Color.gray.gradient)
                            .frame(width: 36)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(action.rawValue)
                                .font(.subheadline.bold())
                            Text(action.description)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        if completionAction == action {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle((action == .complete ? Color.green : Color.purple).gradient)
                        } else {
                            Image(systemName: "circle")
                                .foregroundStyle(.quaternary)
                        }
                    }
                    .foregroundStyle(.primary)
                    .padding(14)
                    .glassCard()
                    .padding(.horizontal, 20)
                }
            }
        }
    }

    // MARK: - Follow-Up Reason

    private var followUpSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Follow-Up Reason", icon: "text.quote")
                .padding(.horizontal, 20)

            TextField("e.g., Awaiting lab results, medication review in 2 weeks...", text: $followUpReason, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(3...6)
                .padding(.horizontal, 20)

            Text("Patient will be notified and prompted to book a follow-up appointment.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 24)
        }
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    // MARK: - Save Button

    private var saveButton: some View {
        VStack(spacing: 8) {
            Button {
                saveCompletion()
            } label: {
                HStack {
                    if isSaving {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: completionAction == .followUp ? "arrow.uturn.backward.circle.fill" : "checkmark.seal.fill")
                    }
                    Text(isSaving ? "Saving..." : (completionAction == .followUp ? "Mark Follow-Up Required" : "Complete Appointment"))
                        .font(.headline.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .buttonStyle(.glassProminent)
            .tint(completionAction == .followUp ? Color.purple.gradient : Color.green.gradient)
            .disabled(!canSave || isSaving)
            .padding(.horizontal, 20)

            if !canSave {
                Text(missingStepMessage)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 20)
            }
        }
    }

    private var missingStepMessage: String {
        if prescriptionAction == nil { return "Please complete Step 1 — choose a prescription action" }
        if prescriptionAction == .upload && !prescriptionUploaded { return "Please upload the prescription first" }
        if completionAction == nil { return "Please complete Step 2 — choose an appointment outcome" }
        if completionAction == .followUp && followUpReason.trimmingCharacters(in: .whitespaces).isEmpty { return "Please enter a follow-up reason" }
        return ""
    }

    // MARK: - Success Banner

    private var successBanner: some View {
        VStack(spacing: 16) {
            Image(systemName: completionAction == .followUp ? "arrow.uturn.backward.circle.fill" : "checkmark.seal.fill")
                .font(.system(size: 56))
                .foregroundStyle(completionAction == .followUp ? Color.purple.gradient : Color.green.gradient)
                .symbolEffect(.bounce)

            Text(completionAction == .followUp ? "Follow-Up Scheduled" : "Appointment Completed!")
                .font(.title3.bold())

            Text(completionAction == .followUp
                 ? "Patient has been notified and prompted to schedule a follow-up."
                 : "Patient and Admin have been notified. The consultation is complete.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 30)
        }
        .padding(.vertical, 20)
    }

    // MARK: - Save Logic

    private func saveCompletion() {
        isSaving = true
        Task {
            try? await Task.sleep(for: .seconds(0.8))

            await MainActor.run {
                if let idx = dataStore.appointments.firstIndex(where: { $0.id == appointment.id }) {
                    switch completionAction {
                    case .complete:
                        dataStore.appointments[idx].status = .completed
                        dataStore.appointments[idx].updatedAt = Date()
                    case .followUp:
                        dataStore.appointments[idx].status = .followUpPending
                        dataStore.appointments[idx].followUpReason = followUpReason
                        dataStore.appointments[idx].updatedAt = Date()
                    case .none:
                        break
                    }
                }

                isSaving = false
                withAnimation(.spring(response: 0.4)) {
                    savedSuccessfully = true
                }
            }
        }
    }
}
