import SwiftUI
import SwiftData

@available(iOS 26, *)
struct ChatHistoryView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \SymptomChatSession.createdAt, order: .reverse)
    private var sessions: [SymptomChatSession]

    let onSelectSession: (SymptomChatSession) -> Void

    private let accentColor: Color = .blue

    var body: some View {
        NavigationStack {
            Group {
                if sessions.isEmpty {
                    emptyState
                } else {
                    sessionList
                }
            }
            .background {
                RadialGradient(
                    colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                    center: .top, startRadius: 10, endRadius: 1000
                )
                .ignoresSafeArea()
            }
            .navigationTitle("Chat History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                        .font(.headline)
                }
                if !sessions.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Clear All", role: .destructive) {
                            clearAll()
                        }
                        .font(.subheadline)
                        .foregroundStyle(.red)
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "bubble.left.and.text.bubble.right")
                .font(.system(size: 48))
                .foregroundStyle(accentColor.opacity(0.5))
            Text("No past conversations")
                .font(.headline.bold())
            Text("Your symptom chats will appear here so you can revisit them anytime.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
    }

    private var sessionList: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                ForEach(sessions) { session in
                    sessionCard(session)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
        }
    }

    private func sessionCard(_ session: SymptomChatSession) -> some View {
        Button {
            onSelectSession(session)
            dismiss()
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(Color.blue.opacity(0.15))
                        .frame(width: 44, height: 44)
                    Image(systemName: "stethoscope")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.blue.gradient)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(session.title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text(session.summary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)

                    HStack(spacing: 8) {
                        if !session.suggestedDepartments.isEmpty {
                            Text(session.suggestedDepartments)
                                .font(.caption2.bold())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .foregroundStyle(.blue)
                                .background(Capsule().fill(Color.blue.opacity(0.15)))
                                .lineLimit(1)
                        }

                        Text(session.createdAt.formatted(.relative(presentation: .named)))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(.tertiary)
            }
            .glassCard(cornerRadius: 20)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(role: .destructive) {
                deleteSession(session)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private func deleteSession(_ session: SymptomChatSession) {
        modelContext.delete(session)
        try? modelContext.save()
    }

    private func clearAll() {
        for session in sessions {
            modelContext.delete(session)
        }
        try? modelContext.save()
    }
}
