import SwiftUI
import FirebaseCore
import StripePaymentSheet

struct ListingDetailView: View {
    let listing: Listing
    @EnvironmentObject var authVM: AuthViewModel
    @StateObject private var vm: ListingDetailViewModel
    @State private var showQRScanner = false
    @State private var showSellerQR = false
    @State private var paymentSheet: PaymentSheet?
    @State private var showPaymentSheet = false
    @State private var navigateToConversation: Conversation?

    init(listing: Listing) {
        self.listing = listing
        _vm = StateObject(wrappedValue: ListingDetailViewModel(listing: listing))
    }

    var isMine: Bool { listing.sellerId == authVM.currentUID }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ListingImagesCarousel(imageURLs: listing.imageURLs)

                VStack(alignment: .leading, spacing: 16) {
                    // Title + price
                    HStack(alignment: .top) {
                        Text(listing.title).font(.title2).fontWeight(.bold)
                        Spacer()
                        if let price = listing.price {
                            Text(price.asCurrency)
                                .font(.title2).fontWeight(.heavy)
                                .foregroundStyle(Color.dormrAccent)
                        }
                    }

                    if let cat = listing.category {
                        Text(cat.rawValue)
                            .font(.caption).fontWeight(.medium)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(Color.dormrSecondary)
                            .clipShape(Capsule())
                    }

                    Text(listing.description).foregroundStyle(.secondary)

                    Divider()

                    // Seller info
                    if let seller = vm.seller {
                        HStack(spacing: 12) {
                            AsyncImage(url: URL(string: seller.profilePhotoURL ?? "")) { phase in
                                switch phase {
                                case .success(let img): img.resizable().scaledToFill()
                                default: Color.dormrSecondary.overlay(Image(systemName: "person.fill").foregroundStyle(.quaternary))
                                }
                            }
                            .frame(width: 44, height: 44)
                            .clipShape(Circle())

                            VStack(alignment: .leading) {
                                Text(seller.displayName).fontWeight(.semibold)
                                if seller.reviewCount > 0 {
                                    Label("\(seller.rating, specifier: "%.1f") (\(seller.reviewCount) reviews)",
                                          systemImage: "star.fill")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }

                    Label(listing.pickupLocation, systemImage: "mappin.and.ellipse")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Text("Posted \(listing.createdAt.dateValue().relativeFormatted)")
                        .font(.caption).foregroundStyle(.tertiary)
                }
                .padding(.horizontal)

                // Transaction status (if in escrow)
                if let tx = vm.transaction {
                    TransactionStatusView(transaction: tx, isBuyer: tx.buyerId == authVM.currentUID,
                                         onScanQR: { showQRScanner = true },
                                         onShowQR: { showSellerQR = true },
                                         onCancel: { Task { await cancelTx(tx) } })
                        .padding(.horizontal)
                }

                // Action buttons
                if !isMine && listing.status == .active && vm.transaction == nil {
                    HStack(spacing: 12) {
                        Button {
                            Task { await openConversation() }
                        } label: {
                            Label("Message", systemImage: "message.fill")
                                .frame(maxWidth: .infinity)
                                .padding()
                                .background(Color.dormrSecondary)
                                .foregroundStyle(.primary)
                                .fontWeight(.semibold)
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                        }

                        Button {
                            Task { await vm.initiatePurchase() }
                        } label: {
                            Group {
                                if vm.isLoading { ProgressView().tint(.white) }
                                else { Text("Buy now") }
                            }
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(Color.dormrAccent)
                            .foregroundStyle(.white)
                            .fontWeight(.semibold)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                    }
                    .padding(.horizontal)
                }
            }
        }
        .navigationTitle(listing.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await vm.load(currentUID: authVM.currentUID ?? "") }
        .sheet(isPresented: $showQRScanner) {
            QRScannerView { payload in
                showQRScanner = false
                Task { await vm.captureViaQR(scannedPayload: payload) }
            }
        }
        .sheet(isPresented: $showSellerQR, onDismiss: { vm.pickupQRPayload = nil }) {
            SellerQRView(payload: vm.pickupQRPayload)
                .task { await vm.loadPickupQR() }
        }
        .navigationDestination(item: $navigateToConversation) { conv in
            ChatView(conversation: conv)
        }
        .onChange(of: vm.paymentIntentResult) { _, result in
            guard let result else { return }
            var config = PaymentSheet.Configuration()
            config.merchantDisplayName = "Dormr Marketplace"
            config.applePay = .init(
                merchantId: Constants.applePayMerchantId,
                merchantCountryCode: "US"
            )
            config.allowsDelayedPaymentMethods = false
            config.primaryButtonColor = UIColor(Color.dormrAccent)
            paymentSheet = PaymentSheet(
                paymentIntentClientSecret: result.clientSecret,
                configuration: config
            )
            showPaymentSheet = true
        }
        .background(
            PaymentSheetPresenter(
                paymentSheet: paymentSheet,
                isPresented: $showPaymentSheet
            ) { result in
                switch result {
                case .completed:
                    if let txId = vm.paymentIntentResult?.transactionId {
                        Task { await vm.onPaymentComplete(transactionId: txId) }
                    }
                case .failed(let error):
                    vm.errorMessage = error.localizedDescription
                case .canceled:
                    break
                }
            }
        )
        .alert("Error", isPresented: Binding(
            get: { vm.errorMessage != nil },
            set: { if !$0 { vm.errorMessage = nil } }
        )) {
            Button("OK") { vm.errorMessage = nil }
        } message: { Text(vm.errorMessage ?? "") }
        .alert("Success", isPresented: Binding(
            get: { vm.successMessage != nil },
            set: { if !$0 { vm.successMessage = nil } }
        )) {
            Button("OK") { vm.successMessage = nil }
        } message: { Text(vm.successMessage ?? "") }
    }

    private func openConversation() async {
        guard let profile = authVM.profile, let buyerId = profile.id,
              let listingId = listing.id else { return }
        do {
            let convId = try await FirestoreService.shared.fetchOrCreateConversation(
                listingId: listingId,
                buyerId: buyerId,
                sellerId: listing.sellerId,
                listing: listing,
                buyerProfile: profile,
                sellerProfile: vm.seller
            )
            if let conv = try await FirestoreService.shared.fetchConversation(id: convId) {
                navigateToConversation = conv
            }
        } catch {
            vm.errorMessage = error.localizedDescription
        }
    }

    private func cancelTx(_ tx: Transaction) async {
        guard let id = tx.id else { return }
        try? await StripeService.shared.cancelTransaction(transactionId: id)
    }
}

// MARK: - Payment sheet presenter
private struct PaymentSheetPresenter: View {
    let paymentSheet: PaymentSheet?
    @Binding var isPresented: Bool
    let onCompletion: (PaymentSheetResult) -> Void

