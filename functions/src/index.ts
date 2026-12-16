// ===========================================================================
// Dormr Cloud Functions
// ---------------------------------------------------------------------------
// Stripe Connect onboarding, escrow-style payments (authorise on purchase,
// capture when the buyer scans the seller's QR code at pickup), account
// deletion, and scheduled clean-up / reminder jobs.
//
// Deploy (firebase.json runs `npm run build` as a predeploy step):
//   firebase login
//   firebase use --add                                  # select your project
//   firebase functions:secrets:set STRIPE_SECRET_KEY    # bound by every Stripe fn
//   firebase deploy --only functions,firestore:rules,firestore:indexes,storage
// (Firestore composite indexes can take a few minutes to finish building.)
// ===========================================================================
import * as functions from "firebase-functions";
import { defineSecret } from "firebase-functions/params";
import * as admin from "firebase-admin";
import Stripe from "stripe";

admin.initializeApp();
const db = admin.firestore();

// ---------------------------------------------------------------------------
// Stripe secrets — stored in Google Cloud Secret Manager.
// Set it once with:
//   firebase functions:secrets:set STRIPE_SECRET_KEY
// ---------------------------------------------------------------------------
const STRIPE_SECRET_KEY = defineSecret("STRIPE_SECRET_KEY");

// Stripe API version pinned for every request. The installed stripe-node
// typings only advertise their own default version, so the pinned value is
// cast; Stripe accepts any valid version string at runtime.
const STRIPE_API_VERSION =
  "2024-06-20" as unknown as Stripe.StripeConfig["apiVersion"];

const PLATFORM_FEE_PERCENT = 0.05;

// Convenience: every function that touches Stripe declares the secret.
const stripeRunWith = { secrets: [STRIPE_SECRET_KEY] };

// ── Helpers ────────────────────────────────────────────────────────────────
function requireAuth(context: functions.https.CallableContext): string {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "Must be signed in");
  }
  if (!context.auth.token.email_verified) {
    throw new functions.https.HttpsError("failed-precondition", "Email not verified");
  }
  return context.auth.uid;
}

// ══════════════════════════════════════════════════════════════════════════
// STRIPE CONNECT
// ══════════════════════════════════════════════════════════════════════════

export const createConnectAccount = functions
  .runWith(stripeRunWith)
  .https.onCall(async (data, context) => {
    const uid    = requireAuth(context);
    const stripe = new Stripe(STRIPE_SECRET_KEY.value(), { apiVersion: STRIPE_API_VERSION });

    const profileRef  = db.collection("profiles").doc(uid);
    const profileSnap = await profileRef.get();
    const profile     = profileSnap.data();

    if (profile?.stripeConnectAccountId) {
      return { accountId: profile.stripeConnectAccountId };
    }

    const account = await stripe.accounts.create({
      type: "express",
      email: profile?.email ?? data.email,
      // Both capabilities are required for destination charges on a marketplace:
      //   card_payments — lets the account accept card payments routed through the platform
      //   transfers      — lets the platform pay out to the connected account
      capabilities: {
        card_payments: { requested: true },
        transfers:     { requested: true },
      },
      business_type: "individual",
      settings: { payouts: { schedule: { interval: "daily" } } },
    });

    await profileRef.update({ stripeConnectAccountId: account.id });
    return { accountId: account.id };
  });

export const getConnectOnboardingLink = functions
  .runWith(stripeRunWith)
  .https.onCall(async (_data, context) => {
    const uid    = requireAuth(context);
    const stripe = new Stripe(STRIPE_SECRET_KEY.value(), { apiVersion: STRIPE_API_VERSION });

    const profileSnap = await db.collection("profiles").doc(uid).get();
    const { stripeConnectAccountId } = profileSnap.data() ?? {};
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
    const stripe = new Stripe(STRIPE_SECRET_KEY.value(), { apiVersion: STRIPE_API_VERSION });

    const profileSnap = await db.collection("profiles").doc(uid).get();
    const { stripeConnectAccountId } = profileSnap.data() ?? {};
    if (!stripeConnectAccountId) return { complete: false };

    const account  = await stripe.accounts.retrieve(stripeConnectAccountId);
    const complete =
      account.details_submitted &&
      !account.requirements?.currently_due?.length;

    if (complete) {
      await db.collection("profiles").doc(uid).update({ stripeOnboardingComplete: true });
    }

    return { complete };
  });

