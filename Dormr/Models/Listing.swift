import Foundation
import FirebaseFirestore

struct Listing: Identifiable, Codable, Hashable {
    static func == (lhs: Listing, rhs: Listing) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
    @DocumentID var id: String?
    var sellerId: String
    var sellerName: String
    var sellerPhotoURL: String?
    var listingType: ListingType
    var title: String
    var description: String
    var price: Double?
    var floorPrice: Double?          // auto-set to 60% of price
    var category: ListingCategory?
    var imageURLs: [String]
    var pickupLocation: String
    var status: ListingStatus
    var createdAt: Timestamp
    // Free items
    var claimedBy: String?
    var claimedAt: Timestamp?
    // Happenings / experiences
    var happeningDate: Timestamp?
    var happeningLocation: String?
    // Shared QR token (used for handoff verification)
    var qrToken: String

    var formattedPrice: String {
        guard let p = price else { return "Free" }
        return p.asCurrency
    }

    var isExpired: Bool {
        guard listingType == .free, status == .claimed,
              let claimedAt = claimedAt else { return false }
        let expiry = claimedAt.dateValue().addingTimeInterval(Double(Constants.freeItemExpirationHours) * 3600)
        return Date() > expiry
    }

    enum ListingType: String, Codable, CaseIterable {
        case marketplace = "marketplace"
        case free        = "free"
        case experience  = "experience"

        var tabLabel: String {
            switch self {
            case .marketplace: return "Marketplace"
            case .free:        return "Free Items"
            case .experience:  return "Happenings"
            }
        }
    }

    enum ListingStatus: String, Codable {
        case active   = "active"
        case reserved = "reserved"   // payment initiated, awaiting escrow confirmation
        case claimed  = "claimed"    // free item claimed
        case sold     = "sold"
        case archived = "archived"
        case deleted  = "deleted"
    }

    enum ListingCategory: String, Codable, CaseIterable {
        case textbooks     = "Textbooks"
        case electronics   = "Electronics"
        case clothing      = "Clothing"
        case dormEssentials = "Dorm Essentials"
        case furniture     = "Furniture"
        case tickets       = "Tickets"
        case other         = "Other"
    }
}
