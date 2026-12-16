import Foundation
import FirebaseFirestore

struct NotificationLog: Identifiable, Codable {
    @DocumentID var id: String?
    var userId: String
    var type: String
    var title: String
    var body: String
    var data: [String: String]
    var read: Bool
    var createdAt: Timestamp
}
