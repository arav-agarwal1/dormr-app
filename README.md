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
  3. At the meetup, the seller's app shows a one-time pickup QR code. The buyer scans it, which captures the payment and pays out to the seller's Stripe Express account, minus a 5% platform fee. The seller hands over the item once their app shows the payment was released.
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
| `profiles/{uid}` | Public profile | `displayName`, `profilePhotoURL`, `pickupLocationType` (`dorm`/`apartment`/`commuter`), `pickupLocationValue`, `onboardingComplete`; server-owned `stripeOnboardingComplete`, `rating`, `reviewCount` |
| `profiles/{uid}/private/account` | Owner-only data | `fcmToken`; server-owned `stripeConnectAccountId` |
| `listings/{id}` | Marketplace items, free items, happenings | `listingType` (`marketplace`/`free`/`experience`), `sellerId`, `title`, `price`, `floorPrice`, `category`, `imageURLs`, `status` (`active`/`reserved`/`claimed`/`sold`/`archived`/`deleted`), `claimedBy`/`claimedAt`, `happeningDate`/`happeningLocation` |
| `offers/{id}` | Offers on a listing | `listingId`, `buyerId`, `sellerId`, `amount`, `status` |
| `transactions/{id}` | Escrow record (server-written only) | `stripePaymentIntentId`, `status` (`pending_payment`/`escrow`/`capturing`/`captured`/`cancelled`/`expired`), `expiresAt`. The pickup secret is in `transactions/{id}/secrets/pickup`, which no client can read. |
| `conversations/{id}` | One thread per listing and buyer | `participants`, `listingId`, `lastMessage`, `unreadCounts`, `activeOfferId` |
| `conversations/{id}/messages/{id}` | Chat messages | `senderId`, `text`, `type` (`text`/`offer`/`claim`), `offerAmount`, `offerStatus` |
| `reviews/{transactionId}_{reviewerId}` | Post-transaction reviews | `reviewerId`, `revieweeId`, `transactionId`, `rating`, `comment` |
| `notifications_log/{id}` | In-app notifications (server-written) | `userId`, `type`, `title`, `body`, `read` |
| `happenings_notify/{listingId}/subscribers/{uid}` | Event reminder subscriptions | `fcmToken` |

Composite indexes are declared in `firestore.indexes.json`.

### Security rules

