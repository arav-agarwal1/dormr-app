import Foundation
import Combine
import FirebaseFunctions
import FirebaseFirestore

@MainActor
final class ListingDetailViewModel: ObservableObject {
    @Published var listing: Listing
    @Published var seller: UserProfile?
    @Published var transaction: Transaction?
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var successMessage: String?
    @Published var paymentIntentResult: StripeService.PaymentIntentResult?
    /// QR payload the seller shows at pickup (fetched from the server, seller only).
    @Published var pickupQRPayload: String?

    private var transactionListener: ListenerRegistration?

    init(listing: Listing) {
        self.listing = listing
    }

    func load(currentUID: String) async {
        isLoading = true
        defer { isLoading = false }
        do {
            async let sellerLoad = FirestoreService.shared.fetchProfile(uid: listing.sellerId)
            async let txLoad = FirestoreService.shared.fetchActiveTransactionForListing(
                listing.id ?? "", uid: currentUID)
            seller = try await sellerLoad
            if let tx = try await txLoad, let txId = tx.id {
                transaction = tx
                startTransactionListener(id: txId)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Buy now / Pay

    func initiatePurchase(offerId: String? = nil) async {
        guard let listingId = listing.id else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let result = try await StripeService.shared.createPaymentIntent(
                listingId: listingId,
                offerId: offerId
            )
            paymentIntentResult = result
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func onPaymentComplete(transactionId: String) async {
        do {
            try await StripeService.shared.markPaymentEscrowed(transactionId: transactionId)
            transaction = try await FirestoreService.shared.fetchTransaction(id: transactionId)
            startTransactionListener(id: transactionId)
            successMessage = "Payment held in escrow. Meet up with the seller and scan their QR code."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Seller: fetch the pickup code from the server and build the QR payload.
    func loadPickupQR() async {
        guard let txId = transaction?.id else { return }
        do {
            let code = try await StripeService.shared.getPickupCode(transactionId: txId)
            pickupQRPayload = StripeService.pickupQRPayload(transactionId: txId, pickupCode: code)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Buyer: called with the scanned contents of the seller's QR code.
    func captureViaQR(scannedPayload: String) async {
        guard let parsed = StripeService.parsePickupQR(scannedPayload),
              parsed.transactionId == transaction?.id else {
            errorMessage = "That isn't the pickup code for this purchase."
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            try await StripeService.shared.capturePayment(
                transactionId: parsed.transactionId, pickupCode: parsed.pickupCode)
            successMessage = "Payment released! Transaction complete."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func startTransactionListener(id: String) {
        transactionListener = FirestoreService.shared.transactionListener(id: id) { [weak self] tx in
            self?.transaction = tx
        }
    }

    deinit { transactionListener?.remove() }
}
