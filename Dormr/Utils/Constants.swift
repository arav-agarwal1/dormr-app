import Foundation

enum Constants {
    // MARK: - Email domains (configure your school in CampusConfig.swift)
    static let allowedEmailDomains: [String] = CampusConfig.allowedEmailDomains

    // MARK: - Business rules
    static let minimumOfferPercent: Double = 0.60
    static let maxOffersPerListing: Int = 3
    static let platformFeePercent: Double = 0.05
    static let freeItemExpirationHours: Int = 24
    static let escrowExpirationDays: Int = 7

    // MARK: - Stripe (publishable key is safe to embed)
    // Replace with the publishable key from your own Stripe dashboard
    // (Developers -> API keys). Use a pk_test_ key while developing.
    // The secret key lives ONLY in Cloud Functions (STRIPE_SECRET_KEY secret).
    static let stripePublishableKey = "pk_test_REPLACE_WITH_YOUR_PUBLISHABLE_KEY"

    // Apple Pay merchant identifier registered in your Apple Developer account
    // and enabled in Stripe. Must match the app's Apple Pay capability.
    static let applePayMerchantId = "merchant.com.example.dormr"

    // MARK: - Firestore collections
    enum Collections {
        static let profiles        = "profiles"
        static let profilePrivate  = "private"   // profiles/{uid}/private/account
        static let listings        = "listings"
        static let offers          = "offers"
        static let transactions    = "transactions"
        static let conversations   = "conversations"
        static let messages        = "messages"
        static let reviews         = "reviews"
        static let notificationsLog = "notifications_log"
        static let happeningsNotify = "happenings_notify"
    }

    // MARK: - Campus data (configure your school in CampusConfig.swift)
    enum Campus {
        static let dorms: [String]     = CampusConfig.dorms
        static let buildings: [String] = CampusConfig.buildings
    }

    // MARK: - Cloud Function names
    enum Functions {
        static let createPaymentIntent      = "createPaymentIntent"
        static let markPaymentEscrowed      = "markPaymentEscrowed"
        static let getPickupCode            = "getPickupCode"
        static let capturePayment           = "capturePayment"
        static let cancelTransaction        = "cancelTransaction"
        static let deleteUserAccount        = "deleteUserAccount"
        static let createConnectAccount     = "createConnectAccount"
        static let getConnectOnboardingLink = "getConnectOnboardingLink"
        static let checkConnectStatus       = "checkConnectStatus"
    }
}
