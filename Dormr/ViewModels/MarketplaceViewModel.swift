import Foundation
import Combine
import FirebaseFirestore

@MainActor
final class MarketplaceViewModel: ObservableObject {
    @Published var listings: [Listing] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    private var listener: ListenerRegistration?

    func startListening() {
        isLoading = true
        listener = FirestoreService.shared.listingsListener(type: .marketplace) { [weak self] listings in
            self?.listings = listings
            self?.isLoading = false
        }
    }

    func stopListening() { listener?.remove() }

    deinit { listener?.remove() }
}

@MainActor
final class FreeItemsViewModel: ObservableObject {
    @Published var listings: [Listing] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    private var listener: ListenerRegistration?

    func startListening() {
        isLoading = true
        listener = FirestoreService.shared.listingsListener(type: .free) { [weak self] listings in
            self?.listings = listings
            self?.isLoading = false
        }
    }

    func claimItem(_ listing: Listing, uid: String) async {
        guard let id = listing.id else { return }
        do {
            try await FirestoreService.shared.claimFreeItem(listingId: id, buyerId: uid)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func stopListening() { listener?.remove() }
    deinit { listener?.remove() }
}

@MainActor
final class HappeningsViewModel: ObservableObject {
    @Published var listings: [Listing] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    private var listener: ListenerRegistration?

    func startListening() {
        isLoading = true
        listener = FirestoreService.shared.listingsListener(type: .experience) { [weak self] listings in
            self?.listings = listings.sorted {
                ($0.happeningDate?.dateValue() ?? .distantFuture) <
                ($1.happeningDate?.dateValue() ?? .distantFuture)
            }
            self?.isLoading = false
        }
    }

    func stopListening() { listener?.remove() }
    deinit { listener?.remove() }
}
