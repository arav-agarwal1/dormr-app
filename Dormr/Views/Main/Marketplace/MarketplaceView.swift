import SwiftUI

struct MarketplaceView: View {
    @EnvironmentObject var vm: MarketplaceViewModel
    @EnvironmentObject var authVM: AuthViewModel
    @State private var showCreate = false
    @State private var selectedListing: Listing?
    @State private var searchText = ""

    private let columns = [GridItem(.flexible()), GridItem(.flexible())]

    var filtered: [Listing] {
        searchText.isEmpty ? vm.listings
            : vm.listings.filter {
                $0.title.localizedCaseInsensitiveContains(searchText) ||
                $0.description.localizedCaseInsensitiveContains(searchText) ||
                $0.category?.rawValue.localizedCaseInsensitiveContains(searchText) == true
            }
    }

    var body: some View {
        NavigationStack {
            Group {
                if vm.isLoading && vm.listings.isEmpty {
                    ProgressView()
                } else if filtered.isEmpty {
                    ContentUnavailableView(
                        searchText.isEmpty ? "No listings yet" : "No results",
                        systemImage: "tag",
                        description: Text(searchText.isEmpty ? "Be the first to post something!" : "Try a different search.")
                    )
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 16) {
                            ForEach(filtered) { listing in
                                Button {
                                    selectedListing = listing
                                } label: {
                                    ListingCardView(listing: listing)
                                        .foregroundStyle(.primary)
                                }
                            }
                        }
                        .padding(16)
                    }
                }
            }
            .navigationTitle("Marketplace")
            .searchable(text: $searchText, prompt: "Search listings…")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showCreate = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title2)
                    }
                }
            }
            .sheet(isPresented: $showCreate) {
                CreateListingView(listingType: .marketplace)
            }
            .navigationDestination(item: $selectedListing) { listing in
                ListingDetailView(listing: listing)
            }
        }
    }
}
