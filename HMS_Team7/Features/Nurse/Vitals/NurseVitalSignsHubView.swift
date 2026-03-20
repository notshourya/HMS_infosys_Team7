//
//  NurseVitalSignsHubView.swift
//  HMS
//
//  Hospital Management System — Nurse Patient Vitals
//

import SwiftUI
import Combine
#if canImport(UIKit)
import UIKit
#endif

@MainActor
final class NursePatientVitalsViewModel: ObservableObject {
    struct PatientRow: Identifiable, Hashable {
        let id: UUID
        let fullName: String
        let email: String
        let dob: Date?
        let gender: String?
        let bloodType: String?
        let weightKg: Double?

        var initials: String {
            let parts = fullName.split(separator: " ")
            let first = parts.first?.prefix(1) ?? ""
            let last = parts.count > 1 ? parts.last?.prefix(1) ?? "" : ""
            return "\(first)\(last)".uppercased()
        }

        var age: Int? {
            guard let dob else { return nil }
            return Calendar.current.dateComponents([.year], from: dob, to: Date()).year
        }
    }

    struct VitalSignsPayload: Codable {
        let bloodPressureSystolic: Int
        let bloodPressureDiastolic: Int
        let temperatureCelsius: Double
        let weightKg: Double
        let heartRateBpm: Int
        let oxygenSaturationPercent: Int
    }

    struct VitalRecord: Identifiable {
        let id: UUID
        let recordedAt: Date
        let payload: VitalSignsPayload
    }

    @Published private(set) var patients: [PatientRow] = []
    @Published private(set) var recordsByPatient: [UUID: [VitalRecord]] = [:]
    @Published var isLoadingPatients = false
    @Published var isSaving = false
    @Published var errorMessage: String?
    @Published var successMessage: String?

    private struct PatientProfile: Decodable {
        let id: UUID
        let email: String
        let fullName: String?

        enum CodingKeys: String, CodingKey {
            case id
            case email
            case fullName = "full_name"
        }
    }

    private struct PatientAccount: Decodable {
        let userId: UUID
        let dob: Date?
        let gender: String?
        let bloodType: String?
        let weightKg: Double?

        enum CodingKeys: String, CodingKey {
            case userId = "user_id"
            case dob
            case gender
            case bloodType = "blood_type"
            case weightKg = "weight_kg"
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            userId = try container.decode(UUID.self, forKey: .userId)
            gender = try container.decodeIfPresent(String.self, forKey: .gender)
            bloodType = try container.decodeIfPresent(String.self, forKey: .bloodType)
            weightKg = try container.decodeIfPresent(Double.self, forKey: .weightKg)

            if let raw = try container.decodeIfPresent(String.self, forKey: .dob), !raw.isEmpty {
                let formatter = DateFormatter()
                formatter.calendar = Calendar(identifier: .iso8601)
                formatter.locale = Locale(identifier: "en_US_POSIX")
                formatter.dateFormat = "yyyy-MM-dd"
                dob = formatter.date(from: raw)
            } else {
                dob = nil
            }
        }
    }

    private struct VitalSignRow: Decodable {
        let id: UUID
        let recordedAt: Date
        let heartRate: Int?
        let bpSystolic: Int?
        let bpDiastolic: Int?
        let spo2: Int?
        let temperature: Double?
        let weight: Double?
        let notes: String?

        enum CodingKeys: String, CodingKey {
            case id
            case recordedAt = "recorded_at"
            case heartRate = "heart_rate"
            case bpSystolic = "bp_systolic"
            case bpDiastolic = "bp_diastolic"
            case spo2
            case temperature
            case weight
            case notes
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(UUID.self, forKey: .id)
            heartRate = try container.decodeIfPresent(Int.self, forKey: .heartRate)
            bpSystolic = try container.decodeIfPresent(Int.self, forKey: .bpSystolic)
            bpDiastolic = try container.decodeIfPresent(Int.self, forKey: .bpDiastolic)
            spo2 = try container.decodeIfPresent(Int.self, forKey: .spo2)
            temperature = try container.decodeIfPresent(Double.self, forKey: .temperature)
            weight = try container.decodeIfPresent(Double.self, forKey: .weight)
            notes = try container.decodeIfPresent(String.self, forKey: .notes)

