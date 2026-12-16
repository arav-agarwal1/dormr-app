import SwiftUI
import FirebaseCore

struct ConversationsView: View {
    @EnvironmentObject var vm: ConversationsViewModel
    @EnvironmentObject var authVM: AuthViewModel
    @State private var selectedConversation: Conversation?

    var body: some View {
        NavigationStack {
            Group {
                if vm.conversations.isEmpty && !vm.isLoading {
                    ContentUnavailableView(
                        "No messages yet",
                        systemImage: "message",
                        description: Text("Start a conversation from a listing.")
                    )
                } else {
                    List(vm.conversations) { conv in
                        Button {
                            selectedConversation = conv
                        } label: {
                            ConversationRow(
                                conversation: conv,
                                currentUID: authVM.currentUID ?? ""
                            )
                        }
                        .listRowBackground(Color.dormrBG)
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Messages")
            .navigationDestination(item: $selectedConversation) { conv in
                ChatView(conversation: conv)
            }
        }
    }
}

private struct ConversationRow: View {
    let conversation: Conversation
    let currentUID: String

    var body: some View {
        HStack(spacing: 12) {
            // Other user's profile photo
            AsyncImage(url: URL(string: conversation.otherPhoto(currentUserId: currentUID) ?? "")) { phase in
                switch phase {
                case .success(let img): img.resizable().scaledToFill()
                default: Color.dormrSecondary.overlay(
                    Image(systemName: "person.fill")
                        .foregroundStyle(.quaternary)
                )
                }
            }
            .frame(width: 52, height: 52)
            .clipShape(Circle())

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(conversation.otherName(currentUserId: currentUID))
                        .fontWeight(.semibold).lineLimit(1)
                    Spacer()
                    Text(conversation.lastMessageAt.dateValue().relativeFormatted)
                        .font(.caption2).foregroundStyle(.secondary)
                }

                // Listing title
                HStack(spacing: 4) {
                    AsyncImage(url: URL(string: conversation.listingImageURL ?? "")) { phase in
                        switch phase {
                        case .success(let img): img.resizable().scaledToFill()
                        default: Color.dormrSecondary
                        }
                    }
                    .frame(width: 20, height: 20)
                    .clipShape(RoundedRectangle(cornerRadius: 3))

                    Text(conversation.listingTitle)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }

                Text(conversation.lastMessage)
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }

            let unread = conversation.unreadCount(for: currentUID)
            if unread > 0 {
                Text("\(unread)")
                    .font(.caption2).fontWeight(.bold)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Color.dormrAccent)
                    .foregroundStyle(.white)
                    .clipShape(Capsule())
            }
        }
        .contentShape(Rectangle())
    }
}
