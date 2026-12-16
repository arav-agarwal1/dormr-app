import Foundation
import FirebaseFirestore

struct UserProfile: Identifiable, Codable {
    @DocumentID var id: String?
    var displayName: String
    /// The signed-in user's own email, filled from Firebase Auth. It is not
    /// stored on the public profile document (other users must not see it).
    var email: String
    var profilePhotoURL: String?
    var pickupLocationType: PickupLocationType
    var pickupLocationValue: String
    /// Server-owned (set by the checkConnectStatus Cloud Function).
    var stripeOnboardingComplete: Bool
    var onboardingComplete: Bool
    /// Server-owned (recomputed by the onReviewCreated Cloud Function).
    var rating: Double
    var reviewCount: Int
    var createdAt: Timestamp

    // The FCM token and Stripe Connect account id are private and live in
    // profiles/{uid}/private/account, which only the owner (and the server)
    // can read.

    // Resilient decoder: every non-optional field has a safe default so that
    // documents created by older app versions (or partially-written docs) never
    // throw "data couldn't be read because it is missing".
    enum CodingKeys: String, CodingKey {
        // 'id' is intentionally omitted — @DocumentID reads the document path,
        // not a stored field. Including it in CodingKeys blocks Firestore's
        // automatic @DocumentID injection so we always get id == nil.
        case displayName, email, profilePhotoURL
        case pickupLocationType, pickupLocationValue
        case stripeOnboardingComplete
        case onboardingComplete, rating, reviewCount, createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        displayName             = (try? c.decode(String.self,   forKey: .displayName))             ?? ""
        email                   = ""
        profilePhotoURL         = try? c.decode(String.self,    forKey: .profilePhotoURL)
        let typeRaw             = (try? c.decode(String.self,   forKey: .pickupLocationType))      ?? "dorm"
        pickupLocationType      = PickupLocationType(rawValue: typeRaw) ?? .dorm
        pickupLocationValue     = (try? c.decode(String.self,   forKey: .pickupLocationValue))     ?? ""
        stripeOnboardingComplete = (try? c.decode(Bool.self,    forKey: .stripeOnboardingComplete)) ?? false
        onboardingComplete      = (try? c.decode(Bool.self,     forKey: .onboardingComplete))      ?? false
        rating                  = (try? c.decode(Double.self,   forKey: .rating))                  ?? 0
        reviewCount             = (try? c.decode(Int.self,      forKey: .reviewCount))             ?? 0
        createdAt               = (try? c.decode(Timestamp.self, forKey: .createdAt))              ?? Timestamp(date: Date())
    }

    /// Encodes only the fields a client may write. email is private and
    /// rating / reviewCount / stripeOnboardingComplete are server-owned, so
    /// they are never sent (firestore.rules rejects writes that change them).
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(displayName, forKey: .displayName)
        try c.encodeIfPresent(profilePhotoURL, forKey: .profilePhotoURL)
        try c.encode(pickupLocationType, forKey: .pickupLocationType)
        try c.encode(pickupLocationValue, forKey: .pickupLocationValue)
        try c.encode(onboardingComplete, forKey: .onboardingComplete)
        try c.encode(createdAt, forKey: .createdAt)
    }

    // Keep memberwise init available for UserProfile.empty() and internal construction.
    init(id: String?, displayName: String, email: String, profilePhotoURL: String?,
         pickupLocationType: PickupLocationType, pickupLocationValue: String,
         stripeOnboardingComplete: Bool, onboardingComplete: Bool, rating: Double,
         reviewCount: Int, createdAt: Timestamp) {
        self.id                     = id
        self.displayName            = displayName
        self.email                  = email
        self.profilePhotoURL        = profilePhotoURL
        self.pickupLocationType     = pickupLocationType
        self.pickupLocationValue    = pickupLocationValue
        self.stripeOnboardingComplete = stripeOnboardingComplete
        self.onboardingComplete     = onboardingComplete
        self.rating                 = rating
        self.reviewCount            = reviewCount
        self.createdAt              = createdAt
    }

    // Computed
    var pickupDisplayString: String {
        switch pickupLocationType {
        case .dorm:       return "Dorm: \(pickupLocationValue)"
        case .apartment:  return "Apt: \(pickupLocationValue)"
        case .commuter:   return "Campus: \(pickupLocationValue)"
        }
    }

    enum PickupLocationType: String, Codable, CaseIterable {
        case dorm       = "dorm"
        case apartment  = "apartment"
        case commuter   = "commuter"

        var label: String {
            switch self {
            case .dorm:      return "Dorm Room"
            case .apartment: return "Apartment (near campus)"
            case .commuter:  return "Campus Building"
            }
        }

        var placeholder: String {
            switch self {
            case .dorm:      return "Select your dorm"
            case .apartment: return "Enter your address"
            case .commuter:  return "Select a building"
            }
        }
    }

    static func empty(uid: String, email: String) -> UserProfile {
        UserProfile(
            id: uid,
            displayName: "",
            email: email,
            profilePhotoURL: nil,
            pickupLocationType: .dorm,
            pickupLocationValue: "",
            stripeOnboardingComplete: false,
            onboardingComplete: false,
            rating: 0,
            reviewCount: 0,
            createdAt: Timestamp(date: Date())
        )
    }
}
