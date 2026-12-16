import SwiftUI

struct FreeItemsView: View {
    @EnvironmentObject var vm: FreeItemsViewModel
    @EnvironmentObject var authVM: AuthViewModel
    @State private var showCreate = false
    @State private var selectedListing: Listing?

    private let columns = [GridItem(.flexible()), GridItem(.flexible())]

    var body: some View {
        NavigationStack {
            Group {
                if vm.isLoading && vm.listings.isEmpty {
                    ProgressView()
                } else if vm.listings.isEmpty {
                    ContentUnavailableView(
                        "Nothing free right now",
                        systemImage: "gift",
                        description: Text("Check back soon, or post something you no longer need!")
                    )
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 16) {
                            ForEach(vm.listings) { listing in
                                Button {
                                    selectedListing = listing
                                } label: {
                                    FreeItemCard(listing: listing)
                                        .foregroundStyle(.primary)
                                }
                            }
                        }
                        .padding(16)
                    }
                }
            }
            .navigationTitle("Free Items")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showCreate = true } label: {
                        Image(systemName: "plus.circle.fill").font(.title2)
                    }
                }
            }
            .sheet(isPresented: $showCreate) {
                CreateListingView(listingType: .free)
            }
            .navigationDestination(item: $selectedListing) { listing in
                FreeItemDetailView(listing: listing)
            }
            .alert("Error", isPresented: Binding(
                get: { vm.errorMessage != nil },
                set: { if !$0 { vm.errorMessage = nil } }
            )) {
                Button("OK") { vm.errorMessage = nil }
            } message: {
                Text(vm.errorMessage ?? "")
            }
        }
    }
}

private struct FreeItemCard: View {
    let listing: Listing
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            AsyncImage(url: URL(string: listing.imageURLs.first ?? "")) { phase in
                switch phase {
                case .success(let img): img.resizable().scaledToFill()
                default: Rectangle().fill(Color.dormrSecondary)
                    .overlay(Image(systemName: "gift").foregroundStyle(.quaternary))
                }
            }
            .frame(height: 180)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(alignment: .topLeading) {
                Text("FREE")
                    .font(.caption2).fontWeight(.black)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Color.green)
                    .foregroundStyle(.white)
                    .clipShape(Capsule())
                    .padding(8)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(listing.title).font(.subheadline).fontWeight(.semibold).lineLimit(1)
                Label(listing.pickupLocation, systemImage: "mappin")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.top, 8)
        }
    }
}
