import Foundation
import FirebaseFirestore

struct Transaction: Identifiable, Codable {
    @DocumentID var id: String?
    var listingId: String
    var buyerId: String
    var sellerId: String
    var amount: Double
    var stripePaymentIntentId: String
    var status: TransactionStatus
    var createdAt: Timestamp
    var capturedAt: Timestamp?
    var expiresAt: Timestamp

    enum TransactionStatus: String, Codable {
        case pendingPayment = "pending_payment"
        case escrow         = "escrow"
        case capturing      = "capturing"   // server is capturing the payment
        case captured       = "captured"
        case cancelled      = "cancelled"
        case expired        = "expired"
    }

    var isExpired: Bool {
        expiresAt.dateValue() < Date()
    }
}