`firestore.rules` and `storage.rules` enforce these rules (see [Security model](#security-model) for the full picture):

- Every read and write needs a signed-in user with a **verified email on an allowed campus domain**.
- Clients may only change the fields each action needs (`diff().affectedKeys().hasOnly([...])`). Ownership fields such as `sellerId`, `buyerId`, `participants` and offer amounts never change after creation.
- **`transactions` are read-only to clients.** They are created and changed only by Cloud Functions, so a client can never mark something as paid.
- `notifications_log` is created only on the server. Users can flip the `read` flag on their own entries and nothing else.
- In Storage, listing images live under `listings/{sellerUid}/{listingId}/` and only that seller can write or delete them. Images must be under 10 MB (listings) or 5 MB (profile photos).

### Cloud Functions (`functions/src/index.ts`)

| Function | Type | What it does |
| --- | --- | --- |
| `createConnectAccount` | callable | Creates a Stripe Express account for a seller |
| `getConnectOnboardingLink` | callable | Returns a Stripe-hosted onboarding URL (returns to `dormr://stripe/return`) |
| `checkConnectStatus` | callable | Marks the profile as onboarded once Stripe has all requirements |
| `createPaymentIntent` | callable | Validates the listing, seller and (optionally) an offer the seller accepted for this listing and buyer. Charges the server-side price through a manual-capture PaymentIntent with a 5% application fee and a transfer to the seller. Atomically reserves the listing, writes a `transactions` doc and a random pickup secret. |
| `markPaymentEscrowed` | callable | Buyer only. Confirms with Stripe that the PaymentIntent is `requires_capture`, then moves the transaction from `pending_payment` to `escrow` |
| `getPickupCode` | callable | Seller only. Returns the pickup secret for an escrowed transaction so the app can show it as a QR code |
| `capturePayment` | callable | Buyer only, with the scanned pickup code. Checks the code (constant-time), captures the PaymentIntent, marks the listing sold and notifies the seller |
| `cancelTransaction` | callable | The buyer or seller cancels. The authorisation is voided and the listing is re-listed. |
| `deleteUserAccount` | callable | Full account teardown (see Features) |
| `onReviewCreated` | Firestore trigger | Recomputes the reviewee's `rating` and `reviewCount` |
| `enforceCampusEmail` | Auth blocking (`beforeUserCreated`) | Rejects sign-ups outside `ALLOWED_EMAIL_DOMAINS` |
| `expireFreeItems` | every 30 min | Archives free items claimed more than 24 hours ago |
| `expireTransactions` | every 15 min | Releases listings reserved by checkouts abandoned for 30 minutes, voids escrows older than 7 days, re-lists the item and notifies both sides |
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

# Allowed campus email domains (comma-separated). The CLI prompts on first
# deploy, or put ALLOWED_EMAIL_DOMAINS=example.edu in functions/.env

# firebase.json runs `npm run build` (tsc) before uploading functions
firebase deploy --only firestore:rules,firestore:indexes,storage,functions
```

The `enforceCampusEmail` blocking function needs **Firebase Authentication with Identity Platform** enabled on the project (Authentication → Settings).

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

The domain list is enforced in three places, which must be kept in sync:

1. the app (`CampusConfig.allowedEmailDomains`), for early feedback;
2. the `enforceCampusEmail` blocking function, through the `ALLOWED_EMAIL_DOMAINS` functions parameter (default `example.edu`);
3. the `isCampusEmail()` / `isVerifiedUser()` regex in `firestore.rules` and `storage.rules`, which also covers accounts created before the blocking function was deployed or whose email changed later.

Business rules live in `Dormr/Utils/Constants.swift`. They include the 60% offer floor, the 3-offer cap, the 5% platform fee, 24-hour free-item expiry and 7-day escrow expiry. If you change the fee or escrow window, update `Constants.platformFeePercent` and `Constants.escrowExpirationDays` in `functions/src/index.ts` to match.

## Secrets checklist

None of these are in the repo. Each one is supplied at setup time:

| Secret / config | Where it goes |
| --- | --- |
| `GoogleService-Info.plist` | Repo root (git-ignored) |
| Firebase project ID | `.firebaserc` via `firebase use --add` (git-ignored) |
| Stripe publishable key | `Constants.stripePublishableKey` (publishable keys are safe to ship in an app) |
| Stripe secret key | `firebase functions:secrets:set STRIPE_SECRET_KEY` |
| Apple team / signing | Xcode → Signing & Capabilities |

## Security model

Dormr is a student project and a reference implementation. The backend does not trust the app: every rule below is enforced on the server.

**Identity.** Accounts must use an allowed campus email (Auth blocking function, plus a check on `request.auth.token.email` in the Firestore and Storage rules) and must have verified it (`email_verified`) before they can read or write anything. Callable functions check the same things.

**Firestore rules (`firestore.rules`).**
- *Profiles.* The public `profiles/{uid}` doc holds display fields only. Owners can write `displayName`, `profilePhotoURL`, pickup location, `onboardingComplete` and `createdAt`; `rating`, `reviewCount` and `stripeOnboardingComplete` are server-only. Private data (`fcmToken`, `stripeConnectAccountId`) lives in `profiles/{uid}/private/account`, readable only by the owner. Only the server writes the Stripe account id. Email is not stored in Firestore.
- *Listings.* The seller can edit content and set `active`/`archived`/`deleted`, but cannot change `sellerId`, `listingType` or claim fields, and cannot touch a listing while it is `reserved` or `sold`. Another user can only claim an active free item, by changing `status`, `claimedBy` (themselves) and `claimedAt` (server time). New listings need 1 to 10 image URLs and a positive price for marketplace items.
- *Offers* (`offers` collection). The buyer creates them as `pending` within 60 to 100% of the listing price. Only the seller can accept or reject a pending offer, and only the buyer can withdraw. Amount, listing and parties are immutable.
- *Conversations.* Exactly two participants: the creator and the listing's seller, and the creator cannot be the seller. Participants and listing are immutable; updates may only touch `lastMessage`, `lastMessageAt`, `unreadCounts` and `activeOfferId`.
- *Messages.* `senderId` must be the caller and the message starts unread. Updates are limited to the `read` receipt (recipient only) and `offerStatus` on offer messages: the recipient answers a pending offer, and either side can mark an open offer `expired` when a new one replaces it. Chat offers are informational only; payments never use their amounts.
- *Reviews.* Integer rating 1 to 5, reviewer is the caller and not the reviewee, and the review must reference a `captured` transaction in which the reviewer and reviewee were the buyer and seller. The doc id `{transactionId}_{reviewerId}` allows one review per side.
- *Transactions, pickup secrets and notifications* are server-written. Clients can read their own transactions and notifications, and can only flip `read` on notifications.

**Storage rules (`storage.rules`).** Listing images live under `listings/{sellerUid}/...`, so only the seller can upload, replace or delete them. Profile photos live under `users/{uid}/`. Every upload needs a campus-verified user, an image content type and a size limit. The old `listings/{listingId}/` layout is read-only.

**Payments (Cloud Functions).**
- `createPaymentIntent` charges the listing price from Firestore, or an offer that the seller accepted for that exact listing and buyer. It never uses a client-supplied amount. It reserves the listing in a transaction, so two buyers cannot both pay.
- `markPaymentEscrowed` only accepts the buyer, only from `pending_payment`, and only after Stripe reports the PaymentIntent as `requires_capture` for the expected amount.
- Pickup handshake: a 256-bit random pickup secret is stored in `transactions/{id}/secrets/pickup`, which no client can read. Only the seller can fetch it (`getPickupCode`) to show as a QR code. Only the buyer can call `capturePayment`, and it must include the scanned code, so payment is released only when the buyer is physically with the seller, and the seller can never capture on their own.
- Abandoned checkouts are released after 30 minutes. Escrows expire after 7 days.

**Known limitations.**
- There is no Stripe webhook, so the server learns about authorisations only from `markPaymentEscrowed` or the expiry job. Disputes and refunds after capture are handled manually in the Stripe dashboard.
- Either party can cancel an escrow before capture. Sellers should hand over the item only after their app shows the payment was released.
- Profiles written by older app versions may still hold `stripeConnectAccountId` on the public doc until that user's next Stripe call moves it into the private doc. The app removes legacy `email` and `fcmToken` fields when the owner signs in. For a full cleanup, run a one-off Admin SDK migration.
- Display metadata the client writes (`sellerName`, `senderName`, `participantNames`, `unreadCounts`) is not verified against the profile.
- There is no rate limiting or App Check. Enable Firebase App Check for Firestore, Storage and Functions in production.
- The rules have not been run against the emulator test suite; add `@firebase/rules-unit-testing` tests before production use.

## License

[MIT](LICENSE)
