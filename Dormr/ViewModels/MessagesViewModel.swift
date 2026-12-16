import Foundation
import Combine
import FirebaseFirestore

@MainActor
final class ConversationsViewModel: ObservableObject {
    @Published var conversations: [Conversation] = []
    @Published var isLoading = false
    private var listener: ListenerRegistration?

    func startListening(uid: String) {
        isLoading = true
        listener = FirestoreService.shared.conversationsListener(uid: uid) { [weak self] convs in
            self?.conversations = convs
            self?.isLoading = false
        }
    }

    func stopListening() { listener?.remove() }
    deinit { listener?.remove() }
}

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var messages: [Message] = []
    @Published var newMessageText: String = ""
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var listingPrice: Double?
    @Published var listingStatus: Listing.ListingStatus?

    private var messagesListener: ListenerRegistration?
    let conversationId: String
    let listing: ChatListingInfo

    struct ChatListingInfo {
        let listingId: String
        let sellerId: String
        let price: Double?
    }

    init(conversationId: String, listing: ChatListingInfo) {
        self.conversationId = conversationId
        self.listing = listing
        self.listingPrice = listing.price
    }

    func startListening() {
        Task { await self.loadListing() }
        messagesListener = FirestoreService.shared.messagesListener(
            conversationId: conversationId
        ) { [weak self] msgs in
            self?.messages = msgs
        }
    }

    private func loadListing() async {
        guard !listing.listingId.isEmpty,
              let l = try? await FirestoreService.shared.fetchListing(id: listing.listingId)
        else { return }
        self.listingPrice = l.price
        self.listingStatus = l.status
    }

    /// Build a Depop-style offer context from the current message history.
    /// The role is inferred from whether the current user is the seller.
    func offerContext(myUID: String?) -> OfferValidator.Context {
        let role: OfferValidator.Role = (myUID != nil && myUID == listing.sellerId)
            ? .sellerCounter
            : .buyer
        let myOffers = messages.filter { $0.isOffer && $0.senderId == myUID }
        let pending = myOffers.last { $0.offerStatus == .pending }?.offerAmount
        let lastDeclined = myOffers.last { $0.offerStatus == .declined }?.offerAmount
        return OfferValidator.Context(
            listingPrice: listingPrice,
            pendingOfferAmount: pending,
            lastDeclinedAmount: lastDeclined,
            myOfferCount: myOffers.count,
            role: role
        )
    }

    func send(profile: UserProfile) async {
        let text = newMessageText.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, let uid = profile.id else { return }
        newMessageText = ""

        let msg = Message(
            id: nil,
            senderId: uid,
            senderName: profile.displayName,
            text: text,
            createdAt: .init(date: Date()),
            read: false,
            type: .text,
            offerAmount: nil,
            offerStatus: nil
        )
        do {
            try await FirestoreService.shared.sendMessage(conversationId: conversationId, message: msg)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func sendOffer(amount: Double, profile: UserProfile) async {
        guard let uid = profile.id else { return }

        let msg = Message(
            id: nil,
            senderId: uid,
            senderName: profile.displayName,
            text: "Offer: \(amount.asCurrency)",
            createdAt: .init(date: Date()),
            read: false,
            type: .offer,
            offerAmount: amount,
            offerStatus: .pending
        )
        do {
            _ = try await FirestoreService.shared.sendOfferMessage(
                conversationId: conversationId, message: msg
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func acceptOffer(messageId: String) async {
        do {
            try await FirestoreService.shared.respondToOfferMessage(
                conversationId: conversationId, messageId: messageId, newStatus: .accepted
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func declineOffer(messageId: String) async {
        do {
            try await FirestoreService.shared.respondToOfferMessage(
                conversationId: conversationId, messageId: messageId, newStatus: .declined
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func counterOffer(messageId: String, amount: Double, profile: UserProfile) async {
        // Mark old offer as countered
        do {
            try await FirestoreService.shared.respondToOfferMessage(
                conversationId: conversationId, messageId: messageId, newStatus: .countered
            )
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        // Send new offer
        await sendOffer(amount: amount, profile: profile)
    }

    func markRead(uid: String) async {
        try? await FirestoreService.shared.markConversationRead(
            conversationId: conversationId, uid: uid
        )
    }

    deinit { messagesListener?.remove() }
}
