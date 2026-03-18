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
    @State private var outcomeAction: OutcomeAction? = nil
    @State private var followUpReason: String = ""
    @State private var showPrescriptionUpload = false
    @State private var prescriptionUploaded = false
    @State private var prescriptionDraft: PrescriptionDraft? = nil
    @State private var isSaving = false
    @State private var savedSuccessfully = false
    @State private var saveError: String? = nil

    enum OutcomeAction {
        case complete
        case followUp
    }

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

    private var canSave: Bool {
        guard prescriptionAction != nil else { return false }
        if prescriptionAction == .upload && !prescriptionUploaded { return false }
        guard outcomeAction != nil else { return false }
        if outcomeAction == .followUp && followUpReason.trimmingCharacters(in: .whitespaces).isEmpty { return false }
        return true
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    appointmentBanner
                        .animateOnAppear(delay: 0)

                    prescriptionSection
                        .animateOnAppear(delay: 0.05)

                    outcomeSection
                        .animateOnAppear(delay: 0.1)

                    if outcomeAction == .followUp {
                        followUpReasonField
                            .animateOnAppear(delay: 0.15)
                    }

                    if savedSuccessfully {
                        successBanner
                            .animateOnAppear(delay: 0)
                    } else {
                        saveButton
                            .animateOnAppear(delay: 0.1)
                    }

                    Spacer(minLength: 40)
                }
                .padding(.top, 16)
            }
            .background {
                RadialGradient(
                    colors: [accentColor.opacity(0.10), Color(.systemGroupedBackground)],
                    center: .top,
                    startRadius: 10,
                    endRadius: 900
                )
                .ignoresSafeArea()
            }
            .navigationTitle("Complete Consultation")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(.red)
                }
            }
            .sheet(isPresented: $showPrescriptionUpload, onDismiss: {
                if prescriptionDraft != nil {
                    prescriptionUploaded = true
                }
            }) {
                if let patient = dataStore.patient(for: appointment.patientId) {
                    PrescriptionUploadView(
                        patient: patient,
                        appointment: appointment,
                        onDraftReady: { draft in
                            prescriptionDraft = draft
                        }
                    )
                }
            }
            .alert("Could Not Complete", isPresented: Binding(
                get: { saveError != nil },
                set: { if !$0 { saveError = nil } }
            )) {
                Button("OK") { saveError = nil }
            } message: {
                Text(saveError ?? "")
            }
        }
    }

    // MARK: - Appointment Banner

    private var appointmentBanner: some View {
        let patient = dataStore.patient(for: appointment.patientId)
        let dept = dataStore.department(for: appointment.departmentId)

        return HStack(spacing: 14) {
            ProfileAvatarView(initials: patient?.initials ?? "?", size: 48, color: .blue)
            VStack(alignment: .leading, spacing: 3) {
                Text(patient?.fullName ?? "Patient")
                    .font(.headline)
                HStack(spacing: 6) {
                    if let dept {
                        Text(dept.name)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("·")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    Text("\(appointment.scheduledDate.mediumDateString) · \(appointment.timeSlot)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        .padding(16)
        .glassCard()
        .padding(.horizontal, 20)
    }

    // MARK: - Prescription Section

    private var prescriptionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Prescription", icon: "doc.text.fill")
                .padding(.horizontal, 20)

            VStack(spacing: 0) {
                optionRow(
                    icon: "doc.text.fill",
                    iconColor: accentColor,
                    title: "Upload Prescription",
                    isSelected: prescriptionAction == .upload,
                    showDivider: true
                ) {
                    prescriptionAction = .upload
                    showPrescriptionUpload = true
                }

                optionRow(
                    icon: "hand.raised.fill",
                    iconColor: .orange,
                    title: "No Prescription Needed",
                    isSelected: prescriptionAction == .noPrescription,
                    showDivider: false
                ) {
                    prescriptionAction = .noPrescription
                    prescriptionUploaded = false
                }
            }
            .glassCard()
            .padding(.horizontal, 20)

            if prescriptionAction == .upload {
                HStack(spacing: 8) {
                    Image(systemName: prescriptionUploaded ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .foregroundStyle(prescriptionUploaded ? .green : .orange)
                        .font(.caption)
                    Text(prescriptionUploaded ? "Uploaded successfully" : "Not yet uploaded")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if prescriptionUploaded {
                        Button("Re-upload") { showPrescriptionUpload = true }
                            .font(.caption.bold())
                            .foregroundStyle(accentColor)
                    }
                }
                .padding(.horizontal, 26)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    // MARK: - Outcome Section

    private var outcomeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Appointment Outcome", icon: "flag.fill")
                .padding(.horizontal, 20)

            VStack(spacing: 0) {
                optionRow(
                    icon: "checkmark.seal.fill",
                    iconColor: .green,
                    title: "Complete",
                    isSelected: outcomeAction == .complete,
                    showDivider: true
                ) {
                    withAnimation(.spring(response: 0.3)) { outcomeAction = .complete }
                }

                optionRow(
                    icon: "arrow.uturn.backward.circle.fill",
                    iconColor: .purple,
                    title: "Follow-Up Required",
                    isSelected: outcomeAction == .followUp,
                    showDivider: false
                ) {
                    withAnimation(.spring(response: 0.3)) { outcomeAction = .followUp }
                }
            }
            .glassCard()
            .padding(.horizontal, 20)
        }
    }

    // MARK: - Follow-Up Reason Field

    private var followUpReasonField: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Follow-Up Reason", icon: "text.quote")
                .padding(.horizontal, 20)
            TextField("e.g., Awaiting lab results, review in 2 weeks…", text: $followUpReason, axis: .vertical)
                .glassField()
                .lineLimit(2...5)
                .padding(.horizontal, 20)
            Text("Patient will be notified to book a follow-up appointment.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 26)
        }
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    @ViewBuilder
    private func optionRow(icon: String, iconColor: Color, title: String, isSelected: Bool, showDivider: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundStyle(isSelected ? iconColor.gradient : Color.gray.opacity(0.5).gradient)
                    .frame(width: 28)
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                Spacer()
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? iconColor.gradient : Color.gray.opacity(0.3).gradient)
                    .font(.body)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .buttonStyle(.plain)
        if showDivider {
            Divider().padding(.leading, 58)
        }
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
                        Image(systemName: "checkmark.seal.fill")
                    }
                    Text(isSaving ? "Saving…" : outcomeAction == .followUp ? "Mark Follow-Up Required" : "Complete Appointment")
                        .font(.headline.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .buttonStyle(.glassProminent)
            .tint(outcomeAction == .followUp ? Color.purple.gradient : Color.green.gradient)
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
        if prescriptionAction == nil { return "Choose a prescription option above" }
        if prescriptionAction == .upload && !prescriptionUploaded { return "Please upload the prescription first" }
        if outcomeAction == nil { return "Choose an appointment outcome above" }
        if outcomeAction == .followUp && followUpReason.trimmingCharacters(in: .whitespaces).isEmpty { return "Enter a reason for the follow-up" }
        return ""
    }

    // MARK: - Success Banner

    private var successBanner: some View {
        let isFollowUp = outcomeAction == .followUp
        return VStack(spacing: 16) {
            Image(systemName: isFollowUp ? "arrow.uturn.backward.circle.fill" : "checkmark.seal.fill")
                .font(.system(size: 56))
                .foregroundStyle(isFollowUp ? Color.purple.gradient : Color.green.gradient)
                .symbolEffect(.bounce)

            Text(isFollowUp ? "Follow-Up Scheduled" : "Appointment Completed!")
                .font(.title3.bold())

            Text(isFollowUp
                 ? "Patient has been notified and prompted to book a follow-up."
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
        guard let token = auth.currentAccessToken else { return }
        isSaving = true
        saveError = nil
        Task {
            do {
                // 1. Save prescription draft first (if doctor uploaded one)
                if let draft = prescriptionDraft {
                    let saved = try await PrescriptionService.shared.savePrescription(
                        appointmentId:        draft.appointmentId,
                        doctorId:             draft.doctorId,
                        patientId:            draft.patientId,
                        diagnosis:            draft.diagnosis,
                        doctorNotes:          draft.doctorNotes,
                        validUntil:           draft.validUntil,
                        version:              draft.version,
                        parentPrescriptionId: draft.parentPrescriptionId,
                        medications:          draft.medications,
                        labTests:             draft.labTests,
                        scanPath:             draft.scanPath,
                        scanKey:              draft.scanKey,
                        accessToken:          token
                    )
                    await MainActor.run {
                        dataStore.prescriptions.insert(saved, at: 0)
                    }
                }

                // 2. Mark appointment as completed or follow-up pending
                let isFollowUp = outcomeAction == .followUp
                let reasonArg = isFollowUp ? followUpReason.trimmingCharacters(in: .whitespaces) : nil
                let statusString = isFollowUp ? "follow_up_pending" : "completed"

                try await SupabaseAppointmentService.shared.updateAppointmentStatus(
                    accessToken: token,
                    appointmentId: appointment.id,
                    status: statusString,
                    reason: reasonArg
                )

                await MainActor.run {
                    if let idx = dataStore.appointments.firstIndex(where: { $0.id == appointment.id }) {
                        dataStore.appointments[idx].status = isFollowUp ? .followUpPending : .completed
                        dataStore.appointments[idx].followUpReason = reasonArg
                        dataStore.appointments[idx].updatedAt = Date()
                    }
                    isSaving = false
                    withAnimation(.spring(response: 0.4)) {
                        savedSuccessfully = true
                    }
                }

                // Auto-dismiss after success animation
                try? await Task.sleep(nanoseconds: 1_800_000_000)
                await MainActor.run { dismiss() }

            } catch {
                print("[ConsultationCompletion] Save failed: \(error)")
                await MainActor.run {
                    isSaving = false
                    saveError = error.localizedDescription
                }
            }
        }
    }
}
