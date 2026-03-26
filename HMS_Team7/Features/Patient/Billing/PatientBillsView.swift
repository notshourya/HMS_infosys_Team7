import SwiftUI
import Combine

struct PatientBillsView: View {
    @EnvironmentObject var auth: AuthService
    @StateObject private var model = PatientBillsViewModel()

    private let accentColor: Color = .blue

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if auth.currentAccessToken == nil {
                        EmptyStateView(
                            icon: "person.crop.circle.badge.exclamationmark",
                            title: "Sign in required",
                            message: "Billing requires an active session."
                        )
                        .padding(.top, 60)

                    } else if model.isLoading && model.bills.isEmpty {
                        ProgressView("Loading bills…").padding(.top, 60)

                    } else if let error = model.errorMessage {
                        EmptyStateView(
                            icon: "exclamationmark.triangle",
                            title: "Billing unavailable",
                            message: error
                        )
                        .padding(.top, 60)

                    } else if model.bills.filter({ $0.status != .locked }).isEmpty {
                        EmptyStateView(
                            icon: "doc.plaintext",
                            title: "No Bills",
                            message: "You have no bills yet."
                        )
                        .padding(.top, 60)

                    } else {
                        LazyVStack(spacing: 12) {
                            ForEach(Array(model.bills.filter { $0.status != .locked }.enumerated()), id: \.element.id) { index, bill in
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
            .navigationTitle("Bills")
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
        switch status {
        case .paid:             .green
        case .open, .locked:   .orange
        case .cancelled:        .red
        }
    }
}

// MARK: - ViewModel (untouched)

@MainActor
final class PatientBillsViewModel: ObservableObject {
    @Published var bills: [ConsultationBill] = []
    @Published var isLoading: Bool = false
    @Published var errorMessage: String? = nil

    func load(accessToken: String?) async {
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
