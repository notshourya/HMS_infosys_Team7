import SwiftUI
import Combine

struct PatientBillsView: View {
    @EnvironmentObject var auth: AuthService
    @StateObject private var model = PatientBillsViewModel()

    var body: some View {
        NavigationStack {
            Group {
                if auth.currentAccessToken == nil {
                    ContentUnavailableView(
                        "Sign in required",
                        systemImage: "person.crop.circle.badge.exclamationmark",
                        description: Text("Billing requires a Supabase session. Please sign out and sign in again (Patient: Google sign-in).")
                    )
                } else if model.isLoading {
                    ProgressView("Loading bills…")
                } else if let error = model.errorMessage {
                    ContentUnavailableView("Billing unavailable", systemImage: "exclamationmark.triangle", description: Text(error))
                } else if model.bills.isEmpty {
                    ContentUnavailableView("No bills", systemImage: "doc.plaintext", description: Text("You have no bills yet."))
                } else {
                    List {
                        ForEach(model.bills) { bill in
                            NavigationLink {
                                PatientBillDetailView(billId: bill.id)
                                    .environmentObject(auth)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("Consultation \(bill.consultationId.uuidString.prefix(8))")
                                        .font(.headline)
                                    Text("Status: \(bill.status.rawValue)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text(bill.createdAt.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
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
}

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
            bills = []
            errorMessage = error.localizedDescription
        }
    }
}

#Preview {
    PatientBillsView()
        .environmentObject(AuthService())
}

