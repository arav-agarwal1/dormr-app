import Foundation
import Combine
import FirebaseAuth
import FirebaseFirestore

@MainActor
final class AuthService: ObservableObject {
    static let shared = AuthService()
    private init() {}

    // MARK: - Sign Up
    func signUp(email: String, password: String) async throws -> FirebaseAuth.User {
        guard email.isValidEduEmail else {
            throw AuthError.nonEduEmail
        }
        let result = try await Auth.auth().createUser(withEmail: email, password: password)
        try await result.user.sendEmailVerification()
        return result.user
    }

    // MARK: - Sign In
    func signIn(email: String, password: String) async throws -> FirebaseAuth.User {
        let result = try await Auth.auth().signIn(withEmail: email, password: password)
        return result.user
    }

    // MARK: - Sign Out
    func signOut() throws {
        try Auth.auth().signOut()
    }

    // MARK: - Resend verification
    func resendVerificationEmail() async throws {
        guard let user = Auth.auth().currentUser else { throw AuthError.notSignedIn }
        try await user.sendEmailVerification()
    }

    // MARK: - Reload user (to pick up email_verified change)
    func reloadUser() async throws {
        try await Auth.auth().currentUser?.reload()
    }

    // MARK: - Password reset
    func sendPasswordReset(email: String) async throws {
        try await Auth.auth().sendPasswordReset(withEmail: email)
    }

    var currentUser: FirebaseAuth.User? { Auth.auth().currentUser }
    var isSignedIn: Bool { currentUser != nil }
    var isEmailVerified: Bool { currentUser?.isEmailVerified ?? false }

    // MARK: - Errors
    enum AuthError: LocalizedError {
        case nonEduEmail
        case notSignedIn

        var errorDescription: String? {
            switch self {
            case .nonEduEmail:
                let domains = Constants.allowedEmailDomains.joined(separator: ", ")
                return "A valid .edu email is required (\(domains))."
            case .notSignedIn:
                return "You are not signed in."
            }
        }
    }
}
