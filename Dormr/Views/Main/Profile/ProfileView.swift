import SwiftUI
import FirebaseCore

struct ProfileView: View {
    @EnvironmentObject var authVM: AuthViewModel
    @StateObject private var vm = ProfileViewModel()
    @State private var showEdit = false
    @State private var showSettings = false
    @State private var selectedTab: ProfileTab = .selling
    @State private var selectedListing: Listing?
    @State private var listingToDelete: Listing?
    @State private var showDeleteConfirm = false

    enum ProfileTab: String, CaseIterable, Identifiable {
        case selling, sold, reviews
        var id: String { rawValue }
        var label: String {
            switch self {
            case .selling: return "Selling"
            case .sold:    return "Sold"
            case .reviews: return "Reviews"
            }
        }
        var icon: String {
            switch self {
            case .selling: return "square.grid.2x2.fill"
            case .sold:    return "checkmark.seal.fill"
            case .reviews: return "star.fill"
            }
        }
    }

    private var activeListings: [Listing] {
        vm.myListings.filter { $0.status == .active || $0.status == .reserved }
    }
    private var soldListings: [Listing] {
        vm.myListings.filter { $0.status == .sold || $0.status == .claimed }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                // pinnedViews keeps the tab bar docked to the top as the listing grid scrolls under it.
                LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                    ProfileHeader(
                        profile: authVM.profile,
                        listingsCount: activeListings.count,
                        soldCount: soldListings.count,
                        rating: authVM.profile?.rating ?? 0,
                        reviewCount: authVM.profile?.reviewCount ?? 0,
                        onEdit: { showEdit = true }
                    )

                    if !(authVM.profile?.stripeOnboardingComplete ?? false) {
                        StripeSetupBanner()
                            .padding(.horizontal, 16)
                            .padding(.bottom, 16)
                    }

                    Section {
                        tabContent
                            .padding(.top, 12)
                            .padding(.bottom, 40)
                    } header: {
                        ProfileTabBar(
                            selected: $selectedTab,
                            counts: [
                                .selling: activeListings.count,
                                .sold: soldListings.count,
                                .reviews: vm.reviews.count
                            ]
                        )
                    }
                }
            }
            .background(Color.dormrBG)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(displayTitle).font(.headline)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape").font(.body)
                    }
                    .accessibilityLabel("Settings")
                }
            }
            .task(id: authVM.currentUID) {
                guard let uid = authVM.currentUID else {
                    vm.stopListening()
                    return
                }
                vm.startListening(uid: uid)
            }
            .refreshable {
                guard let uid = authVM.currentUID else { return }
                await vm.loadMyData(uid: uid)
            }
            .navigationDestination(isPresented: $showEdit) { EditProfileView() }
            .navigationDestination(isPresented: $showSettings) { SettingsView() }
            .navigationDestination(item: $selectedListing) { listing in
                ListingDetailView(listing: listing)
            }
            .confirmationDialog(
                "Delete this listing?",
                isPresented: $showDeleteConfirm,
                titleVisibility: .visible,
                presenting: listingToDelete
            ) { listing in
                Button("Delete", role: .destructive) {
                    Task { await vm.deleteListing(listing) }
                }
                Button("Cancel", role: .cancel) {}
            } message: { listing in
                Text("\"\(listing.title)\" will be removed.")
            }
        }
    }

    private var displayTitle: String {
        if let name = authVM.profile?.displayName, !name.isEmpty { return name }
        return "Profile"
    }

    @ViewBuilder
    private var tabContent: some View {
        switch selectedTab {
        case .selling:
            if activeListings.isEmpty {
                EmptyState(
                    icon: "tag",
                    title: "Nothing for sale yet",
                    subtitle: "Post a listing from Marketplace to get started."
                )
            } else {
                ListingsGrid(
                    listings: activeListings,
                    onTap: { selectedListing = $0 },
                    onDelete: { listing in
                        listingToDelete = listing
                        showDeleteConfirm = true
                    }
                )
            }
        case .sold:
            if soldListings.isEmpty {
                EmptyState(
                    icon: "checkmark.seal",
                    title: "No completed sales",
                    subtitle: "Items you sell or give away will show up here."
                )
            } else {
                ListingsGrid(
                    listings: soldListings,
                    onTap: { selectedListing = $0 },
                    onDelete: nil
                )
            }
        case .reviews:
            if vm.reviews.isEmpty {
                EmptyState(
                    icon: "star",
                    title: "No reviews yet",
                    subtitle: "Reviews from buyers will appear here after sales."
                )
            } else {
                ReviewsList(reviews: vm.reviews)
            }
        }
    }
}

