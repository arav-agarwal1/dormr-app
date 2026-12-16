import SwiftUI
import FirebaseCore

struct HappeningDetailView: View {
    let listing: Listing
    @EnvironmentObject var authVM: AuthViewModel
    @State private var isSubscribed = false
    @State private var isLoading = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ListingImagesCarousel(imageURLs: listing.imageURLs)

                VStack(alignment: .leading, spacing: 16) {
                    Text(listing.title).font(.title2).fontWeight(.bold)

                    if let date = listing.happeningDate?.dateValue() {
                        Label(date.shortFormatted, systemImage: "calendar")
                    }
                    if let loc = listing.happeningLocation {
                        Label(loc, systemImage: "mappin.and.ellipse")
                    }
                    Text(listing.description).foregroundStyle(.secondary)
                    Label(listing.pickupLocation, systemImage: "person.fill")
                        .font(.caption).foregroundStyle(.tertiary)
                }
                .padding(.horizontal)

                if listing.sellerId != authVM.currentUID {
                    Button {
                        Task { await toggleNotify() }
                    } label: {
                        Group {
                            if isLoading { ProgressView().tint(.white) }
                            else {
                                Label(
                                    isSubscribed ? "Notifying me" : "Notify Me",
                                    systemImage: isSubscribed ? "bell.fill" : "bell"
                                )
                                .fontWeight(.semibold)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(isSubscribed ? Color.dormrAccent.opacity(0.15) : Color.dormrAccent)
                        .foregroundStyle(isSubscribed ? Color.dormrAccent : .white)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    .padding(.horizontal)
                }
            }
        }
        .navigationTitle("Happening")
        .navigationBarTitleDisplayMode(.inline)
        .task { await checkSubscription() }
    }

    private func checkSubscription() async {
        guard let uid = authVM.currentUID, let id = listing.id else { return }
        isSubscribed = await FirestoreService.shared.isSubscribedToHappening(listingId: id, uid: uid)
    }

    private func toggleNotify() async {
        guard let uid = authVM.currentUID,
              let id = listing.id else { return }
        isLoading = true
        do {
            if isSubscribed {
                try await FirestoreService.shared.unsubscribeFromHappening(listingId: id, uid: uid)
                isSubscribed = false
            } else {
                let token = FCMService.shared.currentToken ?? ""
                try await FirestoreService.shared.subscribeToHappening(listingId: id, uid: uid, fcmToken: token)
                isSubscribed = true
            }
        } catch { /* no-op */ }
        isLoading = false
    }
}
