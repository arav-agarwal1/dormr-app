import FirebaseFirestore
import SwiftUI

struct ListingCardView: View {
    let listing: Listing

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Image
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
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(listing.title)
                    .font(.subheadline).fontWeight(.semibold)
                    .lineLimit(1)

                if listing.listingType == .marketplace, let price = listing.price {
                    Text(price.asCurrency)
                        .font(.headline)
                        .foregroundStyle(Color.dormrAccent)
                } else if listing.listingType == .experience,
                          let date = listing.happeningDate?.dateValue() {
                    Label(date.shortFormatted, systemImage: "calendar")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Free")
                        .font(.subheadline).fontWeight(.medium)
                        .foregroundStyle(.green)
                }

                HStack(spacing: 4) {
                    Image(systemName: "mappin")
                    Text(listing.pickupLocation)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            .padding(.top, 8)
        }
    }
}

