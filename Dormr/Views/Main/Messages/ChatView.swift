import SwiftUI
import FirebaseCore

struct ChatView: View {
    let conversation: Conversation
    @EnvironmentObject var authVM: AuthViewModel
    @StateObject private var vm: ChatViewModel
    @State private var showOfferSheet = false
    @State private var counterForMessageId: String?

    init(conversation: Conversation) {
        self.conversation = conversation
        _vm = StateObject(wrappedValue: ChatViewModel(
            conversationId: conversation.id ?? "",
            listing: .init(
                listingId: conversation.listingId,
                sellerId: conversation.participants.last ?? "",
                price: nil
            )
        ))
    }

    var body: some View {
        VStack(spacing: 0) {
            // Listing header
            listingHeader

            Divider()

            // Messages
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(vm.messages) { message in
                            if message.isOffer {
                                OfferCardView(
                                    message: message,
                                    isMe: message.senderId == authVM.currentUID,
                                    onAccept: {
                                        guard let id = message.id else { return }
                                        Task { await vm.acceptOffer(messageId: id) }
                                    },
                                    onDecline: {
                                        guard let id = message.id else { return }
                                        Task { await vm.declineOffer(messageId: id) }
                                    },
                                    onCounter: {
                                        counterForMessageId = message.id
                                    }
                                )
                                .id(message.id)
                            } else if message.isClaim {
                                ClaimCardView(
                                    message: message,
                                    listingTitle: conversation.listingTitle
                                )
                                .id(message.id)
                            } else {
                                MessageBubble(
                                    message: message,
                                    isMe: message.senderId == authVM.currentUID
                                )
                                .id(message.id)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
                .onChange(of: vm.messages.count) { _, _ in
                    if let last = vm.messages.last?.id {
                        withAnimation { proxy.scrollTo(last, anchor: .bottom) }
                    }
                }
            }

            Divider()

            // Input bar
            HStack(spacing: 10) {
                // Offer button
                Button {
                    showOfferSheet = true
                } label: {
                    Image(systemName: "dollarsign.circle.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(Color.dormrAccent)
                }

                TextField("Message…", text: $vm.newMessageText, axis: .vertical)
                    .lineLimit(1...4)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color.dormrSecondary)
                    .clipShape(RoundedRectangle(cornerRadius: 20))

                Button {
                    Task {
                        guard let profile = authVM.profile else { return }
                        await vm.send(profile: profile)
                    }
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 32))
                        .foregroundStyle(
                            vm.newMessageText.trimmingCharacters(in: .whitespaces).isEmpty
                                ? Color.gray.opacity(0.4)
                                : Color.dormrAccent
                        )
                }
                .disabled(vm.newMessageText.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .navigationTitle(conversation.otherName(currentUserId: authVM.currentUID ?? ""))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            vm.startListening()
            Task { await vm.markRead(uid: authVM.currentUID ?? "") }
        }
        .sheet(isPresented: $showOfferSheet) {
            OfferSheetView(
                listingTitle: conversation.listingTitle,
                listingImageURL: conversation.listingImageURL,
                context: vm.offerContext(myUID: authVM.currentUID)
            ) { amount in
                Task {
                    guard let profile = authVM.profile else { return }
                    await vm.sendOffer(amount: amount, profile: profile)
                }
            }
        }
        .sheet(item: $counterForMessageId) { oldMsgId in
            OfferSheetView(
                listingTitle: conversation.listingTitle,
                listingImageURL: conversation.listingImageURL,
                context: vm.offerContext(myUID: authVM.currentUID)
            ) { amount in
                Task {
                    guard let profile = authVM.profile else { return }
                    await vm.counterOffer(messageId: oldMsgId, amount: amount, profile: profile)
                }
            }
        }
        .alert("Error", isPresented: Binding(
            get: { vm.errorMessage != nil },
            set: { if !$0 { vm.errorMessage = nil } }
        )) {
            Button("OK") { vm.errorMessage = nil }
        } message: { Text(vm.errorMessage ?? "") }
    }

    private var listingHeader: some View {
        HStack(spacing: 10) {
            AsyncImage(url: URL(string: conversation.listingImageURL ?? "")) { phase in
                switch phase {
                case .success(let img): img.resizable().scaledToFill()
                default: Color.dormrSecondary
                }
            }
            .frame(width: 40, height: 40)
            .clipShape(RoundedRectangle(cornerRadius: 6))

            Text(conversation.listingTitle)
                .font(.subheadline).fontWeight(.medium)
                .lineLimit(1)

            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.dormrSecondary.opacity(0.5))
    }
}

// Make String conform to Identifiable for the counter-offer sheet
extension String: @retroactive Identifiable {
    public var id: String { self }
}

// MARK: - Offer Card

private struct OfferCardView: View {
    let message: Message
    let isMe: Bool
    let onAccept: () -> Void
    let onDecline: () -> Void
    let onCounter: () -> Void

    private var status: Message.OfferStatus { message.offerStatus ?? .pending }
    private var isPending: Bool { status == .pending }