            let raw = try container.decode(String.self, forKey: .recordedAt)
            if let date = Self.fractional.date(from: raw) ?? Self.plain.date(from: raw) {
                recordedAt = date
            } else {
                throw DecodingError.dataCorruptedError(
                    forKey: .recordedAt,
                    in: container,
                    debugDescription: "Invalid vital_signs.recorded_at: \(raw)"
                )
            }
        }

        private static let fractional: ISO8601DateFormatter = {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return formatter
        }()

        private static let plain: ISO8601DateFormatter = {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime]
            return formatter
        }()
    }

    func loadPatients(accessToken: String) async {
        isLoadingPatients = true
        errorMessage = nil

        do {
            async let profilesTask = fetchPatientProfiles(accessToken: accessToken)
            async let accountsTask = fetchPatientAccounts(accessToken: accessToken)

            let (profiles, accounts) = try await (profilesTask, accountsTask)
            let accountMap = Dictionary(uniqueKeysWithValues: accounts.map { ($0.userId, $0) })

            patients = profiles.map { profile in
                let account = accountMap[profile.id]
                let resolvedName = profile.fullName?.trimmingCharacters(in: .whitespacesAndNewlines)
                return PatientRow(
                    id: profile.id,
                    fullName: (resolvedName?.isEmpty == false ? resolvedName! : profile.email),
                    email: profile.email,
                    dob: account?.dob,
                    gender: account?.gender,
                    bloodType: account?.bloodType,
                    weightKg: account?.weightKg
                )
            }
        } catch {
            if !shouldIgnore(error) {
                errorMessage = userFacingMessage(for: error)
            }
        }

        isLoadingPatients = false
    }

    func loadVitals(for patientId: UUID, accessToken: String) async {
        errorMessage = nil
        successMessage = nil

        do {
            let entries = try await fetchVitalEntries(patientId: patientId, accessToken: accessToken)
            recordsByPatient[patientId] = entries.compactMap(Self.makeRecord)
        } catch {
            if !shouldIgnore(error) {
                errorMessage = userFacingMessage(for: error)
            }
        }
    }

    func latestRecord(for patientId: UUID) -> VitalRecord? {
        recordsByPatient[patientId]?.sorted(by: { $0.recordedAt > $1.recordedAt }).first
    }

    func saveVitals(
        patientId: UUID,
        nurseId: UUID?,
        accessToken: String,
        systolic: Int,
        diastolic: Int,
        temperature: Double,
        weight: Double,
        heartRate: Int,
        oxygenSaturation: Int
    ) async -> Bool {
        isSaving = true
        errorMessage = nil
        successMessage = nil

        let payload = VitalSignsPayload(
            bloodPressureSystolic: systolic,
            bloodPressureDiastolic: diastolic,
            temperatureCelsius: temperature,
            weightKg: weight,
            heartRateBpm: heartRate,
            oxygenSaturationPercent: oxygenSaturation
        )

        do {
            try await insertVitalEntry(patientId: patientId, nurseId: nurseId, payload: payload, accessToken: accessToken)
            try? await updatePatientWeight(patientId: patientId, weightKg: weight, accessToken: accessToken)
            await loadVitals(for: patientId, accessToken: accessToken)
            await loadPatients(accessToken: accessToken)
            successMessage = "Vital signs saved to the patient record."
            isSaving = false
            return true
        } catch {
            if !shouldIgnore(error) {
                errorMessage = userFacingMessage(for: error)
            }
            isSaving = false
            return false
        }
    }

    private func fetchPatientProfiles(accessToken: String) async throws -> [PatientProfile] {
        let request = try makeRequest(
            path: "rest/v1/profiles",
            queryItems: [
                URLQueryItem(name: "select", value: "id,email,full_name"),
                URLQueryItem(name: "role", value: "eq.patient"),
                URLQueryItem(name: "is_active", value: "eq.true"),
                URLQueryItem(name: "order", value: "full_name.asc.nullslast"),
            ],
            accessToken: accessToken
        )

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
        return try JSONDecoder().decode([PatientProfile].self, from: data)
    }

    private func fetchPatientAccounts(accessToken: String) async throws -> [PatientAccount] {
        let request = try makeRequest(
            path: "rest/v1/patient_accounts",
            queryItems: [
                URLQueryItem(name: "select", value: "user_id,dob,gender,blood_type,weight_kg"),
            ],
            accessToken: accessToken
        )

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
        return try JSONDecoder().decode([PatientAccount].self, from: data)
    }

    private func fetchVitalEntries(patientId: UUID, accessToken: String) async throws -> [VitalSignRow] {
        let request = try makeRequest(
            path: "rest/v1/vital_signs",
            queryItems: [
                URLQueryItem(name: "select", value: "id,recorded_at,heart_rate,bp_systolic,bp_diastolic,spo2,temperature,weight,notes"),
                URLQueryItem(name: "patient_id", value: "eq.\(patientId.uuidString.lowercased())"),
                URLQueryItem(name: "order", value: "recorded_at.desc"),
            ],
            accessToken: accessToken
        )

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
        return try JSONDecoder().decode([VitalSignRow].self, from: data)
    }

    private func insertVitalEntry(patientId: UUID, nurseId: UUID?, payload: VitalSignsPayload, accessToken: String) async throws {
        struct RequestBody: Encodable {
            let patient_id: UUID
            let nurse_id: UUID?
            let recorded_at: String
            let heart_rate: Int
            let bp_systolic: Int
            let bp_diastolic: Int
            let spo2: Int
            let temperature: Double
            let weight: Double
            let notes: String?
        }

        var request = try makeRequest(
            path: "rest/v1/vital_signs",
            queryItems: [],
            accessToken: accessToken,
            method: "POST"
        )
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("return=representation", forHTTPHeaderField: "Prefer")
        request.httpBody = try JSONEncoder().encode(
            RequestBody(
                patient_id: patientId,
                nurse_id: nurseId,
                recorded_at: Self.iso8601.string(from: Date()),
                heart_rate: payload.heartRateBpm,
                bp_systolic: payload.bloodPressureSystolic,
                bp_diastolic: payload.bloodPressureDiastolic,
                spo2: payload.oxygenSaturationPercent,
                temperature: payload.temperatureCelsius,
                weight: payload.weightKg,
                notes: nil
            )
        )

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
    }

    private func updatePatientWeight(patientId: UUID, weightKg: Double, accessToken: String) async throws {
        var request = try makeRequest(
            path: "rest/v1/patient_accounts",
            queryItems: [
                URLQueryItem(name: "user_id", value: "eq.\(patientId.uuidString.lowercased())"),
            ],
            accessToken: accessToken,
            method: "PATCH"
        )
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["weight_kg": weightKg])

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
    }

    private func makeRequest(
        path: String,
        queryItems: [URLQueryItem],
        accessToken: String,
        method: String = "GET"
    ) throws -> URLRequest {
        guard let baseURL = SupabaseConfig.url else {
            throw URLError(.badURL)
        }

        var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)
        components?.queryItems = queryItems

        guard let url = components?.url else {
            throw URLError(.badURL)
        }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        return request
    }

    private func validate(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse, 200..<300 ~= http.statusCode else {
            let message = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw NSError(
                domain: "NursePatientVitals",
                code: (response as? HTTPURLResponse)?.statusCode ?? -1,
                userInfo: [NSLocalizedDescriptionKey: message]
            )
        }
    }

    private static func makeRecord(from entry: VitalSignRow) -> VitalRecord? {
        guard let heartRate = entry.heartRate,
              let systolic = entry.bpSystolic,
              let diastolic = entry.bpDiastolic,
              let spo2 = entry.spo2,
              let temperature = entry.temperature,
              let weight = entry.weight else {
            return nil
        }

        return VitalRecord(
            id: entry.id,
            recordedAt: entry.recordedAt,
            payload: VitalSignsPayload(
                bloodPressureSystolic: systolic,
                bloodPressureDiastolic: diastolic,
                temperatureCelsius: temperature,
                weightKg: weight,
                heartRateBpm: heartRate,
                oxygenSaturationPercent: spo2
            )
        )
    }

    private static let iso8601: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private func shouldIgnore(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return true }
        return nsError.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "cancelled"
    }

    private func userFacingMessage(for error: Error) -> String {
        let nsError = error as NSError
        let message = nsError.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        return message.isEmpty ? "Something went wrong. Please try again." : message
    }
}