// ══════════════════════════════════════════════════════════════════════════
// PAYMENTS — ESCROW MODEL
// ══════════════════════════════════════════════════════════════════════════

export const createPaymentIntent = functions
  .runWith(stripeRunWith)
  .https.onCall(async (data, context) => {
    const buyerId = requireAuth(context);
    const stripe  = new Stripe(STRIPE_SECRET_KEY.value(), { apiVersion: STRIPE_API_VERSION });

    const { listingId, offerId } = data as { listingId: string; offerId?: string };

    const [listingSnap, sellerProfileSnap] = await Promise.all([
      db.collection("listings").doc(listingId).get(),
      (async () => {
        const l = await db.collection("listings").doc(listingId).get();
        return db.collection("profiles").doc(l.data()!.sellerId).get();
      })(),
    ]);

    if (!listingSnap.exists) {
      throw new functions.https.HttpsError("not-found", "Listing not found");
    }
    const listing = listingSnap.data()!;
    if (listing.status !== "active") {
      throw new functions.https.HttpsError("failed-precondition", "Listing is no longer available");
    }
    if (listing.sellerId === buyerId) {
      throw new functions.https.HttpsError("failed-precondition", "You cannot buy your own listing");
    }

    const seller = sellerProfileSnap.data()!;
    if (!seller.stripeConnectAccountId) {
      throw new functions.https.HttpsError("failed-precondition", "Seller has not set up payments yet");
    }
    if (!seller.stripeOnboardingComplete) {
      throw new functions.https.HttpsError("failed-precondition", "Seller has not completed payment setup");
    }

    let amountCents: number;
    if (offerId) {
      const offerSnap = await db.collection("offers").doc(offerId).get();
      const offer     = offerSnap.data();
      if (!offer || offer.status !== "accepted") {
        throw new functions.https.HttpsError("failed-precondition", "Offer not accepted");
      }
      amountCents = Math.round(offer.amount * 100);
    } else {
      amountCents = Math.round(listing.price * 100);
    }

    const platformFeeCents = Math.round(amountCents * PLATFORM_FEE_PERCENT);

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
      transfer_data: { destination: seller.stripeConnectAccountId },
      metadata: {
        listingId,
        buyerId,
        sellerId: listing.sellerId,
        offerId:  offerId ?? "",
        platform: "dormr_ios",
      },
    });

    const qrToken  = `${listingId}_${buyerId}_${Date.now()}_${Math.random().toString(36).slice(2)}`;
    const expiresAt = admin.firestore.Timestamp.fromDate(
      new Date(Date.now() + Constants.escrowExpirationDays * 86_400_000)
    );

    const txRef = db.collection("transactions").doc();
    await txRef.set({
      id: txRef.id,
      listingId,
      buyerId,
      sellerId: listing.sellerId,
      amount: amountCents / 100,
      stripePaymentIntentId: paymentIntent.id,
      status: "pending_payment",
      qrToken,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
      expiresAt,
    });

    await db.collection("listings").doc(listingId).update({ status: "reserved" });

    return {
      clientSecret:  paymentIntent.client_secret,
      transactionId: txRef.id,
      qrToken,
    };
  });

// Escrow lifecycle: pending_payment → escrow → captured.
// The client calls this only AFTER Stripe confirms the card authorisation
// from createPaymentIntent succeeded, flipping the transaction to "escrow"
// so funds are held (authorised, not charged) until the buyer scans the
// seller's QR code and capturePayment() releases them.
export const markPaymentEscrowed = functions.https.onCall(async (data, context) => {
  requireAuth(context);
  const { transactionId } = data as { transactionId: string };
  await db.collection("transactions").doc(transactionId).update({ status: "escrow" });
  return { success: true };
});