    var body: some View {
        VStack(spacing: 0) {
            // Card content
            VStack(spacing: 12) {
                // Header
                HStack {
                    Image(systemName: "tag.fill")
                        .foregroundStyle(statusColor)
                    Text(isMe ? "You sent an offer" : "\(message.senderName) sent an offer")
                        .font(.subheadline).fontWeight(.medium)
                        .foregroundStyle(.secondary)
                    Spacer()
                }

                // Amount
                HStack {
                    Text(message.offerAmount?.asCurrency ?? "$0.00")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .strikethrough(status == .countered, color: .secondary)
                        .foregroundStyle(status == .countered ? .secondary : .primary)
                    Spacer()
                    statusBadge
                }

                // Action buttons (only for recipient, only if pending)
                if !isMe && isPending {
                    HStack(spacing: 10) {
                        Button(action: onDecline) {
                            Text("Decline")
                                .font(.subheadline).fontWeight(.semibold)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(Color(.systemGray5))
                                .foregroundStyle(.primary)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }

                        Button(action: onCounter) {
                            Text("Counter")
                                .font(.subheadline).fontWeight(.semibold)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(Color(.systemGray5))
                                .foregroundStyle(.primary)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }

                        Button(action: onAccept) {
                            Text("Accept")
                                .font(.subheadline).fontWeight(.semibold)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(Color.dormrAccent)
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }
            }
            .padding(14)
            .background(cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(statusBorderColor, lineWidth: 1.5)
            )

            // Timestamp
            Text(message.createdAt.dateValue().relativeFormatted)
                .font(.caption2).foregroundStyle(.secondary)
                .padding(.top, 4)
        }
        .padding(.horizontal, 8)
    }

    private var statusColor: Color {
        switch status {
        case .pending:   return Color.dormrAccent
        case .accepted:  return .green
        case .declined:  return .gray
        case .countered: return .orange
        case .expired:   return .gray
        }
    }

    private var statusBorderColor: Color {
        switch status {
        case .pending:   return Color.dormrAccent.opacity(0.3)
        case .accepted:  return .green.opacity(0.4)
        case .declined:  return .gray.opacity(0.2)
        case .countered: return .orange.opacity(0.3)
        case .expired:   return .gray.opacity(0.2)
        }
    }

    private var cardBackground: Color {
        switch status {
        case .accepted:  return Color.green.opacity(0.06)
        case .declined:  return Color(.systemGray6)
        case .countered: return Color.orange.opacity(0.06)
        case .expired:   return Color(.systemGray6)
        default:         return Color.dormrSecondary
        }
    }

    @ViewBuilder
    private var statusBadge: some View {
        switch status {
        case .pending:
            if isMe {
                Text("Pending")
                    .font(.caption).fontWeight(.semibold)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Color.dormrAccent.opacity(0.15))
                    .foregroundStyle(Color.dormrAccent)
                    .clipShape(Capsule())
            }
        case .accepted:
            Text("Accepted")
                .font(.caption).fontWeight(.semibold)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Color.green.opacity(0.15))
                .foregroundStyle(.green)
                .clipShape(Capsule())
        case .declined:
            Text("Declined")
                .font(.caption).fontWeight(.semibold)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Color.gray.opacity(0.15))
                .foregroundStyle(.gray)
                .clipShape(Capsule())
        case .countered:
            Text("Countered")
                .font(.caption).fontWeight(.semibold)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Color.orange.opacity(0.15))
                .foregroundStyle(.orange)
                .clipShape(Capsule())
        case .expired:
            Text("Expired")
                .font(.caption).fontWeight(.semibold)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Color.gray.opacity(0.15))
                .foregroundStyle(.gray)
                .clipShape(Capsule())
        }
    }
}

// MARK: - Text message bubble

private struct ClaimCardView: View {
    let message: Message
    let listingTitle: String

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                HStack {
                    Image(systemName: "gift.fill")
                        .foregroundStyle(.green)
                    Text("\(message.senderName) claimed this item")
                        .font(.subheadline).fontWeight(.medium)
                        .foregroundStyle(.secondary)
                    Spacer()
                }

                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(listingTitle)
                            .font(.headline)
                        Text("Pick up within 24 hours")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("Claimed")
                        .font(.caption).fontWeight(.semibold)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Color.green.opacity(0.15))
                        .foregroundStyle(.green)
                        .clipShape(Capsule())
                }
            }
            .padding(14)
            .background(Color.green.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.green.opacity(0.3), lineWidth: 1.5)
            )

            Text(message.createdAt.dateValue().relativeFormatted)
                .font(.caption2).foregroundStyle(.secondary)
                .padding(.top, 4)
        }
        .padding(.horizontal, 8)
    }
}

private struct MessageBubble: View {
    let message: Message
    let isMe: Bool

    var body: some View {
        HStack {
            if isMe { Spacer(minLength: 60) }
            VStack(alignment: isMe ? .trailing : .leading, spacing: 2) {
                Text(message.text)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(isMe ? Color.dormrAccent : Color.dormrSecondary)
                    .foregroundStyle(isMe ? .white : .primary)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                Text(message.createdAt.dateValue().relativeFormatted)
                    .font(.caption2).foregroundStyle(.secondary)
            }
            if !isMe { Spacer(minLength: 60) }
        }
    }
}

