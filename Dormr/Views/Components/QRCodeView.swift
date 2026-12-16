import SwiftUI
import CoreImage.CIFilterBuiltins

/// Seller-side pickup QR. The payload (transaction id + pickup code) comes
/// from the seller-only getPickupCode Cloud Function; nil while loading.
struct SellerQRView: View {
    let payload: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 28) {
                Text("Show this to the buyer")
                    .font(.title3).fontWeight(.semibold)
                Text("The buyer will scan this to confirm pickup and release your payment.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 32)

                if let payload, let image = generateQR(from: payload) {
                    Image(uiImage: image)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 240, height: 240)
                        .padding(20)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 20))
                        .shadow(color: .black.opacity(0.1), radius: 12)
                } else {
                    RoundedRectangle(cornerRadius: 20)
                        .fill(Color.dormrSecondary)
                        .frame(width: 240, height: 240)
                        .overlay(ProgressView())
                }

                Text("Hand over the item once the app shows the payment was released.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.fraction(0.7)])
    }

    private func generateQR(from string: String) -> UIImage? {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let outputImage = filter.outputImage else { return nil }
        let scaled = outputImage.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
