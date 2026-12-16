import Foundation
import Combine
import UIKit

@MainActor
final class OnboardingViewModel: ObservableObject {
    @Published var displayName: String = ""
    @Published var selectedImage: UIImage?
    @Published var pickupLocationType: UserProfile.PickupLocationType = .dorm
    @Published var pickupLocationValue: String = ""
    @Published var isLoading = false
    @Published var errorMessage: String?

    enum Step: Int, CaseIterable {
        case name, photo, pickup
    }
    @Published var currentStep: Step = .name

    var canProceedFromName: Bool { displayName.trimmingCharacters(in: .whitespaces).count >= 2 }
    var canProceedFromPickup: Bool { !pickupLocationValue.isEmpty }

    func next() {
        if let next = Step(rawValue: currentStep.rawValue + 1) {
            currentStep = next
        }
    }

    func saveSkippingPickup(authVM: AuthViewModel) async {
        pickupLocationValue = ""
        await save(authVM: authVM)
    }

    func save(authVM: AuthViewModel) async {
        guard var profile = authVM.profile else {
            errorMessage = "Session expired — please sign out and sign in again."
            return
        }
        isLoading = true
        defer { isLoading = false }

        do {
            if let img = selectedImage, let uid = profile.id {
                let url = try await StorageService.shared.uploadProfilePhoto(img, uid: uid)
                profile.profilePhotoURL = url.absoluteString
            }

            profile.displayName         = displayName.trimmingCharacters(in: .whitespaces)
            profile.pickupLocationType  = pickupLocationType
            profile.pickupLocationValue = pickupLocationValue
            profile.onboardingComplete  = true

            try await FirestoreService.shared.updateProfile(profile)

            // Immediately update local profile so completeOnboarding sees the new value
            authVM.profile = profile

            // Transition to main app — also writes onboardingComplete=true one more time
            // as an authoritative local update so there's no listener race.
            try await authVM.completeOnboarding()

            // Register for push notifications after setup completes
            await FCMService.shared.requestPermission()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
