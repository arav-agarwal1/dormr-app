// ===========================================================================
// Dormr Cloud Functions
// ---------------------------------------------------------------------------
// Stripe Connect onboarding, escrow-style payments (authorise on purchase,
// capture when the buyer scans the seller's QR code at pickup), account
// deletion, review aggregation, campus-email enforcement, and scheduled
// clean-up / reminder jobs.
//
// Deploy (firebase.json runs `npm run build` as a predeploy step):
//   firebase login
//   firebase use --add                                  # select your project
//   firebase functions:secrets:set STRIPE_SECRET_KEY    # bound by every Stripe fn
//   firebase deploy --only functions,firestore:rules,firestore:indexes,storage
// (Firestore composite indexes can take a few minutes to finish building.)
//
// The campus email allow-list is the ALLOWED_EMAIL_DOMAINS parameter
// (comma-separated, default "example.edu"). The CLI prompts for it on first
// deploy, or set it in functions/.env. Keep it in sync with
// CampusConfig.allowedEmailDomains and the isCampusEmail() rules helpers.
// ===========================================================================
import * as functions from "firebase-functions";
import { beforeUserCreated, HttpsError as IdentityHttpsError } from "firebase-functions/v2/identity";
import { defineSecret, defineString } from "firebase-functions/params";
import * as admin from "firebase-admin";
import { randomBytes, timingSafeEqual } from "crypto";
import Stripe from "stripe";

admin.initializeApp();
const db = admin.firestore();

// ---------------------------------------------------------------------------
// Configuration
// ---------------------------------------------------------------------------
// Stripe secret key, stored in Google Cloud Secret Manager:
//   firebase functions:secrets:set STRIPE_SECRET_KEY
const STRIPE_SECRET_KEY = defineSecret("STRIPE_SECRET_KEY");

// Comma-separated list of allowed university email domains. Subdomains of an
// entry are accepted too (cs.example.edu matches example.edu).
const ALLOWED_EMAIL_DOMAINS = defineString("ALLOWED_EMAIL_DOMAINS", {
  default: "example.edu",
  description: "Comma-separated university email domains allowed to sign up",
});

// Stripe API version pinned for every request. The installed stripe-node
// typings only advertise their own default version, so the pinned value is
// cast; Stripe accepts any valid version string at runtime.
const STRIPE_API_VERSION =
  "2024-06-20" as unknown as Stripe.StripeConfig["apiVersion"];

const Constants = {
  platformFeePercent: 0.05,
  escrowExpirationDays: 7,
  // How long a buyer has to complete the PaymentSheet before the reservation
  // on the listing is released again.
  pendingPaymentMinutes: 30,
  minimumOfferPercent: 0.6,
  minChargeCents: 50,          // Stripe's USD minimum
  maxChargeCents: 1_000_000,   // $10,000 sanity cap
};

// Convenience: every function that touches Stripe declares the secret.
const stripeRunWith = { secrets: [STRIPE_SECRET_KEY] };

function stripeClient(): Stripe {
  return new Stripe(STRIPE_SECRET_KEY.value(), { apiVersion: STRIPE_API_VERSION });
}

// ── Helpers ────────────────────────────────────────────────────────────────
function requireAuth(context: functions.https.CallableContext): string {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "Must be signed in");
  }
  if (!context.auth.token.email_verified) {
    throw new functions.https.HttpsError("failed-precondition", "Email not verified");
  }
  if (!isAllowedEmail(context.auth.token.email)) {
    throw new functions.https.HttpsError("permission-denied", "Campus email required");
  }
  return context.auth.uid;
}

function requireString(value: unknown, name: string): string {
  if (typeof value !== "string" || value.length === 0 || value.length > 200 || value.includes("/")) {
    throw new functions.https.HttpsError("invalid-argument", `Invalid ${name}`);
  }
  return value;
}

function allowedDomains(): string[] {
  return ALLOWED_EMAIL_DOMAINS.value()
    .split(",")
    .map((d) => d.trim().toLowerCase())
    .filter((d) => d.length > 0);
}

function isAllowedEmail(email: string | undefined | null): boolean {
  if (!email) return false;
  const at = email.lastIndexOf("@");
  if (at < 1) return false;
  const domain = email.slice(at + 1).toLowerCase();
  return allowedDomains().some((d) => domain === d || domain.endsWith(`.${d}`));
}

