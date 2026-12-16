# Dormr

**A campus-only marketplace for college students.** Buy and sell used stuff, give away what you don't need, and find out what's happening on campus, all limited to people with a verified university email.

Dormr is a native iOS app (SwiftUI) backed by Firebase. Payments go through Stripe Connect with an escrow-style flow. The buyer's card is authorised when they buy, and the seller is only paid when the buyer scans the seller's QR code at the in-person pickup.

---

## Features

- **Verified students only.** Sign-up is restricted to configurable university email domains, and the account must verify its email before it can post, message or pay. Firestore and Storage rules enforce verification too.
- **Marketplace.** Listings with photos, category (Textbooks, Electronics, Furniture, Tickets, ...), price and pickup location.
- **Offers in chat.** Buyers make offers inside the conversation, and sellers accept, decline or counter. Validation rules live in `OfferValidator`:
  - offers must be at least 60% of the asking price and below it
  - at most 3 offers per buyer per listing
  - a new offer must beat the last declined one
  - only one pending offer per conversation
- **Escrow payments with QR pickup.**
  1. Stripe PaymentSheet authorises the card with a manual-capture PaymentIntent.
  2. The listing is marked reserved.
  3. At the meetup, the buyer scans the seller's QR code, which captures the payment and pays out to the seller's Stripe Express account, minus a 5% platform fee.
  4. If nobody picks up within 7 days, the authorisation is cancelled automatically and the listing goes back on the market.
- **Free items.** Post giveaways that others can claim. A claimed item is archived 24 hours after it was claimed.
- **Happenings.** Post campus events. Users can subscribe and get a push reminder about 30 minutes before the event starts.
- **Messaging.** Real-time 1:1 conversations per listing, with unread badges, offer cards and claim messages.
- **Profiles and reviews.** Display name, photo, a preferred pickup spot (dorm, nearby apartment or campus building), star ratings and reviews.
- **Seller payouts.** In-app Stripe Connect Express onboarding.
- **Push notifications** via Firebase Cloud Messaging, plus an in-app notification log.
- **Account deletion.** A Cloud Function cancels open escrows, soft-deletes listings, and removes the profile, offers, Storage files and the Auth user.

## Tech stack

| Layer | Technology |
| --- | --- |
| iOS app | Swift 5, SwiftUI, Combine, MVVM, AVFoundation (QR scanning), Core Image (QR generation), PhotosUI |
| Backend | Firebase Auth (email/password), Cloud Firestore, Cloud Storage, Cloud Messaging |
| Server logic | Cloud Functions for Firebase (TypeScript, Node 20): callable functions and scheduled Pub/Sub jobs |
| Payments | Stripe Connect (Express accounts, destination charges, manual capture), Stripe iOS PaymentSheet |
| Dependencies | Swift Package Manager (`firebase-ios-sdk`, `stripe-ios-spm`), npm |

## Architecture

```
┌──────────────────────────── iOS app (SwiftUI) ───────────────────────────┐
│ Views ──► ViewModels (ObservableObject) ──► Services                     │
│                                             ├─ AuthService      (Auth)   │
│                                             ├─ FirestoreService (CRUD +  │
│                                             │   real-time listeners)     │
│                                             ├─ StorageService   (images) │
│                                             ├─ StripeService ──► callable│
│                                             │   Cloud Functions          │
│                                             └─ FCMService       (push)   │
└───────────────┬──────────────────────────────────────────┬───────────────┘
                │ Firestore / Storage SDK                  │ HTTPS callable
                │ (guarded by security rules)              ▼
        ┌───────┴────────┐                       ┌──────────────────┐   ┌────────┐
        │ Firestore      │◄──── Admin SDK ───────│ Cloud Functions  │──►│ Stripe │
        │ Cloud Storage  │                       │ (+ scheduled jobs│   └────────┘
        └────────────────┘                       │  + FCM sends)    │
                                                 └──────────────────┘
```

### iOS app

