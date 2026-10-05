import SwiftData
import SwiftUI

struct EventChatView: View {
    let event: Event

    @Query private var messages: [ChatMessage]
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var supabase: SupabaseService
    @AppStorage("circle.displayName") private var displayName = "You"
    @State private var draft = ""

    init(event: Event) {
        self.event = event
        let eventID = event.id
        _messages = Query(
            filter: #Predicate<ChatMessage> { $0.event?.id == eventID },
            sort: \ChatMessage.sentAt,
            order: .forward
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 10) {
                        if messages.isEmpty {
                            EmptyStateView(
                                systemImage: "bubble.left.and.bubble.right",
                                title: "No messages yet",
                                subtitle: "Say hi to everyone coming."
                            )
                        } else {
                            ForEach(messages) { message in
                                MessageBubble(message: message)
                                    .id(message.id)
                            }
                        }
                    }
                    .padding()
                }
                .onChange(of: messages.count) { _, _ in
                    if let last = messages.last {
                        withAnimation {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                }
            }

            Divider()
            HStack(spacing: 10) {
                TextField("Message the group…", text: $draft, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...4)
                Button {
                    send()
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.title2)
                }
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding()
        }
        .navigationTitle("Event Chat")
        .navigationBarTitleDisplayMode(.inline)
        .task { await supabase.openChat(eventId: event.id) }
        .onDisappear { Task { await supabase.closeChat() } }
    }

    private func send() {
        let body = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        // Generate the id up front so the realtime echo dedupes against this row.
        let id = UUID()
        let message = ChatMessage(id: id, senderName: displayName, body: body, isMe: true, event: event)
        modelContext.insert(message)
        event.messages.append(message)
        try? modelContext.save()
        draft = ""
        Task { await supabase.sendChatMessage(id: id, eventId: event.id, body: body, senderName: displayName) }
    }
}

private struct MessageBubble: View {
    let message: ChatMessage

    var body: some View {
        HStack {
            if message.isMe { Spacer(minLength: 48) }
            VStack(alignment: message.isMe ? .trailing : .leading, spacing: 2) {
                if !message.isMe {
                    Text(message.senderName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(message.body)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(message.isMe ? Color.accentColor : Color(.secondarySystemBackground))
                    .foregroundStyle(message.isMe ? .white : .primary)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                Text(message.sentAt, style: .time)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            if !message.isMe { Spacer(minLength: 48) }
        }
    }
}