// Private, owner-only profile data (FCM token, Stripe account id) lives in
// profiles/{uid}/private/account. The public profile doc holds only fields
// that are safe for every verified user to read.
function privateAccountRef(uid: string) {
  return db.collection("profiles").doc(uid).collection("private").doc("account");
}

// Returns the user's Stripe Connect account id. Older profiles stored it on
// the public profile document; move it into the private doc when found.
async function getStripeAccountId(uid: string): Promise<string | undefined> {
  const privSnap = await privateAccountRef(uid).get();
  const fromPrivate = privSnap.data()?.stripeConnectAccountId as string | undefined;
  if (fromPrivate) return fromPrivate;

  const profileRef = db.collection("profiles").doc(uid);
  const legacy = (await profileRef.get()).data()?.stripeConnectAccountId as string | undefined;
  if (legacy) {
    await privateAccountRef(uid).set({ stripeConnectAccountId: legacy }, { merge: true });
    await profileRef.update({ stripeConnectAccountId: admin.firestore.FieldValue.delete() });
  }
  return legacy;
}

function newPickupToken(): string {
  return randomBytes(32).toString("base64url");
}

function tokensMatch(a: string, b: string): boolean {
  const ab = Buffer.from(a);
  const bb = Buffer.from(b);
  return ab.length === bb.length && timingSafeEqual(ab, bb);
}

// The pickup secret for a transaction. Stored outside the transaction doc
// (which the buyer can read) in a subcollection that rules never expose.
function pickupSecretRef(transactionId: string) {
  return db.collection("transactions").doc(transactionId).collection("secrets").doc("pickup");
}

// ══════════════════════════════════════════════════════════════════════════
// CAMPUS EMAIL ENFORCEMENT (Auth blocking function)
// ══════════════════════════════════════════════════════════════════════════
// Requires Firebase Authentication with Identity Platform. Rejects sign-ups
// whose email is not on an allowed university domain, so the restriction
// does not depend on the app's own check.
export const enforceCampusEmail = beforeUserCreated((event) => {
  const email = event.data.email;
  if (!isAllowedEmail(email)) {
    throw new IdentityHttpsError(
      "invalid-argument",
      "Sign up with your university email address."
    );
  }
  return;
});

// ══════════════════════════════════════════════════════════════════════════
// STRIPE CONNECT
// ══════════════════════════════════════════════════════════════════════════

export const createConnectAccount = functions
  .runWith(stripeRunWith)
  .https.onCall(async (_data, context) => {
    const uid    = requireAuth(context);
    const stripe = stripeClient();

    const existing = await getStripeAccountId(uid);
    if (existing) return { accountId: existing };

    const account = await stripe.accounts.create({
      type: "express",
      // Use the verified address from the ID token, never a client-supplied one.
      email: context.auth?.token.email,
      // Both capabilities are required for destination charges on a marketplace:
      //   card_payments — lets the account accept card payments routed through the platform
      //   transfers      — lets the platform pay out to the connected account
      capabilities: {
        card_payments: { requested: true },
        transfers:     { requested: true },
      },
      business_type: "individual",
      settings: { payouts: { schedule: { interval: "daily" } } },
      metadata: { uid },
    }, { idempotencyKey: `connect_account_${uid}` });

    await privateAccountRef(uid).set({ stripeConnectAccountId: account.id }, { merge: true });
    return { accountId: account.id };
  });

export const getConnectOnboardingLink = functions
  .runWith(stripeRunWith)
  .https.onCall(async (_data, context) => {
    const uid    = requireAuth(context);
    const stripe = stripeClient();

    const stripeConnectAccountId = await getStripeAccountId(uid);
    if (!stripeConnectAccountId) {
      throw new functions.https.HttpsError(
        "not-found",
        "No Connect account. Call createConnectAccount first."
      );
    }

    const link = await stripe.accountLinks.create({
      account: stripeConnectAccountId,
      refresh_url: "dormr://stripe/refresh",
      return_url:  "dormr://stripe/return",
      type: "account_onboarding",
    });

    return { url: link.url };
  });

