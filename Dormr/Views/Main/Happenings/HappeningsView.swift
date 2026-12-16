import SwiftUI
import FirebaseCore

struct HappeningsView: View {
    @EnvironmentObject var vm: HappeningsViewModel
    @EnvironmentObject var authVM: AuthViewModel
    @State private var showCreate = false
    @State private var selectedListing: Listing?

    var body: some View {
        NavigationStack {
            Group {
                if vm.isLoading && vm.listings.isEmpty {
                    ProgressView()
                } else if vm.listings.isEmpty {
                    ContentUnavailableView(
                        "Nothing happening yet",
                        systemImage: "calendar.badge.plus",
                        description: Text("Post a free event, pop-up, or announcement!")
                    )
                } else {
                    List(vm.listings) { listing in
                        Button {
                            selectedListing = listing
                        } label: {
                            HappeningRowView(listing: listing)
                        }
                        .listRowBackground(Color.dormrBG)
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Happenings")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showCreate = true } label: {
                        Image(systemName: "plus.circle.fill").font(.title2)
                    }
                }
            }
            .sheet(isPresented: $showCreate) {
                CreateListingView(listingType: .experience)
            }
            .navigationDestination(item: $selectedListing) { listing in
                HappeningDetailView(listing: listing)
            }
        }
    }
}

private struct HappeningRowView: View {
    let listing: Listing
    var body: some View {
        HStack(spacing: 14) {
            AsyncImage(url: URL(string: listing.imageURLs.first ?? "")) { phase in
                switch phase {
                case .success(let img): img.resizable().scaledToFill()
                default: Rectangle().fill(Color.dormrSecondary)
                    .overlay(Image(systemName: "calendar").foregroundStyle(.quaternary))
                }
            }
            .frame(width: 70, height: 70)
            .clipShape(RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 4) {
                Text(listing.title).fontWeight(.semibold).lineLimit(2)
                if let date = listing.happeningDate?.dateValue() {
                    Label(date.shortFormatted, systemImage: "clock")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let loc = listing.happeningLocation {
                    Label(loc, systemImage: "mappin")
                        .font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
        }
        .contentShape(Rectangle())
    }
}
