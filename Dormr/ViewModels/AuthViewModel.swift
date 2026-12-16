import Foundation
import Combine
import FirebaseAuth
import FirebaseFirestore

/// Central auth hub. This is the single source of truth for routing.
/// FIX: onboardingComplete is read from Firestore every sign-in, so
/// the onboarding screen only appears when the flag is truly false.
@MainActor
final class AuthViewModel: ObservableObject {

    enum AppState {
        case loading
        case unauthenticated
        case pendingVerification
        case onboarding
        case authenticated
    }

    @Published var appState: AppState = .loading
    @Published var profile: UserProfile?
    @Published var errorMessage: String?

    private var authStateHandle: AuthStateDidChangeListenerHandle?
    private var profileListener: ListenerRegistration?

    init() { startListening() }
    deinit { Task { @MainActor in stopListening() } }

    // MARK: - Auth state listener

    private func startListening() {
        authStateHandle = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            Task { await self?.handleAuthStateChange(user: user) }
        }
    }

    private func stopListening() {
        if let handle = authStateHandle { Auth.auth().removeStateDidChangeListener(handle) }
        profileListener?.remove()
    }

    private func handleAuthStateChange(user: User?) async {
        profileListener?.remove()

        guard let user else {
            profile = nil
            appState = .unauthenticated
            return
        }

        // Reload to get fresh email_verified status
        try? await user.reload()
        guard let refreshed = Auth.auth().currentUser else {
            appState = .unauthenticated
            return
        }

        if !refreshed.isEmailVerified {
            appState = .pendingVerification
            return
        }

        // Force-refresh the ID token so Firestore security rules see
        // email_verified=true in the JWT claims. Without this, the cached
        // token still has email_verified=false and all profile writes are
        // rejected with PERMISSION_DENIED right after email verification.
        try? await refreshed.getIDToken(forcingRefresh: true)

        // Check Firestore for onboardingComplete — NOT just whether the user exists.
        // This is what was causing onboarding to show every sign-in.
        do {
            if let p = try await FirestoreService.shared.fetchProfile(uid: refreshed.uid) {
                self.profile = p
                appState = p.onboardingComplete ? .authenticated : .onboarding
                startProfileListener(uid: refreshed.uid)
            } else {
                // Profile doesn't exist yet (brand new user) → go to onboarding
                let newProfile = UserProfile.empty(uid: refreshed.uid, email: refreshed.email ?? "")
                try await FirestoreService.shared.createProfile(newProfile)
                self.profile = newProfile
                appState = .onboarding
                startProfileListener(uid: refreshed.uid)
            }
        } catch {
            errorMessage = error.localizedDescription
            appState = .unauthenticated
        }
    }

    private func startProfileListener(uid: String) {
        profileListener = FirestoreService.shared.profileListener(uid: uid) { [weak self] p in
            guard let self, let p else { return }
            self.profile = p
            if p.onboardingComplete && self.appState == .onboarding {
                self.appState = .authenticated
            }
        }
    }

    // MARK: - Sign Up

    func signUp(email: String, password: String) async {
        do {
            _ = try await AuthService.shared.signUp(email: email, password: password)
            // Auth state listener will fire and route to .pendingVerification
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Sign In

    func signIn(email: String, password: String) async {
        do {
            _ = try await AuthService.shared.signIn(email: email, password: password)
            // Auth state listener handles routing based on Firestore profile.onboardingComplete
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Sign Out

    func signOut() {
        try? AuthService.shared.signOut()
    }

    // MARK: - Complete onboarding

    func completeOnboarding() async throws {
        guard var p = profile, let uid = p.id else {
            throw NSError(domain: "Dormr", code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "Profile not found — please sign out and sign in again."])
        }
        _ = uid // silence unused warning
        p.onboardingComplete = true
        try await FirestoreService.shared.updateProfile(p)
        self.profile = p
        appState = .authenticated
    }

    // MARK: - Delete account (FIX: calls server function, then signs out)

    func deleteAccount() async throws {
        try await StripeService.shared.deleteUserAccount()
        // Auth user is deleted server-side. Sign out locally to clear state.
        try? AuthService.shared.signOut()
        // Auth state listener fires → appState = .unauthenticated
    }

    // MARK: - Reload (for email verification polling)

    func reloadUser() async {
        try? await AuthService.shared.reloadUser()
        if let user = Auth.auth().currentUser, user.isEmailVerified {
            await handleAuthStateChange(user: user)
        }
    }

    var currentUID: String? { Auth.auth().currentUser?.uid }
}