export const checkConnectStatus = functions
  .runWith(stripeRunWith)
  .https.onCall(async (_data, context) => {
    const uid    = requireAuth(context);
    const stripe = stripeClient();

    const stripeConnectAccountId = await getStripeAccountId(uid);
    if (!stripeConnectAccountId) return { complete: false };

    const account  = await stripe.accounts.retrieve(stripeConnectAccountId);
    const complete = Boolean(
      account.details_submitted &&
      account.charges_enabled &&
      !account.requirements?.currently_due?.length
    );

    // stripeOnboardingComplete is server-owned: rules forbid clients from writing it.
    await db.collection("profiles").doc(uid).update({ stripeOnboardingComplete: complete });

    return { complete };
  });

// ══════════════════════════════════════════════════════════════════════════
// PAYMENTS — ESCROW MODEL
// ══════════════════════════════════════════════════════════════════════════
// Lifecycle: pending_payment → escrow → captured
//                     ↘ cancelled / expired ↙
//
// Pickup handshake: a random pickup secret is generated per transaction and
// stored in transactions/{id}/secrets/pickup, which clients cannot read. Only
// the seller can fetch it (getPickupCode) and show it as a QR code. The buyer
// scans it at the meetup and calls capturePayment with the scanned value, so
// the buyer can only release payment while physically with the seller, and
// the seller can never capture on their own.

export const createPaymentIntent = functions
  .runWith(stripeRunWith)
  .https.onCall(async (data, context) => {
    const buyerId   = requireAuth(context);
    const stripe    = stripeClient();
    const listingId = requireString(data?.listingId, "listingId");
    const offerId   = data?.offerId == null ? undefined : requireString(data.offerId, "offerId");

    const listingRef  = db.collection("listings").doc(listingId);
    const listingSnap = await listingRef.get();
    if (!listingSnap.exists) {
      throw new functions.https.HttpsError("not-found", "Listing not found");
    }
    const listing = listingSnap.data()!;
    if (listing.listingType !== "marketplace") {
      throw new functions.https.HttpsError("failed-precondition", "This listing cannot be purchased");
    }
    if (listing.status !== "active") {
      throw new functions.https.HttpsError("failed-precondition", "Listing is no longer available");
    }
    if (listing.sellerId === buyerId) {
      throw new functions.https.HttpsError("failed-precondition", "You cannot buy your own listing");
    }
    if (typeof listing.price !== "number" || !isFinite(listing.price) || listing.price <= 0) {
      throw new functions.https.HttpsError("failed-precondition", "Listing has no valid price");
    }

    const sellerProfile = (await db.collection("profiles").doc(listing.sellerId).get()).data();
    const sellerAccountId = await getStripeAccountId(listing.sellerId);
    if (!sellerAccountId) {
      throw new functions.https.HttpsError("failed-precondition", "Seller has not set up payments yet");
    }
    if (!sellerProfile?.stripeOnboardingComplete) {
      throw new functions.https.HttpsError("failed-precondition", "Seller has not completed payment setup");
    }

    // The amount always comes from server-side data: the listing price, or an
    // offer the seller accepted for exactly this listing and this buyer.
    let amount: number = listing.price;
    if (offerId) {
      const offer = (await db.collection("offers").doc(offerId).get()).data();
      if (!offer ||
          offer.listingId !== listingId ||
          offer.buyerId   !== buyerId ||
          offer.sellerId  !== listing.sellerId ||
          offer.status    !== "accepted") {
        throw new functions.https.HttpsError("failed-precondition", "Offer not accepted");
      }
      if (typeof offer.amount !== "number" || !isFinite(offer.amount) ||
          offer.amount > listing.price ||
          offer.amount < listing.price * Constants.minimumOfferPercent) {
        throw new functions.https.HttpsError("failed-precondition", "Offer amount is not valid");
      }
      amount = offer.amount;
    }

    const amountCents = Math.round(amount * 100);
    if (amountCents < Constants.minChargeCents || amountCents > Constants.maxChargeCents) {
      throw new functions.https.HttpsError("failed-precondition", "Amount out of range");
    }
    const platformFeeCents = Math.round(amountCents * Constants.platformFeePercent);

    const txRef = db.collection("transactions").doc();

    // Destination charge model:
    //   - The PaymentIntent is created on the platform account.
    //   - `transfer_data.destination` routes the funds (minus application_fee_amount)
    //     to the seller's connected Express account after capture.
    //   - `capture_method: "manual"` authorises but does NOT charge the card yet;
    //     the actual charge happens only after the buyer scans the seller's QR code.
    const paymentIntent = await stripe.paymentIntents.create({
      amount: amountCents,
      currency: "usd",
      capture_method: "manual",   // escrow: authorise now, charge on pickup
      automatic_payment_methods: { enabled: true, allow_redirects: "never" },
      application_fee_amount: platformFeeCents,
      transfer_data: { destination: sellerAccountId },
      metadata: {
        transactionId: txRef.id,
        listingId,
        buyerId,
        sellerId: listing.sellerId,
        offerId:  offerId ?? "",
        platform: "dormr_ios",
      },
    });

    // Reserve the listing atomically so two buyers cannot both pay for it.
    try {
      await db.runTransaction(async (t) => {
        const fresh = await t.get(listingRef);
        if (fresh.data()?.status !== "active") {
          throw new functions.https.HttpsError("failed-precondition", "Listing is no longer available");
        }
        t.set(txRef, {
          id: txRef.id,
          listingId,
          buyerId,
          sellerId: listing.sellerId,
          offerId: offerId ?? null,
          amount: amountCents / 100,
          stripePaymentIntentId: paymentIntent.id,
          status: "pending_payment",
          createdAt: admin.firestore.FieldValue.serverTimestamp(),
          expiresAt: admin.firestore.Timestamp.fromMillis(
            Date.now() + Constants.pendingPaymentMinutes * 60_000
          ),
        });
        t.set(pickupSecretRef(txRef.id), { token: newPickupToken() });
        t.update(listingRef, { status: "reserved" });
      });
    } catch (err) {
      try { await stripe.paymentIntents.cancel(paymentIntent.id); } catch { /* ignore */ }
      throw err;
    }

    // The pickup secret is deliberately NOT returned to the buyer.
    return {
      clientSecret:  paymentIntent.client_secret,
      transactionId: txRef.id,
    };
  });

