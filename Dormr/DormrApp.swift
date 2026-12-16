import SwiftUI
import FirebaseCore
import FirebaseMessaging
import UserNotifications
import StripePaymentSheet

@main
struct DormrApp: App {
    @StateObject private var authVM = AuthViewModel()
    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate

    init() {
        FirebaseApp.configure()
        // Must be set before any Stripe SDK call so PaymentSheet can
        // tokenise card data on-device — card numbers never leave the client.
        STPAPIClient.shared.publishableKey = Constants.stripePublishableKey
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(authVM)
        }
    }
}

// MARK: - App Delegate
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Set delegates AFTER FirebaseApp.configure() runs (in DormrApp.init)
        Messaging.messaging().delegate = FCMService.shared
        UNUserNotificationCenter.current().delegate = FCMService.shared
        return true
    }

    // Called only after the user grants notification permission and the system
    // issues an APNS token — safe to forward to FCM at this point.
    func application(_ application: UIApplication,
                     didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Messaging.messaging().apnsToken = deviceToken
        // Now that we have an APNS token, enable FCM auto-init so it fetches
        // an FCM registration token.
        Messaging.messaging().isAutoInitEnabled = true
        Messaging.messaging().token { token, error in
            guard let token, error == nil else { return }
            FCMService.shared.handleNewToken(token)
        }
    }

    func application(_ application: UIApplication,
                     didFailToRegisterForRemoteNotificationsWithError error: Error) {
        // Simulator or entitlement issue — FCM simply won't work; that's fine.
        print("[FCM] Failed to register for remote notifications: \(error.localizedDescription)")
    }

    func application(_ application: UIApplication,
                     didReceiveRemoteNotification userInfo: [AnyHashable: Any],
                     fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        completionHandler(.newData)
    }
}