// MARK: - Header

private struct ProfileHeader: View {
    let profile: UserProfile?
    let listingsCount: Int
    let soldCount: Int
    let rating: Double
    let reviewCount: Int
    let onEdit: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            HStack(alignment: .center, spacing: 18) {
                AsyncImage(url: URL(string: profile?.profilePhotoURL ?? "")) { phase in
                    switch phase {
                    case .success(let img):
                        img.resizable().scaledToFill()
                    default:
                        Image(systemName: "person.circle.fill")
                            .resizable().scaledToFit()
                            .foregroundStyle(Color.dormrSecondary)
                    }
                }
                .frame(width: 84, height: 84)
                .clipShape(Circle())
                .overlay(Circle().stroke(Color.dormrAccent.opacity(0.35), lineWidth: 1.5))

                HStack(spacing: 0) {
                    StatColumn(value: "\(listingsCount)", label: "Listings")
                    StatColumn(value: "\(soldCount)", label: "Sold")
                    StatColumn(
                        value: reviewCount > 0 ? String(format: "%.1f", rating) : "—",
                        label: reviewCount > 0
                            ? "\(reviewCount) review\(reviewCount == 1 ? "" : "s")"
                            : "Rating"
                    )
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 16)

            VStack(alignment: .leading, spacing: 4) {
                if let p = profile {
                    Text(p.displayName.isEmpty ? "Your Profile" : p.displayName)
                        .font(.title3).fontWeight(.bold)
                    Text(p.email)
                        .font(.subheadline).foregroundStyle(.secondary)
                    if !p.pickupLocationValue.isEmpty {
                        Label(p.pickupDisplayString, systemImage: "mappin.and.ellipse")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.top, 2)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)

            Button(action: onEdit) {
                Text("Edit Profile")
                    .font(.subheadline).fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(Color.dormrSecondary)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 16)
        }
        .padding(.top, 8)
        .padding(.bottom, 18)
    }
}

private struct StatColumn: View {
    let value: String
    let label: String
    var body: some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.headline).fontWeight(.bold)
            Text(label)
                .font(.caption2).foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Tab bar (sticky)

private struct ProfileTabBar: View {
    @Binding var selected: ProfileView.ProfileTab
    let counts: [ProfileView.ProfileTab: Int]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(ProfileView.ProfileTab.allCases) { tab in
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) { selected = tab }
                    } label: {
                        VStack(spacing: 8) {
                            HStack(spacing: 6) {
                                Image(systemName: tab.icon).font(.subheadline)
                                Text(tab.label)
                                    .font(.subheadline)
                                    .fontWeight(selected == tab ? .semibold : .regular)
                                if let c = counts[tab], c > 0 {
                                    Text("\(c)")
                                        .font(.caption2).fontWeight(.semibold)
                                        .padding(.horizontal, 6).padding(.vertical, 1)
                                        .background(selected == tab
                                                    ? Color.dormrAccent.opacity(0.18)
                                                    : Color.dormrSecondary)
                                        .foregroundStyle(selected == tab ? Color.dormrAccent : .secondary)
                                        .clipShape(Capsule())
                                }
                            }
                            Rectangle()
                                .fill(selected == tab ? Color.dormrAccent : Color.clear)
                                .frame(height: 2)
                        }
                        .padding(.top, 10)
                        .contentShape(Rectangle())
                        .foregroundStyle(selected == tab ? .primary : .secondary)
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity)
                }
            }
            Divider()
        }
        .background(Color.dormrBG)
    }
}

// MARK: - Listings grid

