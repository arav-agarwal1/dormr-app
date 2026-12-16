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

    func createConnectAccount(email: String) async throws -> String {
        let result = try await functions.httpsCallable(Constants.Functions.createConnectAccount)
            .call(["email": email])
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
        let qrToken: String
    }

    func createPaymentIntent(listingId: String, offerId: String? = nil) async throws -> PaymentIntentResult {
        var params: [String: Any] = ["listingId": listingId]
        if let offerId { params["offerId"] = offerId }

        let result = try await functions.httpsCallable(Constants.Functions.createPaymentIntent)
            .call(params)
        guard let data          = result.data as? [String: Any],
              let clientSecret  = data["clientSecret"]  as? String,
              let transactionId = data["transactionId"] as? String,
              let qrToken       = data["qrToken"]       as? String else {
            throw StripeError.invalidResponse
        }
        return PaymentIntentResult(
            clientSecret: clientSecret,
            transactionId: transactionId,
            qrToken: qrToken
        )
    }

    func markPaymentEscrowed(transactionId: String) async throws {
        _ = try await functions.httpsCallable("markPaymentEscrowed")
            .call(["transactionId": transactionId])
    }

    // MARK: - Capture (after QR scan)

    func capturePayment(qrToken: String) async throws {
        _ = try await functions.httpsCallable(Constants.Functions.capturePayment)
            .call(["qrToken": qrToken])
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
