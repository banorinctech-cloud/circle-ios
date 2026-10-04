import SwiftData
import SwiftUI

/// All event chats in one place.
struct ChatListView: View {
    @Query(sort: \Event.startsAt, order: .reverse) private var events: [Event]

    var body: some View {
        NavigationStack {
            Group {
                if events.isEmpty {
                    EmptyStateView(
                        systemImage: "bubble.left.and.bubble.right",
                        title: "No chats yet",
                        subtitle: "Chats appear here once you have events."
                    )
                } else {
                    List(events) { event in
                        NavigationLink {
                            EventChatView(event: event)
                        } label: {
                            HStack(spacing: 12) {
                                AvatarView(
                                    name: event.title,
                                    colorHex: "#2B6BA3",
                                    size: 44
                                )
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(event.title)
                                        .font(.headline)
                                    Text(lastMessagePreview(for: event))
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                if let last = event.messages.max(by: { $0.sentAt < $1.sentAt }) {
                                    Text(last.sentAt, style: .time)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Chat")
        }
    }

    private func lastMessagePreview(for event: Event) -> String {
        guard let last = event.messages.max(by: { $0.sentAt < $1.sentAt }) else {
            return "No messages yet"
        }
        return "\(last.senderName): \(last.body)"
    }
}

#Preview {
    ChatListView()
        .modelContainer(PreviewHelper.container())
}
