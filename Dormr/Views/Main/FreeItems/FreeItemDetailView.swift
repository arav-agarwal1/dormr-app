import SwiftUI
import FirebaseCore

struct FreeItemDetailView: View {
    let listing: Listing
    @EnvironmentObject var authVM: AuthViewModel
    @EnvironmentObject var vm: FreeItemsViewModel
    @State private var isClaiming = false
    @State private var showConfirm = false
    @State private var claimed = false
    @State private var navigateToConversation: Conversation?

    var isMine: Bool { listing.sellerId == authVM.currentUID }
    var alreadyClaimed: Bool { listing.claimedBy == authVM.currentUID }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ListingImagesCarousel(imageURLs: listing.imageURLs)

                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text(listing.title).font(.title2).fontWeight(.bold)
                        Spacer()
                        Text("FREE")
                            .fontWeight(.black).foregroundStyle(.white)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(Color.green)
                            .clipShape(Capsule())
                    }
                    Text(listing.description).foregroundStyle(.secondary)
                    Label(listing.pickupLocation, systemImage: "mappin.and.ellipse")
                    Text("Posted \(listing.createdAt.dateValue().relativeFormatted)")
                        .font(.caption).foregroundStyle(.tertiary)
                }
                .padding(.horizontal)

                if !isMine {
                    Button {
                        showConfirm = true
                    } label: {
                        Group {
                            if isClaiming { ProgressView().tint(.white) }
                            else {
                                Text(alreadyClaimed || claimed ? "Claimed!" : "Claim")
                                    .fontWeight(.semibold)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(alreadyClaimed || claimed ? Color.green : Color.dormrAccent)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    .disabled(isClaiming || alreadyClaimed || listing.status != .active || claimed)
                    .padding(.horizontal)
                }
            }
        }
        .navigationTitle("Free Item")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $navigateToConversation) { conv in
            ChatView(conversation: conv)
        }
        .confirmationDialog(
            "Claim this item?",
            isPresented: $showConfirm,
            titleVisibility: .visible
        ) {
            Button("Yes, I'll pick it up") {
                Task { await claim() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("First to claim gets it. You'll need to pick it up within 24 hours.")
        }
    }

    private func claim() async {
        guard let uid = authVM.currentUID, let profile = authVM.profile else { return }
        isClaiming = true
        defer { isClaiming = false }

        await vm.claimItem(listing, uid: uid)
        guard vm.errorMessage == nil else { return }
        claimed = true

        // Create conversation and send claim card
        guard let listingId = listing.id else { return }
        do {
            let convId = try await FirestoreService.shared.fetchOrCreateConversation(
                listingId: listingId,
                buyerId: uid,
                sellerId: listing.sellerId,
                listing: listing,
                buyerProfile: profile,
                sellerProfile: nil
            )

            let claimMsg = Message(
                id: nil,
                senderId: uid,
                senderName: profile.displayName,
                text: "\(profile.displayName) claimed \(listing.title)",
                createdAt: .init(date: Date()),
                read: false,
                type: .claim,
                offerAmount: nil,
                offerStatus: nil
            )
            try await FirestoreService.shared.sendMessage(conversationId: convId, message: claimMsg)

            if let conv = try await FirestoreService.shared.fetchConversation(id: convId) {
                navigateToConversation = conv
            }
        } catch {
            // Claim succeeded but messaging failed — not critical
        }
    }
}