// The client calls this after PaymentSheet reports success. The server
// confirms with Stripe that the card is actually authorised before moving the
// transaction to "escrow"; the client's word alone is never trusted.
export const markPaymentEscrowed = functions
  .runWith(stripeRunWith)
  .https.onCall(async (data, context) => {
    const uid           = requireAuth(context);
    const stripe        = stripeClient();
    const transactionId = requireString(data?.transactionId, "transactionId");

    const txRef = db.collection("transactions").doc(transactionId);
    const tx    = (await txRef.get()).data();
    if (!tx) throw new functions.https.HttpsError("not-found", "Transaction not found");
    if (tx.buyerId !== uid) {
      throw new functions.https.HttpsError("permission-denied", "Not your transaction");
    }
    if (tx.status === "escrow") return { success: true };   // idempotent retry
    if (tx.status !== "pending_payment") {
      throw new functions.https.HttpsError("failed-precondition", `Transaction is ${tx.status}`);
    }

    const pi = await stripe.paymentIntents.retrieve(tx.stripePaymentIntentId);
    if (pi.status !== "requires_capture" ||
        pi.amount !== Math.round(tx.amount * 100) ||
        pi.metadata?.transactionId !== transactionId) {
      throw new functions.https.HttpsError("failed-precondition", "Payment has not been authorised");
    }

    await db.runTransaction(async (t) => {
      const fresh = (await t.get(txRef)).data();
      if (fresh?.status !== "pending_payment") {
        throw new functions.https.HttpsError("failed-precondition", "Transaction changed, try again");
      }
      t.update(txRef, {
        status: "escrow",
        escrowedAt: admin.firestore.FieldValue.serverTimestamp(),
        expiresAt: admin.firestore.Timestamp.fromMillis(
          Date.now() + Constants.escrowExpirationDays * 86_400_000
        ),
      });
    });
    return { success: true };
  });

