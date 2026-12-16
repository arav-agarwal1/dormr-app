import Foundation
import FirebaseStorage
import UIKit

final class StorageService {
    static let shared = StorageService()
    private let storage = Storage.storage()
    private init() {}

    // MARK: - Upload listing image
    func uploadListingImage(_ image: UIImage, listingId: String,
                            index: Int) async throws -> URL {
        guard let data = image.jpegData(compressionQuality: 0.8) else {
            throw StorageError.compressionFailed
        }
        let ref = storage.reference().child("listings/\(listingId)/\(index).jpg")
        let meta = StorageMetadata()
        meta.contentType = "image/jpeg"
        _ = try await ref.putDataAsync(data, metadata: meta)
        return try await ref.downloadURL()
    }

    // MARK: - Upload profile photo
    func uploadProfilePhoto(_ image: UIImage, uid: String) async throws -> URL {
        guard let data = image.jpegData(compressionQuality: 0.8) else {
            throw StorageError.compressionFailed
        }
        let ref = storage.reference().child("users/\(uid)/profile.jpg")
        let meta = StorageMetadata()
        meta.contentType = "image/jpeg"
        _ = try await ref.putDataAsync(data, metadata: meta)
        return try await ref.downloadURL()
    }

    // MARK: - Delete listing images
    func deleteListingImages(listingId: String, count: Int) async {
        for i in 0..<count {
            let ref = storage.reference().child("listings/\(listingId)/\(i).jpg")
            try? await ref.delete()
        }
    }

    enum StorageError: LocalizedError {
        case compressionFailed
        var errorDescription: String? { "Failed to compress image." }
    }
}
