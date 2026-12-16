import Foundation
import Combine
import UIKit
import FirebaseFirestore

@MainActor
final class ProfileViewModel: ObservableObject {
    @Published var myListings: [Listing] = []
    @Published var reviews: [Review] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var isStripeComplete = false

    private var listingsListener: ListenerRegistration?
    private var listenerUID: String?

    /// Start (or restart) a live listener for the user's listings.
    /// Reviews are fetched once because they change rarely.
    func startListening(uid: String) {
        guard listenerUID != uid else { return }
        listingsListener?.remove()
        listenerUID = uid
        isLoading = true
        listingsListener = FirestoreService.shared.myListingsListener(uid: uid) { [weak self] listings in
            guard let self else { return }
            self.myListings = listings
            self.isLoading = false
        }
        Task { await self.loadReviews(uid: uid) }
    }

    func stopListening() {
        listingsListener?.remove()
        listingsListener = nil
        listenerUID = nil
    }

    private func loadReviews(uid: String) async {
        do {
            reviews = try await FirestoreService.shared.fetchReviews(for: uid)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Legacy one-shot loader, kept for the pull-to-refresh action.
    func loadMyData(uid: String) async {
        isLoading = true
        defer { isLoading = false }
        do {
            async let listings = FirestoreService.shared.fetchMyListings(uid: uid)
            async let revs     = FirestoreService.shared.fetchReviews(for: uid)
            myListings = try await listings
            reviews    = try await revs
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    deinit { listingsListener?.remove() }

    func checkStripeStatus() async {
        do {
            isStripeComplete = try await StripeService.shared.checkConnectStatus()
        } catch { /* no-op */ }
    }

    func deleteListing(_ listing: Listing) async {
        guard let id = listing.id else { return }
        do {
            try await FirestoreService.shared.deleteListing(id)
            myListings.removeAll { $0.id == id }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func updateProfile(profile: UserProfile, newImage: UIImage?) async throws -> UserProfile {
        var updated = profile
        if let img = newImage, let uid = profile.id {
            let url = try await StorageService.shared.uploadProfilePhoto(img, uid: uid)
            updated.profilePhotoURL = url.absoluteString
        }
        try await FirestoreService.shared.updateProfile(updated)
        return updated
    }
}