private struct ListingsGrid: View {
    let listings: [Listing]
    let onTap: (Listing) -> Void
    let onDelete: ((Listing) -> Void)?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 3)

    var body: some View {
        LazyVGrid(columns: columns, spacing: 2) {
            ForEach(listings) { listing in
                Button {
                    onTap(listing)
                } label: {
                    ListingCell(listing: listing)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    if let onDelete {
                        Button(role: .destructive) {
                            onDelete(listing)
                        } label: {
                            Label("Delete listing", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 2)
    }
}

private struct ListingCell: View {
    let listing: Listing
    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay(
                AsyncImage(url: URL(string: listing.imageURLs.first ?? "")) { phase in
                    switch phase {
                    case .success(let img):
                        img.resizable().scaledToFill()
                    default:
                        Rectangle().fill(Color.dormrSecondary)
                            .overlay(Image(systemName: "photo").foregroundStyle(.quaternary))
                    }
                }
            )
            .clipped()
            .overlay(alignment: .topTrailing) { statusBadge.padding(6) }
            .overlay(alignment: .bottomLeading) { priceBadge.padding(6) }
    }

    @ViewBuilder
    private var priceBadge: some View {
        if let p = listing.price {
            Text(p.asCurrency)
                .font(.caption2).fontWeight(.bold)
                .padding(.horizontal, 6).padding(.vertical, 3)
                .background(.thinMaterial)
                .clipShape(Capsule())
        } else if listing.listingType == .free {
            Text("Free")
                .font(.caption2).fontWeight(.bold)
                .padding(.horizontal, 6).padding(.vertical, 3)
                .background(Color.green)
                .foregroundStyle(.white)
                .clipShape(Capsule())
        }
    }

    @ViewBuilder
    private var statusBadge: some View {
        switch listing.status {
        case .sold:     pill("SOLD",     color: .blue)
        case .claimed:  pill("CLAIMED",  color: .orange)
        case .reserved: pill("RESERVED", color: .yellow)
        default:        EmptyView()
        }
    }

    private func pill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2).fontWeight(.heavy)
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(color)
            .foregroundStyle(.white)
            .clipShape(Capsule())
    }
}

// MARK: - Reviews

private struct ReviewsList: View {
    let reviews: [Review]
    var body: some View {
        VStack(spacing: 0) {
            ForEach(reviews) { review in
                ReviewRow(review: review)
                if review.id != reviews.last?.id {
                    Divider().padding(.leading, 68)
                }
            }
        }
    }
}

private struct ReviewRow: View {
    let review: Review
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            AsyncImage(url: URL(string: review.reviewerPhotoURL ?? "")) { phase in
                switch phase {
                case .success(let img):
                    img.resizable().scaledToFill()
                default:
                    Image(systemName: "person.circle.fill")
                        .resizable().scaledToFit()
                        .foregroundStyle(Color.dormrSecondary)
                }
            }
            .frame(width: 40, height: 40)
            .clipShape(Circle())

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(review.reviewerName)
                        .font(.subheadline).fontWeight(.semibold)
                    Spacer()
                    Text(review.createdAt.dateValue().relativeFormatted)
                        .font(.caption).foregroundStyle(.secondary)
                }
                HStack(spacing: 2) {
                    ForEach(1...5, id: \.self) { i in
                        Image(systemName: i <= review.rating ? "star.fill" : "star")
                            .font(.caption2)
                            .foregroundStyle(.yellow)
                    }
                }
                if !review.comment.isEmpty {
                    Text(review.comment).font(.subheadline)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }
}

// MARK: - Empty state

private struct EmptyState: View {
    let icon: String
    let title: String
    let subtitle: String
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 44))
                .foregroundStyle(.secondary.opacity(0.55))
            Text(title).font(.headline)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 280)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
    }
}

// MARK: - Stripe banner

private struct StripeSetupBanner: View {
    @State private var navigateToStripe = false

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "creditcard.fill")
                .font(.title3)
                .foregroundStyle(.white)
                .padding(10)
                .background(Color.dormrAccent)
                .clipShape(Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text("Set up payments").fontWeight(.semibold)
                Text("Receive money from sales.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .foregroundStyle(.secondary)
        }
        .padding()
        .background(Color.dormrSecondary)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .contentShape(Rectangle())
        .onTapGesture { navigateToStripe = true }
        .navigationDestination(isPresented: $navigateToStripe) {
            StripeOnboardingView()
        }
    }
}