- `DormrApp.swift` configures Firebase and Stripe and wires the FCM delegates.
- `ContentView` routes between three states:
  1. auth (sign up, log in, verify email)
  2. onboarding (name, photo, pickup spot)
  3. the main five-tab UI: Market, Free, Happenings, Messages, Profile
- Each feature has a ViewModel that owns Firestore snapshot listeners and exposes `@Published` state.
- All business constants (offer floor, fee, expiry windows, collection and function names) live in `Utils/Constants.swift`.
- Anything school-specific lives in `Utils/CampusConfig.swift`.

### Firestore data model

| Collection | Purpose | Key fields |
| --- | --- | --- |
| `profiles/{uid}` | User profile | `displayName`, `email`, `profilePhotoURL`, `pickupLocationType` (`dorm`/`apartment`/`commuter`), `pickupLocationValue`, `stripeConnectAccountId`, `stripeOnboardingComplete`, `fcmToken`, `rating`, `reviewCount` |
| `listings/{id}` | Marketplace items, free items, happenings | `listingType` (`marketplace`/`free`/`experience`), `sellerId`, `title`, `price`, `floorPrice`, `category`, `imageURLs`, `status` (`active`/`reserved`/`claimed`/`sold`/`archived`/`deleted`), `claimedBy`/`claimedAt`, `happeningDate`/`happeningLocation` |
| `offers/{id}` | Offers on a listing | `listingId`, `buyerId`, `sellerId`, `amount`, `status` |
| `transactions/{id}` | Escrow record (server-written only) | `stripePaymentIntentId`, `status` (`pending_payment`/`escrow`/`captured`/`cancelled`/`expired`), `qrToken`, `expiresAt` |
| `conversations/{id}` | One thread per listing and buyer | `participants`, `listingId`, `lastMessage`, `unreadCounts`, `activeOfferId` |
| `conversations/{id}/messages/{id}` | Chat messages | `senderId`, `text`, `type` (`text`/`offer`/`claim`), `offerAmount`, `offerStatus` |
| `reviews/{id}` | Post-transaction reviews | `reviewerId`, `revieweeId`, `transactionId`, `rating`, `comment` |
| `notifications_log/{id}` | In-app notifications (server-written) | `userId`, `type`, `title`, `body`, `read` |
| `happenings_notify/{listingId}/subscribers/{uid}` | Event reminder subscriptions | `fcmToken` |

Composite indexes are declared in `firestore.indexes.json`.

### Security rules

`firestore.rules` and `storage.rules` enforce these rules:

- Every read requires sign-in. Every write that creates content requires a **verified email**.
- Users can only write their own profile, listings, offers, reviews and messages.
- A free item can be claimed by any verified user only while it is `active`, and only by setting `claimedBy` to themselves.
- **`transactions` are read-only to clients.** They are created and changed only by Cloud Functions, so a client can never mark something as paid.
- `notifications_log` is created only on the server. Users can flip the `read` flag on their own entries and nothing else.
- Conversations and messages are visible only to participants.
- In Storage, images must be under 10 MB (listings) or 5 MB (profile photos), and users can only write their own `users/{uid}/` folder.

### Cloud Functions (`functions/src/index.ts`)

| Function | Type | What it does |
| --- | --- | --- |
| `createConnectAccount` | callable | Creates a Stripe Express account for a seller |
| `getConnectOnboardingLink` | callable | Returns a Stripe-hosted onboarding URL (returns to `dormr://stripe/return`) |
| `checkConnectStatus` | callable | Marks the profile as onboarded once Stripe has all requirements |
| `createPaymentIntent` | callable | Validates the listing, seller and any accepted offer. Creates a manual-capture PaymentIntent with a 5% application fee and a transfer to the seller. Writes a `transactions` doc with a QR token and reserves the listing. |
| `markPaymentEscrowed` | callable | Moves the transaction to `escrow` after the card authorisation succeeds |
| `capturePayment` | callable | The buyer scans the QR code, then the function captures the PaymentIntent, marks the listing sold and notifies the seller |
| `cancelTransaction` | callable | The buyer or seller cancels. The authorisation is voided and the listing is re-listed. |
| `deleteUserAccount` | callable | Full account teardown (see Features) |
| `expireFreeItems` | every 30 min | Archives free items claimed more than 24 hours ago |
| `expireTransactions` | hourly | Voids escrows older than 7 days, re-lists the item and notifies both sides |
| `sendHappeningReminders` | every 5 min | Pushes "starting soon" reminders to subscribers of events starting in about 30 minutes |

