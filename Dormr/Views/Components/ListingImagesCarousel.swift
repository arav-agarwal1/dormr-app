import SwiftUI

struct ListingImagesCarousel: View {
    let imageURLs: [String]
    @State private var currentIndex = 0

    var body: some View {
        if imageURLs.isEmpty {
            Rectangle()
                .fill(Color.dormrSecondary)
                .frame(height: 280)
                .overlay(Image(systemName: "photo").font(.largeTitle).foregroundStyle(.quaternary))
        } else if imageURLs.count == 1 {
            singleImage(url: imageURLs[0])
        } else {
            TabView(selection: $currentIndex) {
                ForEach(Array(imageURLs.enumerated()), id: \.offset) { i, url in
                    AsyncImage(url: URL(string: url)) { phase in
                        switch phase {
                        case .success(let img):
                            img.resizable().scaledToFill()
                        default:
                            Rectangle().fill(Color.dormrSecondary)
                                .overlay(ProgressView())
                        }
                    }
                    .clipped()
                    .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .frame(height: 300)
        }
    }

    private func singleImage(url: String) -> some View {
        AsyncImage(url: URL(string: url)) { phase in
            switch phase {
            case .success(let img):
                img.resizable().scaledToFill()
            default:
                Rectangle().fill(Color.dormrSecondary)
                    .overlay(ProgressView())
            }
        }
        .frame(height: 280)
        .clipped()
    }
}