// Seller-only: returns the pickup secret to display as a QR code.
export const getPickupCode = functions.https.onCall(async (data, context) => {
  const uid           = requireAuth(context);
  const transactionId = requireString(data?.transactionId, "transactionId");

  const tx = (await db.collection("transactions").doc(transactionId).get()).data();
  if (!tx) throw new functions.https.HttpsError("not-found", "Transaction not found");
  if (tx.sellerId !== uid) {
    throw new functions.https.HttpsError("permission-denied", "Only the seller can show the pickup code");
  }
  if (tx.status !== "escrow") {
    throw new functions.https.HttpsError("failed-precondition", "Payment is not in escrow");
  }
  const secret = (await pickupSecretRef(transactionId).get()).data();
  if (!secret?.token) {
    throw new functions.https.HttpsError("not-found", "No pickup code for this transaction");
  }
  return { transactionId, pickupCode: secret.token };
});

// Buyer-only: called with the pickup code scanned from the seller's screen.
export const capturePayment = functions
  .runWith(stripeRunWith)
  .https.onCall(async (data, context) => {
    const buyerId       = requireAuth(context);
    const stripe        = stripeClient();
    const transactionId = requireString(data?.transactionId, "transactionId");
    const pickupCode    = data?.pickupCode;
    if (typeof pickupCode !== "string" || pickupCode.length === 0 || pickupCode.length > 200) {
      throw new functions.https.HttpsError("invalid-argument", "Invalid pickup code");
    }

    const txRef = db.collection("transactions").doc(transactionId);

    // Claim the transaction atomically ("capturing") so concurrent calls,
    // cancellation and expiry cannot race the capture.
    const tx = await db.runTransaction(async (t) => {
      const snap   = await t.get(txRef);
      const secret = await t.get(pickupSecretRef(transactionId));
      const d = snap.data();
      if (!d || d.buyerId !== buyerId) {
        throw new functions.https.HttpsError("not-found", "No matching escrow transaction found");
      }
      if (d.status !== "escrow") {
        throw new functions.https.HttpsError("failed-precondition", `Transaction is ${d.status}`);
      }
      if (d.expiresAt.toMillis() < Date.now()) {
        throw new functions.https.HttpsError("deadline-exceeded", "Transaction has expired");
      }
      const expected = secret.data()?.token;
      if (typeof expected !== "string" || !tokensMatch(expected, pickupCode)) {
        throw new functions.https.HttpsError("permission-denied", "Pickup code does not match");
      }
      t.update(txRef, { status: "capturing" });
      return d;
    });

    try {
      await stripe.paymentIntents.capture(
        tx.stripePaymentIntentId, {}, { idempotencyKey: `capture_${transactionId}` }
      );
    } catch (err) {
      await txRef.update({ status: "escrow" });
      functions.logger.error("Capture failed", { transactionId, err });
      throw new functions.https.HttpsError("internal", "Could not capture payment");
    }

    const batch = db.batch();
    batch.update(txRef, {
      status:     "captured",
      capturedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    batch.delete(pickupSecretRef(transactionId));
    batch.update(db.collection("listings").doc(tx.listingId), { status: "sold" });
    batch.set(db.collection("notifications_log").doc(), {
      userId:    tx.sellerId,
      type:      "payment_captured",
      title:     "Payment released!",
      body:      "Your item was picked up and payment has been sent to your account.",
      data:      { transactionId },
      read:      false,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    await batch.commit();

    return { success: true };
  });

export const cancelTransaction = functions
  .runWith(stripeRunWith)
  .https.onCall(async (data, context) => {
    const uid           = requireAuth(context);
    const stripe        = stripeClient();
    const transactionId = requireString(data?.transactionId, "transactionId");

    const txRef = db.collection("transactions").doc(transactionId);
    const tx = await db.runTransaction(async (t) => {
      const d = (await t.get(txRef)).data();
      if (!d) throw new functions.https.HttpsError("not-found", "Transaction not found");
      if (d.buyerId !== uid && d.sellerId !== uid) {
        throw new functions.https.HttpsError("permission-denied", "Not your transaction");
      }
      if (!["escrow", "pending_payment"].includes(d.status)) {
        throw new functions.https.HttpsError(
          "failed-precondition",
          `Cannot cancel transaction in status: ${d.status}`
        );
      }
      t.update(txRef, { status: "cancelled", cancelledBy: uid });
      return d;
    });

    try {
      await stripe.paymentIntents.cancel(tx.stripePaymentIntentId);
    } catch { /* Already cancelled or not capturable */ }

    const batch = db.batch();
    batch.delete(pickupSecretRef(transactionId));
    batch.update(db.collection("listings").doc(tx.listingId), { status: "active" });
    await batch.commit();

    return { success: true };
  });

// ══════════════════════════════════════════════════════════════════════════
// REVIEWS
// ══════════════════════════════════════════════════════════════════════════
// rating / reviewCount on the public profile are server-owned. Rules make sure
// a review is tied to a captured transaction the reviewer took part in.
export const onReviewCreated = functions.firestore
  .document("reviews/{reviewId}")
  .onCreate(async (snap) => {
    const revieweeId = snap.data().revieweeId;
    if (typeof revieweeId !== "string" || revieweeId.length === 0) return;

    const reviews = await db.collection("reviews").where("revieweeId", "==", revieweeId).get();
    const ratings = reviews.docs
      .map((d) => d.data().rating)
      .filter((r): r is number => Number.isInteger(r) && r >= 1 && r <= 5);
    const avg = ratings.length ? ratings.reduce((a, b) => a + b, 0) / ratings.length : 0;

    const profileRef = db.collection("profiles").doc(revieweeId);
    if (!(await profileRef.get()).exists) return;   // account was deleted
    await profileRef.update({ rating: avg, reviewCount: ratings.length });
  });

// ══════════════════════════════════════════════════════════════════════════
// ACCOUNT DELETION
// ══════════════════════════════════════════════════════════════════════════

export const deleteUserAccount = functions
  .runWith(stripeRunWith)
  .https.onCall(async (_data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Must be signed in");
    }
    const uid    = context.auth.uid;
    const stripe = stripeClient();

    // 1. Cancel open transactions (authorised or awaiting payment)
    const open = ["escrow", "pending_payment"];
    const asBuyer  = await db.collection("transactions")
      .where("buyerId",  "==", uid).where("status", "in", open).get();
    const asSeller = await db.collection("transactions")
      .where("sellerId", "==", uid).where("status", "in", open).get();

    for (const doc of [...asBuyer.docs, ...asSeller.docs]) {
      const tx = doc.data();
      try { await stripe.paymentIntents.cancel(tx.stripePaymentIntentId); } catch { /* ok */ }
      const batch = db.batch();
      batch.update(doc.ref, { status: "cancelled" });
      batch.delete(pickupSecretRef(doc.id));
      if (tx.buyerId === uid) {
        // Put the other seller's item back on the market.
        batch.update(db.collection("listings").doc(tx.listingId), { status: "active" });
      }
      await batch.commit();
    }

    // 2. Soft-delete listings
    const listingsSnap = await db.collection("listings").where("sellerId", "==", uid).get();
    const batch1 = db.batch();
    listingsSnap.docs.forEach(d => batch1.update(d.ref, { status: "deleted" }));
    await batch1.commit();

    // 3. Delete Firestore user data
    const batch2 = db.batch();
    batch2.delete(privateAccountRef(uid));
    batch2.delete(db.collection("profiles").doc(uid));
    const buyerOffers = await db.collection("offers").where("buyerId", "==", uid).get();
    buyerOffers.docs.forEach(d => batch2.delete(d.ref));
    await batch2.commit();

    // 4. Delete Storage files (profile photo and listing images)
    for (const prefix of [`users/${uid}/`, `listings/${uid}/`]) {
      try {
        await admin.storage().bucket().deleteFiles({ prefix });
      } catch { /* ignore — may not exist */ }
    }

    // 5. Delete Auth user last
    await admin.auth().deleteUser(uid);

    return { success: true };
  });

// ══════════════════════════════════════════════════════════════════════════
// SCHEDULED JOBS
// ══════════════════════════════════════════════════════════════════════════

export const expireFreeItems = functions.pubsub
  .schedule("every 30 minutes")
  .onRun(async () => {
    const cutoff = admin.firestore.Timestamp.fromDate(
      new Date(Date.now() - 24 * 3600 * 1000)
    );
    const snap = await db.collection("listings")
      .where("listingType", "==", "free")
      .where("status",      "==", "claimed")
      .where("claimedAt",   "<",  cutoff)
      .get();
    const batch = db.batch();
    snap.docs.forEach(d => batch.update(d.ref, { status: "archived" }));
    await batch.commit();
    functions.logger.info(`Archived ${snap.size} expired free items`);
  });

export const expireTransactions = functions
  .runWith({ secrets: [STRIPE_SECRET_KEY] })
  .pubsub.schedule("every 15 minutes")
  .onRun(async () => {
    const now    = admin.firestore.Timestamp.now();
    const stripe = stripeClient();

    // Abandoned checkouts: release the reservation. If the card did get
    // authorised but the app never called markPaymentEscrowed, promote the
    // transaction to escrow instead of voiding the buyer's payment.
    const pending = await db.collection("transactions")
      .where("status",    "==", "pending_payment")
      .where("expiresAt", "<=", now)
      .get();
    for (const doc of pending.docs) {
      const tx = doc.data();
      let piStatus: string | undefined;
      try {
        piStatus = (await stripe.paymentIntents.retrieve(tx.stripePaymentIntentId)).status;
      } catch { /* treat as not authorised */ }

      if (piStatus === "requires_capture") {
        await doc.ref.update({
          status: "escrow",
          escrowedAt: admin.firestore.FieldValue.serverTimestamp(),
          expiresAt: admin.firestore.Timestamp.fromMillis(
            Date.now() + Constants.escrowExpirationDays * 86_400_000
          ),
        });
        continue;
      }
      try { await stripe.paymentIntents.cancel(tx.stripePaymentIntentId); } catch { /* ok */ }
      const batch = db.batch();
      batch.update(doc.ref, { status: "expired" });
      batch.delete(pickupSecretRef(doc.id));
      batch.update(db.collection("listings").doc(tx.listingId), { status: "active" });
      await batch.commit();
    }

    const snap = await db.collection("transactions")
      .where("status",    "==", "escrow")
      .where("expiresAt", "<=", now)
      .get();

    for (const doc of snap.docs) {
      const tx = doc.data();
      try { await stripe.paymentIntents.cancel(tx.stripePaymentIntentId); } catch { /* ok */ }
      const batch = db.batch();
      batch.update(doc.ref, { status: "expired" });
      batch.delete(pickupSecretRef(doc.id));
      batch.update(db.collection("listings").doc(tx.listingId), { status: "active" });
      batch.set(db.collection("notifications_log").doc(), {
        userId:    tx.buyerId,
        type:      "transaction_expired",
        title:     "Pickup window expired",
        body:      "The 7-day pickup window passed. The listing is back on the market.",
        data:      { transactionId: doc.id },
        read:      false,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      batch.set(db.collection("notifications_log").doc(), {
        userId:    tx.sellerId,
        type:      "transaction_expired",
        title:     "Pickup window expired",
        body:      "A buyer didn't complete the pickup. Your listing is active again.",
        data:      { transactionId: doc.id },
        read:      false,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      await batch.commit();
    }
    functions.logger.info(
      `Released ${pending.size} abandoned checkouts, expired ${snap.size} escrows`
    );
  });

export const sendHappeningReminders = functions.pubsub
  .schedule("every 5 minutes")
  .onRun(async () => {
    const now         = new Date();
    const windowStart = admin.firestore.Timestamp.fromDate(new Date(now.getTime() + 29 * 60_000));
    const windowEnd   = admin.firestore.Timestamp.fromDate(new Date(now.getTime() + 34 * 60_000));

    const happenings = await db.collection("listings")
      .where("listingType",   "==", "experience")
      .where("status",        "==", "active")
      .where("happeningDate", ">=", windowStart)
      .where("happeningDate", "<=", windowEnd)
      .get();

    for (const doc of happenings.docs) {
      const happening = doc.data();
      const subsSnap  = await db
        .collection("happenings_notify").doc(doc.id)
        .collection("subscribers").get();

      const tokens: string[] = subsSnap.docs
        .map(s => s.data().fcmToken)
        .filter(Boolean);

      if (tokens.length === 0) continue;

      for (let i = 0; i < tokens.length; i += 500) {
        await admin.messaging().sendEachForMulticast({
          tokens: tokens.slice(i, i + 500),
          notification: {
            title: "Starting soon!",
            body:  `${happening.title} starts in ~30 minutes`,
          },
          data: { listingId: doc.id, type: "happening_reminder" },
        });
      }
    }
  });
