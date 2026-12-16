import Foundation
import FirebaseFirestore
import FirebaseAuth

final class FirestoreService {
    static let shared = FirestoreService()
    private let db = Firestore.firestore()
    private init() {}

    // MARK: - Profiles

    func createProfile(_ profile: UserProfile) async throws {
        guard let uid = profile.id else {
            throw NSError(domain: "Dormr", code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "Cannot create profile: missing uid."])
        }
        try await db.collection(Constants.Collections.profiles).document(uid).setData(from: profile)
    }

    func fetchProfile(uid: String) async throws -> UserProfile? {
        let doc = try await db.collection(Constants.Collections.profiles).document(uid).getDocument()
        guard doc.exists else { return nil }
        var profile = try doc.data(as: UserProfile.self)
        if profile.id == nil { profile.id = doc.documentID }
        fillPrivateFields(&profile, uid: doc.documentID)
        removeLegacyPrivateFields(doc)
        return profile
    }

    /// email is not stored on the public profile; for the signed-in user's
    /// own profile, take it from Firebase Auth.
    private func fillPrivateFields(_ profile: inout UserProfile, uid: String) {
        if let user = Auth.auth().currentUser, user.uid == uid {
            profile.email = user.email ?? ""
        }
    }

    /// Older app versions stored email and fcmToken on the public profile
    /// document, where every user could read them. Remove them from the
    /// owner's document (rules allow the owner to delete, but not set, them).
    private func removeLegacyPrivateFields(_ doc: DocumentSnapshot) {
        guard Auth.auth().currentUser?.uid == doc.documentID,
              let data = doc.data() else { return }
        let legacy = ["email", "fcmToken"].filter { data[$0] != nil }
        guard !legacy.isEmpty else { return }
        var update: [String: Any] = [:]
        legacy.forEach { update[$0] = FieldValue.delete() }
        doc.reference.updateData(update)
    }

    func updateProfile(_ profile: UserProfile) async throws {
        guard let uid = profile.id else {
            throw NSError(domain: "Dormr", code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "Cannot update profile: missing uid."])
        }
        try await db.collection(Constants.Collections.profiles).document(uid).setData(from: profile, merge: true)
    }

    /// The FCM token is private: it is stored in profiles/{uid}/private/account,
    /// readable only by the owner and the server.
    func updateFCMToken(_ token: String, uid: String) async throws {
        try await db.collection(Constants.Collections.profiles).document(uid)
            .collection(Constants.Collections.profilePrivate).document("account")
            .setData(["fcmToken": token], merge: true)
    }

    func profileListener(uid: String, onChange: @escaping (UserProfile?) -> Void) -> ListenerRegistration {
        db.collection(Constants.Collections.profiles).document(uid)
            .addSnapshotListener { snapshot, _ in
                guard let snapshot else { onChange(nil); return }
                guard var profile = try? snapshot.data(as: UserProfile.self) else {
                    onChange(nil); return
                }
                if profile.id == nil { profile.id = snapshot.documentID }
                self.fillPrivateFields(&profile, uid: snapshot.documentID)
                onChange(profile)
            }
    }

    // MARK: - Listings

    func createListing(_ listing: Listing) async throws -> String {
        let ref = db.collection(Constants.Collections.listings).document()
        let data = try Firestore.Encoder().encode(listing)
        try await ref.setData(data)
        return ref.documentID
    }

    func fetchListings(type: Listing.ListingType, status: Listing.ListingStatus = .active,
                       limit: Int = 50) async throws -> [Listing] {
        let snap = try await db.collection(Constants.Collections.listings)
            .whereField("listingType", isEqualTo: type.rawValue)
            .whereField("status", isEqualTo: status.rawValue)
            .order(by: "createdAt", descending: true)
            .limit(to: limit)
            .getDocuments()
        return snap.documents.compactMap { try? $0.data(as: Listing.self) }
    }

    func fetchListing(id: String) async throws -> Listing? {
        let doc = try await db.collection(Constants.Collections.listings).document(id).getDocument()
        return try doc.data(as: Listing.self)
    }

    func fetchMyListings(uid: String) async throws -> [Listing] {
        let snap = try await db.collection(Constants.Collections.listings)
            .whereField("sellerId", isEqualTo: uid)
            .order(by: "createdAt", descending: true)
            .getDocuments()
        return snap.documents.compactMap { doc -> Listing? in
            var l = try? doc.data(as: Listing.self)
            if l?.id == nil { l?.id = doc.documentID }
            return l
        }
    }

    /// Live listener for a user's own listings (all types and statuses).
    /// Drives the Profile tab so newly created listings appear without a refresh.
    func myListingsListener(uid: String,
                            onChange: @escaping ([Listing]) -> Void) -> ListenerRegistration {
        db.collection(Constants.Collections.listings)
            .whereField("sellerId", isEqualTo: uid)
            .order(by: "createdAt", descending: true)
            .addSnapshotListener { snap, _ in
                let listings = snap?.documents.compactMap { doc -> Listing? in
                    var l = try? doc.data(as: Listing.self)
                    if l?.id == nil { l?.id = doc.documentID }
                    return l
                } ?? []
                onChange(listings)
            }
    }

    func updateListingStatus(_ id: String, status: Listing.ListingStatus) async throws {
        try await db.collection(Constants.Collections.listings).document(id)
            .updateData(["status": status.rawValue])
    }

    func claimFreeItem(listingId: String, buyerId: String) async throws {
        let ref = db.collection(Constants.Collections.listings).document(listingId)
        _ = try await db.runTransaction { transaction, errorPointer in
            let doc: DocumentSnapshot
            do { doc = try transaction.getDocument(ref) }
            catch let err { errorPointer?.pointee = err as NSError; return nil }
            guard let data = doc.data(),
                  data["status"] as? String == "active",
                  data["listingType"] as? String == "free"
            else {
                errorPointer?.pointee = NSError(
                    domain: "Dormr", code: 409,
                    userInfo: [NSLocalizedDescriptionKey: "Item already claimed"])
                return nil
            }
            transaction.updateData([
                "status": "claimed",
                "claimedBy": buyerId,
                // Must be the server time: firestore.rules checks claimedAt == request.time.
                "claimedAt": FieldValue.serverTimestamp(),
            ], forDocument: ref)
            return nil
        }
    }

    func deleteListing(_ id: String) async throws {
        try await db.collection(Constants.Collections.listings).document(id)
            .updateData(["status": Listing.ListingStatus.deleted.rawValue])
    }

    func listingsListener(type: Listing.ListingType,
                          onChange: @escaping ([Listing]) -> Void) -> ListenerRegistration {
        db.collection(Constants.Collections.listings)
            .whereField("listingType", isEqualTo: type.rawValue)
            .whereField("status", isEqualTo: Listing.ListingStatus.active.rawValue)
            .order(by: "createdAt", descending: true)
            .addSnapshotListener { snap, _ in
                let listings = snap?.documents.compactMap { doc -> Listing? in
                    var l = try? doc.data(as: Listing.self)
                    if l?.id == nil { l?.id = doc.documentID }
                    return l
                } ?? []
                onChange(listings)
            }
    }

    // MARK: - Offers (legacy — kept for old data compatibility)

    func createOffer(_ offer: Offer) async throws -> String {
        let ref = db.collection(Constants.Collections.offers).document()
        try await ref.setData(from: offer)
        return ref.documentID
    }

    func fetchOffersForListing(_ listingId: String) async throws -> [Offer] {
        let snap = try await db.collection(Constants.Collections.offers)
            .whereField("listingId", isEqualTo: listingId)
            .whereField("status", isEqualTo: Offer.OfferStatus.pending.rawValue)
            .order(by: "createdAt", descending: true)
            .getDocuments()
        return snap.documents.compactMap { try? $0.data(as: Offer.self) }
    }

    func updateOfferStatus(_ id: String, status: Offer.OfferStatus) async throws {
        try await db.collection(Constants.Collections.offers).document(id)
            .updateData(["status": status.rawValue, "respondedAt": Timestamp(date: Date())])
    }

    // MARK: - Transactions

    func fetchTransaction(id: String) async throws -> Transaction? {
        let doc = try await db.collection(Constants.Collections.transactions).document(id).getDocument()
        return try doc.data(as: Transaction.self)
    }

    /// The caller's open transaction on a listing, as buyer or seller.
    /// Queries are scoped to the caller's uid because rules only let buyers
    /// and sellers read their own transactions.
    func fetchActiveTransactionForListing(_ listingId: String, uid: String) async throws -> Transaction? {
        guard !listingId.isEmpty, !uid.isEmpty else { return nil }
        let col = db.collection(Constants.Collections.transactions)
        let asBuyer = try await col
            .whereField("listingId", isEqualTo: listingId)
            .whereField("buyerId", isEqualTo: uid)
            .getDocuments()
        let asSeller = try await col
            .whereField("listingId", isEqualTo: listingId)
            .whereField("sellerId", isEqualTo: uid)
            .getDocuments()
        let open: Set<Transaction.TransactionStatus> = [.pendingPayment, .escrow, .capturing]
        return (asBuyer.documents + asSeller.documents)
            .compactMap { try? $0.data(as: Transaction.self) }
            .first { open.contains($0.status) }
    }

    func fetchMyTransactions(uid: String) async throws -> [Transaction] {
        let asB = try await db.collection(Constants.Collections.transactions)
            .whereField("buyerId", isEqualTo: uid).getDocuments()
        let asS = try await db.collection(Constants.Collections.transactions)
            .whereField("sellerId", isEqualTo: uid).getDocuments()
        let all = (asB.documents + asS.documents).compactMap { try? $0.data(as: Transaction.self) }
        return all.sorted { $0.createdAt.dateValue() > $1.createdAt.dateValue() }
    }

    func transactionListener(id: String,
                             onChange: @escaping (Transaction?) -> Void) -> ListenerRegistration {
        db.collection(Constants.Collections.transactions).document(id)
            .addSnapshotListener { snap, _ in
                let tx = try? snap?.data(as: Transaction.self)
                onChange(tx)
            }
    }

    // MARK: - Conversations & Messages

    func fetchOrCreateConversation(listingId: String, buyerId: String,
                                   sellerId: String, listing: Listing,
                                   buyerProfile: UserProfile,
                                   sellerProfile: UserProfile?) async throws -> String {
        let snap = try await db.collection(Constants.Collections.conversations)
            .whereField("listingId", isEqualTo: listingId)
            .whereField("participants", arrayContains: buyerId)
            .getDocuments()

        if let existing = snap.documents.first(where: {
            ($0.data()["participants"] as? [String])?.contains(sellerId) == true
        }) {
            return existing.documentID
        }

        var names: [String: String] = [buyerId: buyerProfile.displayName]
        var photos: [String: String] = [:]
        if let url = buyerProfile.profilePhotoURL { photos[buyerId] = url }
        if let sp = sellerProfile {
            names[sellerId] = sp.displayName
            if let url = sp.profilePhotoURL { photos[sellerId] = url }
        } else {
            names[sellerId] = listing.sellerName
            if let url = listing.sellerPhotoURL { photos[sellerId] = url }
        }

        let conv = Conversation(
            id: nil,
            participants: [buyerId, sellerId],
            listingId: listingId,
            listingTitle: listing.title,
            listingImageURL: listing.imageURLs.first,
            lastMessage: "",
            lastMessageAt: Timestamp(date: Date()),
            unreadCounts: [buyerId: 0, sellerId: 0],
            participantNames: names,
            participantPhotos: photos,
            activeOfferId: nil
        )
        let ref = db.collection(Constants.Collections.conversations).document()
        try await ref.setData(from: conv)
        return ref.documentID
    }

    func conversationsListener(uid: String,
                               onChange: @escaping ([Conversation]) -> Void) -> ListenerRegistration {
        db.collection(Constants.Collections.conversations)
            .whereField("participants", arrayContains: uid)
            .order(by: "lastMessageAt", descending: true)
            .addSnapshotListener { snap, _ in
                let convs = snap?.documents.compactMap { doc -> Conversation? in
                    var c = try? doc.data(as: Conversation.self)
                    if c?.id == nil { c?.id = doc.documentID }
                    return c
                } ?? []
                onChange(convs)
            }
    }

    func messagesListener(conversationId: String,
                          onChange: @escaping ([Message]) -> Void) -> ListenerRegistration {
        db.collection(Constants.Collections.conversations)
            .document(conversationId)
            .collection(Constants.Collections.messages)
            .order(by: "createdAt")
            .addSnapshotListener { snap, _ in
                let msgs = snap?.documents.compactMap { doc -> Message? in
                    var m = try? doc.data(as: Message.self)
                    if m?.id == nil { m?.id = doc.documentID }
                    return m
                } ?? []
                onChange(msgs)
            }
    }

    func sendMessage(conversationId: String, message: Message) async throws {
        let msgRef = db.collection(Constants.Collections.conversations)
            .document(conversationId)
            .collection(Constants.Collections.messages)
            .document()
        try await msgRef.setData(from: message)

        let convSnap = try await db.collection(Constants.Collections.conversations)
            .document(conversationId).getDocument()
        let participants = convSnap.data()?["participants"] as? [String] ?? []
        let recipientId = participants.first { $0 != message.senderId } ?? ""

        let previewText: String
        if message.isOffer {
            previewText = "Offer: \(message.offerAmount?.asCurrency ?? "")"
        } else if message.isClaim {
            previewText = "\(message.senderName) claimed this item"
        } else {
            previewText = message.text
        }

        var update: [String: Any] = [
            "lastMessage": previewText,
            "lastMessageAt": message.createdAt,
        ]
        if !recipientId.isEmpty {
            update["unreadCounts.\(recipientId)"] = FieldValue.increment(Int64(1))
        }
        try await db.collection(Constants.Collections.conversations).document(conversationId)
            .updateData(update)
    }

    /// Send an offer message and track it as the active offer on the conversation.
    /// Auto-expires the previous pending offer in the same conversation.
    func sendOfferMessage(conversationId: String, message: Message) async throws -> String {
        let convRef = db.collection(Constants.Collections.conversations).document(conversationId)
        let msgsCol = convRef.collection(Constants.Collections.messages)

        // Expire previous active offer
        let convSnap = try await convRef.getDocument()
        if let oldId = convSnap.data()?["activeOfferId"] as? String {
            try await msgsCol.document(oldId).updateData(["offerStatus": Message.OfferStatus.expired.rawValue])
        }

        // Write new offer message
        let msgRef = msgsCol.document()
        try await msgRef.setData(from: message)

        let participants = convSnap.data()?["participants"] as? [String] ?? []
        let recipientId = participants.first { $0 != message.senderId } ?? ""

        var update: [String: Any] = [
            "lastMessage": "Offer: \(message.offerAmount?.asCurrency ?? "")",
            "lastMessageAt": message.createdAt,
            "activeOfferId": msgRef.documentID,
        ]
        if !recipientId.isEmpty {
            update["unreadCounts.\(recipientId)"] = FieldValue.increment(Int64(1))
        }
        try await convRef.updateData(update)
        return msgRef.documentID
    }

    /// Respond to an offer message (accept / decline / counter).
    func respondToOfferMessage(conversationId: String, messageId: String,
                               newStatus: Message.OfferStatus) async throws {
        let msgRef = db.collection(Constants.Collections.conversations)
            .document(conversationId)
            .collection(Constants.Collections.messages)
            .document(messageId)
        try await msgRef.updateData(["offerStatus": newStatus.rawValue])

        // If accepted or declined, clear active offer on conversation
        if newStatus == .accepted || newStatus == .declined {
            try await db.collection(Constants.Collections.conversations)
                .document(conversationId)
                .updateData(["activeOfferId": FieldValue.delete()])
        }
    }

    func markConversationRead(conversationId: String, uid: String) async throws {
        try await db.collection(Constants.Collections.conversations).document(conversationId)
            .updateData(["unreadCounts.\(uid)": 0])
    }

    func fetchConversation(id: String) async throws -> Conversation? {
        let doc = try await db.collection(Constants.Collections.conversations).document(id).getDocument()
        guard doc.exists else { return nil }
        var conv = try doc.data(as: Conversation.self)
        if conv.id == nil { conv.id = doc.documentID }
        return conv
    }

    // MARK: - Happenings notify

    func subscribeToHappening(listingId: String, uid: String, fcmToken: String) async throws {
        try await db.collection(Constants.Collections.happeningsNotify)
            .document(listingId)
            .collection("subscribers")
            .document(uid)
            .setData([
                "userId": uid,
                "fcmToken": fcmToken,
                "subscribedAt": Timestamp(date: Date()),
            ])
    }

    func unsubscribeFromHappening(listingId: String, uid: String) async throws {
        try await db.collection(Constants.Collections.happeningsNotify)
            .document(listingId)
            .collection("subscribers")
            .document(uid)
            .delete()
    }

    func isSubscribedToHappening(listingId: String, uid: String) async -> Bool {
        let doc = try? await db.collection(Constants.Collections.happeningsNotify)
            .document(listingId).collection("subscribers").document(uid).getDocument()
        return doc?.exists ?? false
    }

    // MARK: - Reviews

    /// Reviews use the id "{transactionId}_{reviewerId}" (required by
    /// firestore.rules) so each party can review a completed sale once.
    /// The reviewee's rating and reviewCount are recomputed server-side by
    /// the onReviewCreated Cloud Function.
    func createReview(_ review: Review) async throws {
        let ref = db.collection(Constants.Collections.reviews)
            .document("\(review.transactionId)_\(review.reviewerId)")
        try await ref.setData(from: review)
    }

    func fetchReviews(for uid: String) async throws -> [Review] {
        let snap = try await db.collection(Constants.Collections.reviews)
            .whereField("revieweeId", isEqualTo: uid)
            .order(by: "createdAt", descending: true)
            .getDocuments()
        return snap.documents.compactMap { try? $0.data(as: Review.self) }
    }

    // MARK: - Notifications

    func notificationsListener(uid: String,
                               onChange: @escaping ([NotificationLog]) -> Void) -> ListenerRegistration {
        db.collection(Constants.Collections.notificationsLog)
            .whereField("userId", isEqualTo: uid)
            .order(by: "createdAt", descending: true)
            .limit(to: 50)
            .addSnapshotListener { snap, _ in
                let notifs = snap?.documents.compactMap { try? $0.data(as: NotificationLog.self) } ?? []
                onChange(notifs)
            }
    }

    func markNotificationRead(_ id: String) async throws {
        try await db.collection(Constants.Collections.notificationsLog).document(id)
            .updateData(["read": true])
    }
}
