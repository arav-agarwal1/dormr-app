import Foundation

/// Everything that ties Dormr to a particular school lives here.
///
/// Dormr is a closed, campus-only marketplace: sign-up is restricted to
/// university email addresses, and pickup locations are chosen from the
/// campus's residence halls and buildings. To deploy Dormr for your own
/// school, edit the values below — no other Swift file needs to change.
///
/// - `schoolName`: shown on the welcome screen ("<schoolName> students only").
/// - `allowedEmailDomains`: sign-up only accepts addresses whose domain equals
///   one of these, or is a subdomain of one (e.g. `cs.example.edu` matches
///   `example.edu`). The first entry is used in UI hints and placeholders.
/// - `dorms` / `buildings`: options offered in the pickup-location pickers
///   during onboarding and in Edit Profile.
///
/// Note: the email-domain check is enforced client-side. If you need it to be
/// tamper-proof, also enforce it server-side (e.g. a Firebase Auth blocking
/// function or a check on `request.auth.token.email` in `firestore.rules`).
enum CampusConfig {
    static let schoolName = "Example University"

    static let allowedEmailDomains: [String] = ["example.edu"]

    /// Domain shown in hints such as "Use your @example.edu email address."
    static var primaryEmailDomain: String { allowedEmailDomains.first ?? "example.edu" }

    static let dorms: [String] = [
        "North Hall",
        "South Hall",
        "East Village Apartments",
        "West Commons"
    ]

    static let buildings: [String] = [
        "Student Center",
        "Main Library",
        "Science Building",
        "Recreation Center"
    ]
}
