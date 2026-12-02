import SwiftData
import SwiftUI

struct EventChatView: View {
    let event: Event

    @Query private var messages: [ChatMessage]
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var supabase: SupabaseService
    @AppStorage("circle.displayName") private var displayName = "You"
    @State private var draft = ""
    @State private var failedSends: Set<UUID> = []
    @State private var reportingMessage: ChatMessage?
    @State private var blockingMessage: ChatMessage?
    @State private var blockError: String?

    /// Messages I can actually see: hidden when I reported the message
    /// or blocked its sender (Apple Guideline 1.2). The @Query still
    /// fetches everything — filtering here keeps the block working even
    /// for content that arrived before the block.
    private var visibleMessages: [ChatMessage] {
        messages.filter { message in
            !supabase.isContentHidden(message.id)
                && !supabase.isUserBlocked(message.senderUserId)
        }
    }

    init(event: Event) {
        self.event = event
        let eventID = event.id
        _messages = Query(
            filter: #Predicate<ChatMessage> { $0.eventId == eventID },
            sort: \ChatMessage.sentAt,
            order: .forward
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 10) {
                        if visibleMessages.isEmpty {
                            EmptyStateView(
                                systemImage: "bubble.left.and.bubble.right",
                                title: "No messages yet",
                                subtitle: "Say hi to everyone coming."
                            )
                        } else {
                            ForEach(visibleMessages) { message in
                                MessageBubble(message: message,
                                              failed: failedSends.contains(message.id)) {
                                    retry(message)
                                }
                                .id(message.id)
                                .contextMenu {
                                    if !message.isMe {
                                        Button("Report Message") {
                                            reportingMessage = message
                                        }
                                        if message.senderUserId != nil {
                                            Button("Block \(message.senderName)",
                                                   role: .destructive) {
                                                blockingMessage = message
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding()
                }
                .onChange(of: visibleMessages.count) { _, _ in
                    if let last = visibleMessages.last {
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
        .sheet(item: $reportingMessage) { message in
            ReportContentSheet(title: "Report Message") { reason in
                await supabase.reportContent(type: .chatMessage,
                                             contentId: message.id, reason: reason)
            }
        }
        .alert("Block \(blockingMessage?.senderName ?? "this user")?",
               isPresented: Binding(
                   get: { blockingMessage != nil },
                   set: { if !$0 { blockingMessage = nil } }
               ),
               presenting: blockingMessage) { message in
            Button("Block", role: .destructive) {
                Task { await block(message) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("You won't see their messages or photos. You can unblock them in Profile > Blocked Users.")
        }
        .alert("Couldn't block user", isPresented: .constant(blockError != nil)) {
            Button("OK") { blockError = nil }
        } message: {
            Text(blockError ?? "")
        }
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
        Task {
            // Track the send: on failure the bubble shows "Not delivered"
            // with tap-to-retry instead of silently diverging.
            if await !supabase.sendChatMessage(id: id, eventId: event.id, body: body, senderName: displayName) {
                failedSends.insert(id)
            }
        }
    }

    private func retry(_ message: ChatMessage) {
        failedSends.remove(message.id)
        Task {
            if await !supabase.sendChatMessage(id: message.id, eventId: event.id,
                                              body: message.body, senderName: message.senderName) {
                failedSends.insert(message.id)
            }
        }
    }

    private func block(_ message: ChatMessage) async {
        guard let senderId = message.senderUserId else { return }
        if await !supabase.blockUser(senderId, displayName: message.senderName) {
            blockError = "Couldn't block \(message.senderName). Check your connection and try again."
        }
    }
}

private struct MessageBubble: View {
    let message: ChatMessage
    var failed: Bool = false
    var onRetry: () -> Void = {}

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
                HStack(spacing: 4) {
                    Text(message.sentAt, style: .time)
                    if failed {
                        Button("Not delivered — tap to retry", action: onRetry)
                            .font(.caption2)
                            .foregroundStyle(.red)
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            if !message.isMe { Spacer(minLength: 48) }
        }
    }
}