The Stripe secret key is never stored in code. It is read from Google Cloud Secret Manager through `defineSecret("STRIPE_SECRET_KEY")`.

## Repository layout

```
.
├── Dormr/                      # iOS app sources (Xcode synchronized folder)
│   ├── DormrApp.swift          # App entry, Firebase/Stripe/FCM setup
│   ├── ContentView.swift       # Auth → onboarding → main routing
│   ├── Models/                 # Codable Firestore models
│   ├── ViewModels/             # ObservableObject view models
│   ├── Services/               # Auth, Firestore, Storage, Stripe, FCM wrappers
│   ├── Utils/                  # Constants, CampusConfig, OfferValidator, extensions
│   ├── Views/                  # Auth, Onboarding, Main tabs, reusable Components
│   └── Assets.xcassets
├── Dormr.xcodeproj/
├── functions/                  # Cloud Functions (TypeScript)
│   ├── src/index.ts
│   ├── package.json
│   └── tsconfig.json
├── firebase.json               # Firebase CLI config (rules, indexes, functions, emulators)
├── .firebaserc.example         # Copy to .firebaserc, or run `firebase use --add`
├── firestore.rules
├── firestore.indexes.json
├── storage.rules
└── LICENSE
```

## Getting started

### Prerequisites

- **Xcode 26.2 or newer.** The deployment target is iOS 26.2.
- **Node.js 20** and npm, for Cloud Functions.
- **Firebase CLI**: `npm install -g firebase-tools`
- A **Firebase project** on the Blaze plan. Scheduled functions and Secret Manager require it.
- A **Stripe account** with Connect enabled. Test mode is fine.

### 1. Create and configure a Firebase project

