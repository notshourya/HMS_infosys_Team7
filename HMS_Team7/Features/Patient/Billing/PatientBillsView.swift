import SwiftUI
import Combine

struct PatientBillsView: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var a11y: PatientAccessibilitySettings
    @EnvironmentObject var readAloudService: PatientReadAloudService
    @StateObject private var model = PatientBillsViewModel()

    private let accentColor: Color = .blue

    private var screenTitle: String {
        a11y.copy("Bills", plain: "Billing")
    }

    private var billsReadAloudSummary: String {
        guard auth.currentAccessToken != nil else {
            return "Please sign in to hear your billing summary."
        }

        if let error = model.errorMessage {
            return "Billing is unavailable right now. \(error)"
        }

        let visibleBills = model.bills.filter { $0.status != .locked }
        guard !visibleBills.isEmpty else {
            return "You do not have any bills yet."
        }

        let paidCount = visibleBills.filter { $0.status == .paid }.count
        let pendingCount = visibleBills.filter { $0.status == .open }.count
        return "You have \(visibleBills.count) bills. \(paidCount) paid and \(pendingCount) pending."
    }

    private var visibleBills: [ConsultationBill] {
        model.bills.filter { $0.status != .locked }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if auth.currentAccessToken == nil {
                        EmptyStateView(
                            icon: "person.crop.circle.badge.exclamationmark",
                            title: a11y.copy("Sign in required", plain: "Please sign in"),
                            message: a11y.copy("Billing requires an active session.", plain: "Sign in to view your billing information.")
                        )
                        .padding(.top, 60)

                    } else if model.isLoading && visibleBills.isEmpty {
                        ProgressView("Loading bills…").padding(.top, 60)

                    } else if let error = model.errorMessage, visibleBills.isEmpty {
                        EmptyStateView(
                            icon: "exclamationmark.triangle",
                            title: a11y.copy("Billing unavailable", plain: "Billing is unavailable"),
                            message: error
                        )
                        .padding(.top, 60)

                    } else if visibleBills.isEmpty {
                        EmptyStateView(
                            icon: "doc.plaintext",
                            title: a11y.copy("No Bills", plain: "No Billing Yet"),
                            message: a11y.copy("You have no bills yet.", plain: "You do not have any billing records yet.")
                        )
                        .padding(.top, 60)

                    } else {
                        VStack(spacing: 12) {
                            if model.isLoading {
                                HStack(spacing: 10) {
                                    ProgressView()
                                        .controlSize(.small)
                                    Text("Refreshing billing…")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .glassCard()
                                .padding(.horizontal, 20)
                            }

                            if let error = model.errorMessage {
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .foregroundStyle(.orange)
                                        .accessibilityHidden(true)
                                    Text(error)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                                .glassCard()
                                .padding(.horizontal, 20)
                            }

                            LazyVStack(spacing: 12) {
                                ForEach(Array(visibleBills.enumerated()), id: \.element.id) { index, bill in
                                    NavigationLink {
                                        PatientBillDetailView(billId: bill.id)
                                            .environmentObject(auth)
                                    } label: {
                                        billRow(bill)
                                            .animateOnAppear(delay: 0.05 + Double(index) * 0.05)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 20)
                        }
                    }

                    Spacer(minLength: 40)
                }
                .padding(.top, 10)
            }
            .background {
                RadialGradient(
                    colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                    center: .top, startRadius: 10, endRadius: 1000
                )
                .ignoresSafeArea()
            }
            .navigationTitle(screenTitle)
            .toolbar {
                if a11y.readAloudEnabled {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            readAloudService.toggle(billsReadAloudSummary)
                        } label: {
                            Image(systemName: readAloudService.isSpeaking ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        }
                        .patientTouchTarget()
                        .accessibilityLabel(readAloudService.isSpeaking ? "Stop reading bills summary" : "Read bills summary aloud")
                    }
                }
            }
            .task {
                guard auth.currentAccessToken != nil else { return }
                await model.load(accessToken: auth.currentAccessToken)
            }
            .refreshable {
                guard auth.currentAccessToken != nil else { return }
                await model.load(accessToken: auth.currentAccessToken)
            }
        }
    }

    // MARK: - Bill Row

    @ViewBuilder
    private func billRow(_ bill: ConsultationBill) -> some View {
        HStack(spacing: 14) {
            // Icon badge circle — same pattern as appointmentRow in PatientAppointmentsView
            ZStack {
                Circle()
                    .fill(statusColor(bill.status).opacity(0.12))
                    .frame(width: 44, height: 44)
                Image(systemName: "creditcard.fill")
                    .font(.body)
                    .foregroundStyle(statusColor(bill.status).gradient)
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Bill")
                    .font(.headline)
                    .foregroundStyle(.primary)
                Text(bill.createdAt.formatted(.dateTime.day().month(.wide).year()))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(bill.createdAt.formatted(.dateTime.hour().minute()))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 4) {
                // Capsule badge — same as PatientDashboardView appointment status badge
                Text(statusLabel(bill.status))
                    .font(.caption2.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .foregroundStyle(statusColor(bill.status))
                    .background(Capsule().fill(statusColor(bill.status).opacity(0.12)))

                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(16)
        .glassCard()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Bill from \(bill.createdAt.formatted(date: .abbreviated, time: .omitted)), status: \(statusLabel(bill.status))")
        .accessibilityHint("Opens bill details.")
    }

    // MARK: - Helpers

    private func statusLabel(_ status: ConsultationBill.Status) -> String {
        switch status {
        case .paid:      "Paid ✓"
        case .open:      "Pending"
        case .locked:    "Pending"
        case .cancelled: "Cancelled"
        }
    }

    private func statusColor(_ status: ConsultationBill.Status) -> Color {
        a11y.billStatusColor(status)
    }
}

// MARK: - ViewModel (untouched)

@MainActor
final class PatientBillsViewModel: ObservableObject {
    @Published var bills: [ConsultationBill] = []
    @Published var isLoading: Bool = false
    @Published var errorMessage: String? = nil

    func load(accessToken: String?) async {
        guard !isLoading else { return }

        guard let accessToken else {
            bills = []
            errorMessage = nil
            return
        }

        isLoading = true
        defer { isLoading = false }

        do {
            let service = try SupabaseBillingService(accessTokenProvider: { accessToken })
            bills = try await service.fetchMyBills()
            errorMessage = nil
        } catch {
            // Keep any previously loaded bills visible; just surface the error.
            errorMessage = error.localizedDescription
        }
    }
}

#Preview {
    PatientBillsView()
        .environmentObject(AuthService())
}
