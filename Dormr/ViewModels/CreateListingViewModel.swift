import Foundation
import Combine
import UIKit
import FirebaseFirestore

@MainActor
final class CreateListingViewModel: ObservableObject {
    @Published var title: String = ""
    @Published var description: String = ""
    @Published var price: String = ""
    @Published var category: Listing.ListingCategory = .other
    @Published var selectedImages: [UIImage] = []
    @Published var happeningDate: Date = Date().addingTimeInterval(3600)
    @Published var happeningLocation: String = ""
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var didPost = false

    var listingType: Listing.ListingType = .marketplace

    var canPost: Bool {
        !title.trimmingCharacters(in: .whitespaces).isEmpty &&
        !description.trimmingCharacters(in: .whitespaces).isEmpty &&
        (listingType != .marketplace || priceDouble != nil) &&
        (listingType != .experience || !happeningLocation.isEmpty) &&
        !selectedImages.isEmpty
    }

    var priceDouble: Double? {
        guard listingType == .marketplace else { return nil }
        return Double(price.replacingOccurrences(of: "$", with: "")
                           .trimmingCharacters(in: .whitespaces))
    }

    func post(profile: UserProfile) async {
        guard canPost, let uid = profile.id else {
            errorMessage = "Session error. Please sign out and back in."
            return
        }
        isLoading = true
        defer { isLoading = false }

        do {
            // Step 1 — pre-generate the document reference so Storage can use
            // the listing ID before the Firestore document exists.
            // This also avoids the two-step create-then-update that previously
            // hit PERMISSION_DENIED because imageURLs was empty on first write.
            let ref = Firestore.firestore()
                .collection(Constants.Collections.listings).document()
            let listingId = ref.documentID

            // Step 2 — upload all images first
            var imageURLs: [String] = []
            for (i, img) in selectedImages.enumerated() {
                let url = try await StorageService.shared.uploadListingImage(
                    img, listingId: listingId, index: i)
                imageURLs.append(url.absoluteString)
            }

            // Step 3 — write the listing document in a single operation with
            // imageURLs already populated (satisfies the Firestore security rule)
            let priceVal = priceDouble
            let listing = Listing(
                id: nil,
                sellerId: uid,
                sellerName: profile.displayName,
                sellerPhotoURL: profile.profilePhotoURL,
                listingType: listingType,
                title: title.trimmingCharacters(in: .whitespaces),
                description: description.trimmingCharacters(in: .whitespaces),
                price: priceVal,
                floorPrice: priceVal.map { $0 * Constants.minimumOfferPercent },
                category: listingType == .marketplace ? category : nil,
                imageURLs: imageURLs,
                pickupLocation: profile.pickupDisplayString,
                status: .active,
                createdAt: .init(date: Date()),
                claimedBy: nil,
                claimedAt: nil,
                happeningDate: listingType == .experience ? .init(date: happeningDate) : nil,
                happeningLocation: listingType == .experience ? happeningLocation : nil,
                qrToken: UUID().uuidString
            )
            let data = try Firestore.Encoder().encode(listing)
            try await ref.setData(data)

            didPost = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