export const capturePayment = functions
  .runWith(stripeRunWith)
  .https.onCall(async (data, context) => {
    const buyerId = requireAuth(context);
    const stripe  = new Stripe(STRIPE_SECRET_KEY.value(), { apiVersion: STRIPE_API_VERSION });

    const { qrToken } = data as { qrToken: string };

    const snapshot = await db
      .collection("transactions")
      .where("qrToken", "==", qrToken)
      .where("buyerId", "==", buyerId)
      .where("status", "==", "escrow")
      .limit(1)
      .get();

    if (snapshot.empty) {
      throw new functions.https.HttpsError("not-found", "No matching escrow transaction found");
    }

    const txDoc = snapshot.docs[0];
    const tx    = txDoc.data();

    if (tx.expiresAt.toDate() < new Date()) {
      throw new functions.https.HttpsError("deadline-exceeded", "Transaction has expired");
    }

    await stripe.paymentIntents.capture(tx.stripePaymentIntentId);

    const batch = db.batch();
    batch.update(txDoc.ref, {
      status:     "captured",
      capturedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    batch.update(db.collection("listings").doc(tx.listingId), { status: "sold" });
    batch.set(db.collection("notifications_log").doc(), {
      userId:    tx.sellerId,
      type:      "payment_captured",
      title:     "Payment released!",
      body:      "Your item was picked up and payment has been sent to your account.",
      data:      { transactionId: txDoc.id },
      read:      false,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    await batch.commit();

    return { success: true };
  });

export const cancelTransaction = functions
  .runWith(stripeRunWith)
  .https.onCall(async (data, context) => {
    const uid    = requireAuth(context);
    const stripe = new Stripe(STRIPE_SECRET_KEY.value(), { apiVersion: STRIPE_API_VERSION });

    const { transactionId } = data as { transactionId: string };
    const txSnap = await db.collection("transactions").doc(transactionId).get();
    const tx     = txSnap.data();
    if (!tx) throw new functions.https.HttpsError("not-found", "Transaction not found");

    if (tx.buyerId !== uid && tx.sellerId !== uid) {
      throw new functions.https.HttpsError("permission-denied", "Not your transaction");
    }
    if (!["escrow", "pending_payment"].includes(tx.status)) {
      throw new functions.https.HttpsError(
        "failed-precondition",
        `Cannot cancel transaction in status: ${tx.status}`
      );
    }

    try {
      await stripe.paymentIntents.cancel(tx.stripePaymentIntentId);
    } catch { /* Already cancelled or not capturable */ }

    const batch = db.batch();
    batch.update(txSnap.ref, { status: "cancelled" });
    batch.update(db.collection("listings").doc(tx.listingId), { status: "active" });
    await batch.commit();

    return { success: true };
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
    const stripe = new Stripe(STRIPE_SECRET_KEY.value(), { apiVersion: STRIPE_API_VERSION });

    // 1. Cancel open escrow transactions
    const escrowAsBuyer  = await db.collection("transactions")
      .where("buyerId",  "==", uid).where("status", "==", "escrow").get();
    const escrowAsSeller = await db.collection("transactions")
      .where("sellerId", "==", uid).where("status", "==", "escrow").get();

    for (const doc of [...escrowAsBuyer.docs, ...escrowAsSeller.docs]) {
      try { await stripe.paymentIntents.cancel(doc.data().stripePaymentIntentId); } catch { /* ok */ }
      await doc.ref.update({ status: "cancelled" });
    }

    // 2. Soft-delete listings
    const listingsSnap = await db.collection("listings").where("sellerId", "==", uid).get();
    const batch1 = db.batch();
    listingsSnap.docs.forEach(d => batch1.update(d.ref, { status: "deleted" }));
    await batch1.commit();

    // 3. Delete Firestore user data
    const batch2 = db.batch();
    batch2.delete(db.collection("profiles").doc(uid));
    const buyerOffers = await db.collection("offers").where("buyerId", "==", uid).get();
    buyerOffers.docs.forEach(d => batch2.delete(d.ref));
    await batch2.commit();

    // 4. Delete Storage files
    try {
      await admin.storage().bucket().deleteFiles({ prefix: `users/${uid}/` });
    } catch { /* ignore — may not exist */ }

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
  .pubsub.schedule("every 1 hours")
  .onRun(async () => {
    const now    = admin.firestore.Timestamp.now();
    const stripe = new Stripe(STRIPE_SECRET_KEY.value(), { apiVersion: STRIPE_API_VERSION });

    const snap = await db.collection("transactions")
      .where("status",    "==", "escrow")
      .where("expiresAt", "<=", now)
      .get();

    for (const doc of snap.docs) {
      const tx = doc.data();
      try { await stripe.paymentIntents.cancel(tx.stripePaymentIntentId); } catch { /* ok */ }
      const batch = db.batch();
      batch.update(doc.ref, { status: "expired" });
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
    functions.logger.info(`Expired ${snap.size} transactions`);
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

// ══════════════════════════════════════════════════════════════════════════
// CONSTANTS
// ══════════════════════════════════════════════════════════════════════════
const Constants = { escrowExpirationDays: 7 };
