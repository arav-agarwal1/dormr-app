import Foundation
import FirebaseFirestore

struct Offer: Identifiable, Codable {
    @DocumentID var id: String?
    var listingId: String
    var buyerId: String
    var buyerName: String
    var sellerId: String
    var amount: Double
    var status: OfferStatus
    var createdAt: Timestamp
    var respondedAt: Timestamp?

    enum OfferStatus: String, Codable {
        case pending  = "pending"
        case accepted = "accepted"
        case rejected = "rejected"
        case expired  = "expired"
        case withdrawn = "withdrawn"
    }
}