    var body: some View {
        if let sheet = paymentSheet {
            Color.clear
                .paymentSheet(
                    isPresented: $isPresented,
                    paymentSheet: sheet,
                    onCompletion: onCompletion
                )
        }
    }
}

// MARK: - Transaction status
private struct TransactionStatusView: View {
    let transaction: Transaction
    let isBuyer: Bool
    let onScanQR: () -> Void
    let onShowQR: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(statusLabel, systemImage: statusIcon)
                .font(.headline)
                .foregroundStyle(Color.dormrAccent)

            if transaction.status == .escrow {
                if isBuyer {
                    Text("Meet the seller and scan their QR code to complete the handoff.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Button("Scan seller's QR", action: onScanQR)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.dormrAccent)
                        .foregroundStyle(.white)
                        .fontWeight(.semibold)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                } else {
                    Text("Show the buyer your QR code to confirm handoff and release payment.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Button("Show my QR code", action: onShowQR)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.dormrAccent)
                        .foregroundStyle(.white)
                        .fontWeight(.semibold)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                }
                Button("Cancel transaction", action: onCancel)
                    .foregroundStyle(.red)
                    .font(.footnote)
            }
        }
        .padding()
        .background(Color.dormrAccent.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var statusLabel: String {
        switch transaction.status {
        case .escrow: return isBuyer ? "Payment in escrow" : "Awaiting pickup"
        case .captured: return "Transaction complete"
        case .cancelled: return "Transaction cancelled"
        case .expired: return "Transaction expired"
        default: return "Processing payment…"
        }
    }

    private var statusIcon: String {
        switch transaction.status {
        case .escrow: return "lock.shield"
        case .captured: return "checkmark.circle.fill"
        case .cancelled, .expired: return "xmark.circle"
        default: return "clock"
        }
    }
}
