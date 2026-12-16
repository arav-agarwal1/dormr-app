import Foundation
import FirebaseFirestore

struct Conversation: Identifiable, Codable, Hashable {
    static func == (lhs: Conversation, rhs: Conversation) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
    @DocumentID var id: String?
    var participants: [String]           // [buyerId, sellerId]
    var listingId: String
    var listingTitle: String
    var listingImageURL: String?
    var lastMessage: String
    var lastMessageAt: Timestamp
    var unreadCounts: [String: Int]      // userId -> count
    // Participant metadata for inbox display
    var participantNames: [String: String]   // userId -> displayName
    var participantPhotos: [String: String]  // userId -> profilePhotoURL
    // Active offer tracking — only one pending offer per conversation
    var activeOfferId: String?

    // Resilient decoder so old conversations without the new fields still decode.
    enum CodingKeys: String, CodingKey {
        case participants, listingId, listingTitle, listingImageURL
        case lastMessage, lastMessageAt, unreadCounts
        case participantNames, participantPhotos, activeOfferId
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        participants      = (try? c.decode([String].self, forKey: .participants)) ?? []
        listingId         = (try? c.decode(String.self, forKey: .listingId)) ?? ""
        listingTitle      = (try? c.decode(String.self, forKey: .listingTitle)) ?? ""
        listingImageURL   = try? c.decode(String.self, forKey: .listingImageURL)
        lastMessage       = (try? c.decode(String.self, forKey: .lastMessage)) ?? ""
        lastMessageAt     = (try? c.decode(Timestamp.self, forKey: .lastMessageAt)) ?? Timestamp(date: Date())
        unreadCounts      = (try? c.decode([String: Int].self, forKey: .unreadCounts)) ?? [:]
        participantNames  = (try? c.decode([String: String].self, forKey: .participantNames)) ?? [:]
        participantPhotos = (try? c.decode([String: String].self, forKey: .participantPhotos)) ?? [:]
        activeOfferId     = try? c.decode(String.self, forKey: .activeOfferId)
    }

    init(id: String?, participants: [String], listingId: String, listingTitle: String,
         listingImageURL: String?, lastMessage: String, lastMessageAt: Timestamp,
         unreadCounts: [String: Int], participantNames: [String: String],
         participantPhotos: [String: String], activeOfferId: String?) {
        self.id = id
        self.participants = participants
        self.listingId = listingId
        self.listingTitle = listingTitle
        self.listingImageURL = listingImageURL
        self.lastMessage = lastMessage
        self.lastMessageAt = lastMessageAt
        self.unreadCounts = unreadCounts
        self.participantNames = participantNames
        self.participantPhotos = participantPhotos
        self.activeOfferId = activeOfferId
    }

    func unreadCount(for userId: String) -> Int {
        unreadCounts[userId] ?? 0
    }

    func otherParticipant(currentUserId: String) -> String {
        participants.first { $0 != currentUserId } ?? ""
    }

    func otherName(currentUserId: String) -> String {
        let other = otherParticipant(currentUserId: currentUserId)
        return participantNames[other] ?? "User"
    }

    func otherPhoto(currentUserId: String) -> String? {
        let other = otherParticipant(currentUserId: currentUserId)
        return participantPhotos[other]
    }
}

struct Message: Identifiable, Codable {
    @DocumentID var id: String?
    var senderId: String
    var senderName: String
    var text: String
    var createdAt: Timestamp
    var read: Bool
    // Offer fields (nil for regular text messages)
    var type: MessageType?
    var offerAmount: Double?
    var offerStatus: OfferStatus?

    var isOffer: Bool { type == .offer }
    var isClaim: Bool { type == .claim }

    enum MessageType: String, Codable {
        case text  = "text"
        case offer = "offer"
        case claim = "claim"
    }

    enum OfferStatus: String, Codable {
        case pending   = "pending"
        case accepted  = "accepted"
        case declined  = "declined"
        case countered = "countered"
        case expired   = "expired"
    }
}
