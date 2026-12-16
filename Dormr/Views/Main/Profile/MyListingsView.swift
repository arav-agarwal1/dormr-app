import SwiftUI

struct MyListingsView: View {
    let listings: [Listing]
    @EnvironmentObject var authVM: AuthViewModel
    @StateObject private var vm = ProfileViewModel()
    @State private var localListings: [Listing]

    init(listings: [Listing]) {
        self.listings = listings
        _localListings = State(initialValue: listings)
    }

    var body: some View {
        Group {
            if localListings.isEmpty {
                ContentUnavailableView(
                    "No listings yet",
                    systemImage: "tag",
                    description: Text("Post something to get started.")
                )
            } else {
                List {
                    ForEach(localListings) { listing in
                        NavigationLink(destination: ListingDetailView(listing: listing)) {
                            HStack(spacing: 12) {
                                AsyncImage(url: URL(string: listing.imageURLs.first ?? "")) { phase in
                                    switch phase {
                                    case .success(let img): img.resizable().scaledToFill()
                                    default: Color.dormrSecondary
                                    }
                                }
                                .frame(width: 56, height: 56)
                                .clipShape(RoundedRectangle(cornerRadius: 8))

                                VStack(alignment: .leading, spacing: 4) {
                                    Text(listing.title).fontWeight(.medium).lineLimit(1)
                                    HStack {
                                        StatusBadge(status: listing.status)
                                        if let price = listing.price {
                                            Text(price.asCurrency).foregroundStyle(Color.dormrAccent)
                                        }
                                    }
                                }
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button("Delete", role: .destructive) {
                                Task { await delete(listing) }
                            }
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("My Listings")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func delete(_ listing: Listing) async {
        await vm.deleteListing(listing)
        localListings.removeAll { $0.id == listing.id }
    }
}

struct StatusBadge: View {
    let status: Listing.ListingStatus
    var body: some View {
        Text(status.rawValue.capitalized)
            .font(.caption2).fontWeight(.semibold)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(statusColor.opacity(0.15))
            .foregroundStyle(statusColor)
            .clipShape(Capsule())
    }
    private var statusColor: Color {
        switch status {
        case .active:            return .green
        case .reserved:          return .yellow
        case .sold:              return .blue
        case .claimed:           return .orange
        case .archived, .deleted: return .gray
        }
    }
}
