import Foundation
import FirebaseAuth
import FirebaseMessaging
import FirebaseFirestore
import UserNotifications
import UIKit

final class FCMService: NSObject {
    static let shared = FCMService()
    private override init() { super.init() }

    /// Called from ProfileViewModel / AuthViewModel after sign-in to ask for permission.
    func requestPermission() async {
        let granted = (try? await UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .badge, .sound])) ?? false
        guard granted else { return }
        await MainActor.run {
            UIApplication.shared.registerForRemoteNotifications()
        }
        // Token arrives in AppDelegate.didRegisterForRemoteNotificationsWithDeviceToken
        // once APNS issues the token — FCM is notified there.
    }

    /// Called from AppDelegate once APNS token is set and FCM issues a registration token.
    func handleNewToken(_ token: String) {
        saveTokenToFirestore(token)
    }

    var currentToken: String? { Messaging.messaging().fcmToken }

    private func saveTokenToFirestore(_ token: String) {
        guard let uid = AuthService.shared.currentUser?.uid else { return }
        Task {
            try? await FirestoreService.shared.updateFCMToken(token, uid: uid)
        }
    }
}

// MARK: - MessagingDelegate
extension FCMService: MessagingDelegate {
    func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        guard let token = fcmToken else { return }
        saveTokenToFirestore(token)
    }
}

// MARK: - UNUserNotificationCenterDelegate
extension FCMService: UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .badge])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let userInfo = response.notification.request.content.userInfo
        NotificationCenter.default.post(name: .didReceivePushNotification, object: nil, userInfo: userInfo)
        completionHandler()
    }
}

extension Notification.Name {
    static let didReceivePushNotification = Notification.Name("didReceivePushNotification")
}
