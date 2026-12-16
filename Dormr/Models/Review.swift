import Foundation
import FirebaseFirestore

struct Review: Identifiable, Codable {
    @DocumentID var id: String?
    var reviewerId: String
    var reviewerName: String
    var reviewerPhotoURL: String?
    var revieweeId: String
    var transactionId: String
    var rating: Int        // 1–5
    var comment: String
    var createdAt: Timestamp
}
