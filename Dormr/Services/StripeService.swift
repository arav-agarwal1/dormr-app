import Foundation
import Combine
import FirebaseFunctions

/// Thin wrapper around our Cloud Functions for Stripe operations.
/// All calls go through Firebase Functions — the Stripe secret key never touches the client.
@MainActor
final class StripeService: ObservableObject {
    static let shared = StripeService()
    private let functions = Functions.functions()
    private init() {}

    // MARK: - Connect

    /// Idempotent: returns the existing account id if the user already has one.
    /// The server uses the verified email from the ID token and stores the
    /// account id privately; the client never writes it.
    func createConnectAccount() async throws -> String {
        let result = try await functions.httpsCallable(Constants.Functions.createConnectAccount)
            .call()
        guard let data = result.data as? [String: Any],
              let accountId = data["accountId"] as? String else {
            throw StripeError.invalidResponse
        }
        return accountId
    }

    func getOnboardingLink() async throws -> URL {
        let result = try await functions.httpsCallable(Constants.Functions.getConnectOnboardingLink)
            .call()
        guard let data = result.data as? [String: Any],
              let urlString = data["url"] as? String,
              let url = URL(string: urlString) else {
            throw StripeError.invalidResponse
        }
        return url
    }

    func checkConnectStatus() async throws -> Bool {
        let result = try await functions.httpsCallable(Constants.Functions.checkConnectStatus)
            .call()
        guard let data = result.data as? [String: Any],
              let complete = data["complete"] as? Bool else {
            throw StripeError.invalidResponse
        }
        return complete
    }

    // MARK: - Payment Intent (escrow)

    struct PaymentIntentResult: Equatable {
        let clientSecret: String
        let transactionId: String
    }

    func createPaymentIntent(listingId: String, offerId: String? = nil) async throws -> PaymentIntentResult {
        var params: [String: Any] = ["listingId": listingId]
        if let offerId { params["offerId"] = offerId }

        let result = try await functions.httpsCallable(Constants.Functions.createPaymentIntent)
            .call(params)
        guard let data          = result.data as? [String: Any],
              let clientSecret  = data["clientSecret"]  as? String,
              let transactionId = data["transactionId"] as? String else {
            throw StripeError.invalidResponse
        }
        return PaymentIntentResult(clientSecret: clientSecret, transactionId: transactionId)
    }

    /// The server checks with Stripe that the card is authorised before
    /// moving the transaction to escrow.
    func markPaymentEscrowed(transactionId: String) async throws {
        _ = try await functions.httpsCallable(Constants.Functions.markPaymentEscrowed)
            .call(["transactionId": transactionId])
    }

    // MARK: - Pickup handshake
    //
    // The seller fetches the pickup code (seller-only Cloud Function) and shows
    // it as a QR code. The buyer scans it at the meetup; capturePayment then
    // verifies the code server-side and releases the payment. The code is
    // never stored anywhere the buyer can read before the meetup.

    /// QR payload format: "dormr-pickup:<transactionId>:<pickupCode>".
    static let pickupQRPrefix = "dormr-pickup"

    static func pickupQRPayload(transactionId: String, pickupCode: String) -> String {
        "\(pickupQRPrefix):\(transactionId):\(pickupCode)"
    }

    static func parsePickupQR(_ payload: String) -> (transactionId: String, pickupCode: String)? {
        let parts = payload.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0] == pickupQRPrefix,
              !parts[1].isEmpty, !parts[2].isEmpty else { return nil }
        return (String(parts[1]), String(parts[2]))
    }

    /// Seller only.
    func getPickupCode(transactionId: String) async throws -> String {
        let result = try await functions.httpsCallable(Constants.Functions.getPickupCode)
            .call(["transactionId": transactionId])
        guard let data = result.data as? [String: Any],
              let code = data["pickupCode"] as? String else {
            throw StripeError.invalidResponse
        }
        return code
    }

    // MARK: - Capture (buyer, after scanning the seller's QR)

    func capturePayment(transactionId: String, pickupCode: String) async throws {
        _ = try await functions.httpsCallable(Constants.Functions.capturePayment)
            .call(["transactionId": transactionId, "pickupCode": pickupCode])
    }

    // MARK: - Cancel

    func cancelTransaction(transactionId: String) async throws {
        _ = try await functions.httpsCallable(Constants.Functions.cancelTransaction)
            .call(["transactionId": transactionId])
    }

    // MARK: - Delete account

    func deleteUserAccount() async throws {
        _ = try await functions.httpsCallable(Constants.Functions.deleteUserAccount)
            .call()
    }

    // MARK: - Errors

    enum StripeError: LocalizedError {
        case invalidResponse
        var errorDescription: String? { "Unexpected response from payment server." }
    }
}