struct NursePatientsHubView: View {
    var body: some View {
        NavigationStack {
            NurseVitalSignsHubView(embedded: true)
        }
    }
}

struct NurseVitalSignsHubView: View {
    @EnvironmentObject private var auth: AuthService
    @StateObject private var vm = NursePatientVitalsViewModel()

    @State private var searchText = ""

    var embedded: Bool = false

    private var filteredPatients: [NursePatientVitalsViewModel.PatientRow] {
        guard !searchText.isEmpty else { return vm.patients }
        return vm.patients.filter {
            $0.fullName.localizedCaseInsensitiveContains(searchText) ||
            $0.email.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        if embedded { content } else { NavigationStack { content } }
    }

    private var content: some View {
        ScrollView {
            VStack(spacing: 16) {
                if filteredPatients.isEmpty {
                    EmptyStateView(
                        icon: "person.2.slash",
                        title: "No Patients Found",
                        message: vm.isLoadingPatients && searchText.isEmpty
                            ? ""
                            : (searchText.isEmpty ? "No patient records available." : "No results for \"\(searchText)\".")
                    )
                    .padding(.top, 40)
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(filteredPatients) { patient in
                            NavigationLink(value: patient) {
                                patientRow(patient)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 20)
                }

                if let error = vm.errorMessage, !error.isEmpty {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding(.horizontal, 20)
                }

                Spacer(minLength: 40)
            }
            .padding(.top, 10)
        }
        .background {
            RadialGradient(
                colors: [Color.teal.opacity(0.12), Color(.systemGroupedBackground)],
                center: .top,
                startRadius: 10,
                endRadius: 1000
            )
            .ignoresSafeArea()
        }
        .navigationTitle("Patients")
        .searchable(text: $searchText, prompt: "Search patients")
        .navigationDestination(for: NursePatientVitalsViewModel.PatientRow.self) { patient in
            NursePatientVitalsDetailView(patient: patient, vm: vm)
        }
        .task {
            guard vm.patients.isEmpty, let token = auth.currentAccessToken else { return }
            await vm.loadPatients(accessToken: token)
        }
        .refreshable {
            guard let token = auth.currentAccessToken else { return }
            await vm.loadPatients(accessToken: token)
        }
    }

    private func patientRow(_ patient: NursePatientVitalsViewModel.PatientRow) -> some View {
        HStack(spacing: 14) {
            ProfileAvatarView(initials: patient.initials, size: 48, color: .blue)

            VStack(alignment: .leading, spacing: 4) {
                Text(patient.fullName)
                    .font(.headline)

                HStack(spacing: 8) {
                    if let age = patient.age {
                        Label("\(age)y", systemImage: "calendar")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if let blood = patient.bloodType, !blood.isEmpty {
                        Label(blood, systemImage: "drop.fill")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(14)
        .glassCard()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(patient.fullName)\(patient.age.map { ", age \($0)" } ?? "")\(patient.bloodType.map { ", blood type \($0)" } ?? "")")
    }
}

struct NursePatientVitalsDetailView: View {
    @EnvironmentObject private var auth: AuthService

    let patient: NursePatientVitalsViewModel.PatientRow
    @ObservedObject var vm: NursePatientVitalsViewModel

    private let accentColor: Color = .teal

    @State private var systolic = ""
    @State private var diastolic = ""
    @State private var temperature = ""
    @State private var weight = ""
    @State private var heartRate = ""
    @State private var oxygenSaturation = ""
    @State private var didLoadInitialWeight = false

    private var parsedInput: (Int, Int, Double, Double, Int, Int)? {
        guard let systolicValue = Int(systolic),
              let diastolicValue = Int(diastolic),
              let temperatureValue = Double(temperature),
              let weightValue = Double(weight),
              let heartRateValue = Int(heartRate),
              let oxygenValue = Int(oxygenSaturation) else {
            return nil
        }
        return (systolicValue, diastolicValue, temperatureValue, weightValue, heartRateValue, oxygenValue)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                headerCard

                if let latest = vm.latestRecord(for: patient.id) {
                    latestVitalsCard(latest)
                }

                formCard
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 18)
        }
        .background {
            RadialGradient(
                colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                center: .top,
                startRadius: 10,
                endRadius: 900
            )
            .ignoresSafeArea()
        }
        .navigationTitle("Vital Signs")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if !didLoadInitialWeight {
                resetForm()
                didLoadInitialWeight = true
            }
            guard let token = auth.currentAccessToken else { return }
            await vm.loadVitals(for: patient.id, accessToken: token)
        }
    }

    private var headerCard: some View {
        HStack(spacing: 14) {
            ProfileAvatarView(initials: patient.initials, size: 56, color: .blue)

            VStack(alignment: .leading, spacing: 6) {
                Text(patient.fullName)
                    .font(.title3.bold())

                Text(patient.email)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                HStack(spacing: 8) {
                    if let age = patient.age {
                        infoPill("\(age)y")
                    }

                    if let gender = patient.gender, !gender.isEmpty {
                        infoPill(gender)
                    }

                    if let blood = patient.bloodType, !blood.isEmpty {
                        infoPill(blood)
                    }
                }
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .glassCard()
    }

    private func latestVitalsCard(_ record: NursePatientVitalsViewModel.VitalRecord) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                SectionHeader(title: "Latest Record", icon: "waveform.path.ecg.rectangle")
                Spacer()
                Text(record.recordedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                metricTile("\(record.payload.bloodPressureSystolic)/\(record.payload.bloodPressureDiastolic)", label: "Blood Pressure")
                metricTile(String(format: "%.1f C", record.payload.temperatureCelsius), label: "Temperature")
                metricTile(String(format: "%.1f kg", record.payload.weightKg), label: "Weight")
                metricTile("\(record.payload.heartRateBpm) bpm", label: "Heart Rate")
                metricTile("\(record.payload.oxygenSaturationPercent)%", label: "Oxygen Saturation")
            }
        }
        .padding(18)
        .glassCard()
    }

    private var formCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionHeader(title: "Record Vital Signs", icon: "cross.case.fill")

            HStack(spacing: 12) {
                valueField("Systolic", text: $systolic, unit: "mmHg")
                valueField("Diastolic", text: $diastolic, unit: "mmHg")
            }

            HStack(spacing: 12) {
                valueField("Temperature", text: $temperature, unit: "C")
                valueField("Weight", text: $weight, unit: "kg")
            }

            HStack(spacing: 12) {
                valueField("Heart Rate", text: $heartRate, unit: "bpm")
                valueField("Oxygen Saturation", text: $oxygenSaturation, unit: "%")
            }

            if let success = vm.successMessage {
                Text(success)
                    .font(.footnote)
                    .foregroundStyle(.green)
            }

            if let error = vm.errorMessage {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }

            Button {
                Task {
                    guard let token = auth.currentAccessToken,
                          let values = parsedInput else { return }

                    let saved = await vm.saveVitals(
                        patientId: patient.id,
                        nurseId: auth.currentUserId,
                        accessToken: token,
                        systolic: values.0,
                        diastolic: values.1,
                        temperature: values.2,
                        weight: values.3,
                        heartRate: values.4,
                        oxygenSaturation: values.5
                    )

                    if saved {
                        resetForm()
                        dismissKeyboard()
                    }
                }
            } label: {
                HStack {
                    if vm.isSaving {
                        ProgressView()
                            .tint(.white)
                    }

                    Text(vm.isSaving ? "Saving..." : "Save to Patient Record")
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(parsedInput == nil ? Color.gray.opacity(0.2) : Color.teal)
                .foregroundColor(parsedInput == nil ? .secondary : .white)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .disabled(parsedInput == nil || vm.isSaving)
        }
        .padding(18)
        .glassCard()
    }

    private func valueField(_ title: String, text: Binding<String>, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                TextField(title, text: text)
                    .keyboardType(.decimalPad)
                    .textFieldStyle(.plain)

                Text(unit)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.white.opacity(0.7))
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func metricTile(_ value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(value)
                .font(.headline)

            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(0.7))
        )
    }

    private func infoPill(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Capsule().fill(.ultraThinMaterial))
    }

    private func dismissKeyboard() {
        #if canImport(UIKit)
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        #endif
    }

    private func resetForm() {
        systolic = ""
        diastolic = ""
        temperature = ""
        weight = patient.weightKg.map { String(format: "%.1f", $0) } ?? ""
        heartRate = ""
        oxygenSaturation = ""
    }
}

#Preview {
    NursePatientsHubView()
        .environmentObject(AuthService())
}