1. Create a project in the [Firebase console](https://console.firebase.google.com/).
2. Enable these services:
   - **Authentication**, with the Email/Password provider
   - **Cloud Firestore**
   - **Cloud Storage**
   - **Cloud Messaging**
3. Add an **iOS app** with the bundle ID `com.example.dormr`, or your own ID (see step 3).
4. Download **`GoogleService-Info.plist`** and put it in the **repository root**, next to `Dormr.xcodeproj`. The Xcode project already references it at that path. The file is git-ignored, so it will never be committed.
5. For push notifications, upload an APNs auth key under *Project settings → Cloud Messaging*. Then add the Push Notifications capability to the target.

### 2. Point the Firebase CLI at your project

```bash
firebase login
firebase use --add                       # select your project, alias it "default"
# or: cp .firebaserc.example .firebaserc and edit the project id
```

### 3. Configure the iOS app

Open `Dormr.xcodeproj` in Xcode. Swift packages resolve automatically.

- **Signing:** under *Signing & Capabilities*, select your team. `DEVELOPMENT_TEAM` is intentionally blank.
- **Bundle ID:** change `com.example.dormr` if you like. It must match the iOS app registered in Firebase.
- **Stripe:** in `Dormr/Utils/Constants.swift`, set these values:
  - `stripePublishableKey`, your `pk_test_...` key
  - `applePayMerchantId`, only if you use Apple Pay
- **Campus:** edit `Dormr/Utils/CampusConfig.swift`. See [Configuring your campus](#configuring-your-campus).
- **Info.plist keys:** the target generates its Info.plist. Before running on a device, add these under *Info*:
  - `NSCameraUsageDescription`, needed for QR scanning
  - a URL type with scheme `dormr`, so `dormr://stripe/return` comes back into the app after Stripe onboarding

### 4. Deploy rules, indexes and Cloud Functions

```bash
cd functions && npm install && cd ..

# Store the Stripe secret key in Secret Manager (never commit it)
firebase functions:secrets:set STRIPE_SECRET_KEY        # paste your Stripe secret key

# firebase.json runs `npm run build` (tsc) before uploading functions
firebase deploy --only firestore:rules,firestore:indexes,storage,functions
```

Composite indexes can take a few minutes to build after the first deploy.

### 5. Run

Pick an iPhone simulator in Xcode and press **Run**. Here is a quick test path:

1. Sign up with an address on an allowed domain.
2. Click the verification link.
3. Complete onboarding.
4. Post a listing.

To test payments, use two accounts and Stripe's test cards. The seller needs to finish *Profile → Payout Setup* first. Push notifications and the camera need a physical device.

### Local emulators (optional)

`firebase.json` configures the Auth, Firestore, Functions and Storage emulators:

```bash
cd functions && npm run build && cd ..
firebase emulators:start
```

The emulator UI runs at http://localhost:4000 and is handy for testing security rules and functions. The iOS app talks to the live Firebase project by default. To point it at the emulators, add the usual `useEmulator(withHost:port:)` calls right after `FirebaseApp.configure()` in a debug build.

## Configuring your campus

Everything school-specific lives in **`Dormr/Utils/CampusConfig.swift`**:

```swift
enum CampusConfig {
    static let schoolName = "Example University"          // "Example University students only"
    static let allowedEmailDomains: [String] = ["example.edu"]
    static let dorms: [String] = ["North Hall", "South Hall", ...]
    static let buildings: [String] = ["Student Center", "Main Library", ...]
}
```

- **`schoolName`** appears on the welcome screen.
- **`allowedEmailDomains`** controls who can sign up.
  - An address is accepted if its domain equals one of these entries or is a subdomain of one. For example, `cs.example.edu` matches `example.edu`.
  - The first entry is used in sign-up hints and placeholders.
  - Add several entries to support more than one school.
- **`dorms`** and **`buildings`** populate the pickup-location pickers in onboarding and Edit Profile.

The domain restriction is enforced in the app. For a production deployment, also enforce it on the server, for example with a Firebase Auth `beforeUserCreated` blocking function or a check on `request.auth.token.email` in the rules.

Business rules live in `Dormr/Utils/Constants.swift`. They include the 60% offer floor, the 3-offer cap, the 5% platform fee, 24-hour free-item expiry and 7-day escrow expiry. If you change the fee or escrow window, update `PLATFORM_FEE_PERCENT` and `Constants.escrowExpirationDays` in `functions/src/index.ts` to match.

## Secrets checklist

None of these are in the repo. Each one is supplied at setup time:

| Secret / config | Where it goes |
| --- | --- |
| `GoogleService-Info.plist` | Repo root (git-ignored) |
| Firebase project ID | `.firebaserc` via `firebase use --add` (git-ignored) |
| Stripe publishable key | `Constants.stripePublishableKey` (publishable keys are safe to ship in an app) |
| Stripe secret key | `firebase functions:secrets:set STRIPE_SECRET_KEY` |
| Apple team / signing | Xcode → Signing & Capabilities |

## Security status

Dormr is a student project and a reference implementation, not a production-hardened app. Before deploying it for real users, tighten these known gaps:

- **Firestore rules** allow broader updates than the app needs (listings, offers, conversations and messages should restrict changed fields with `affectedKeys().hasOnly([...])`), and every signed-in user can read every profile, including private fields.
- **Storage rules** do not check that the uploader owns the listing whose images they change or delete.
- **Payments:** `markPaymentEscrowed` and `createPaymentIntent` should verify the caller is the buyer, that the offer belongs to that listing and buyer, and the PaymentIntent status with Stripe. The pickup QR token should be generated with `crypto.randomBytes` and shown only to the seller.
- **Reviews** are not tied to a completed transaction.
- **The university email domain** is only enforced in the app; enforce it in rules or a `beforeUserCreated` blocking function too.

## License

[MIT](LICENSE)
