import SwiftUI

/// Depop-style "Make an offer" sheet. Used from both ListingDetailView
/// (for the first offer) and ChatView (for follow-up offers and counters).
struct OfferSheetView: View {
    let listingTitle: String
    let listingImageURL: String?
    let context: OfferValidator.Context
    let onSubmit: (Double) -> Void

    @State private var amountText = ""
    @FocusState private var amountFocused: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    listingCard
                    boundsRow
                    amountField
                    if let err = liveError {
                        Text(err)
                            .font(.caption).foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.horizontal, 16)
                            .transition(.opacity)
                    }
                    suggestionsRow
                    if context.role == .buyer {
                        offerCountFooter
                    }
                    Spacer(minLength: 12)
                    sendButton
                }
                .padding(.top, 16)
                .padding(.bottom, 24)
            }
            .background(Color.dormrBG)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .principal) {
                    Text(titleText).font(.headline)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onAppear { amountFocused = true }
    }

    private var titleText: String {
        context.role == .sellerCounter ? "Send counter offer" : "Make an offer"
    }

    // MARK: - Listing card

    private var listingCard: some View {
        HStack(spacing: 12) {
            AsyncImage(url: URL(string: listingImageURL ?? "")) { phase in
                switch phase {
                case .success(let img): img.resizable().scaledToFill()
                default: Color.dormrSecondary
                        .overlay(Image(systemName: "photo").foregroundStyle(.quaternary))
                }
            }
            .frame(width: 52, height: 52)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 2) {
                Text(listingTitle)
                    .font(.subheadline).fontWeight(.semibold)
                    .lineLimit(1)
                if let p = context.listingPrice {
                    Text("Listed for \(p.asCurrency)")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        .padding(12)
        .background(Color.dormrSecondary.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 16)
    }

    // MARK: - Bounds pills

    @ViewBuilder
    private var boundsRow: some View {
        if let p = context.listingPrice {
            let lo = OfferValidator.minOffer(for: p, role: context.role)
            let hi = OfferValidator.maxOffer(for: p)
            HStack(spacing: 8) {
                pill(systemImage: "arrow.down", label: "Min \(lo.asCurrency)")
                pill(systemImage: "arrow.up", label: "Max \(hi.asCurrency)")
            }
        }
    }

    private func pill(systemImage: String, label: String) -> some View {
        Label(label, systemImage: systemImage)
            .font(.caption).fontWeight(.medium)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Color.dormrSecondary)
            .foregroundStyle(.secondary)
            .clipShape(Capsule())
    }

    // MARK: - Amount field

    private var amountField: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text("$")
                .font(.system(size: 36, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
            TextField("0", text: $amountText)
                .keyboardType(.decimalPad)
                .focused($amountFocused)
                .font(.system(size: 44, weight: .bold, design: .rounded))
                .multilineTextAlignment(.leading)
                .onChange(of: amountText) { _, new in
                    let sanitized = OfferSheetView.sanitize(new)
                    if sanitized != amountText { amountText = sanitized }
                }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(Color.dormrSecondary.opacity(0.5))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 16)
    }

    // MARK: - Suggestions

    @ViewBuilder
    private var suggestionsRow: some View {
        if !suggestions.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Suggested")
                    .font(.caption).foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(suggestions, id: \.percent) { item in
                            Button {
                                amountText = formatPlain(item.amount)
                            } label: {
                                VStack(spacing: 2) {
                                    Text("\(Int(item.percent * 100))%")
                                        .font(.caption2).fontWeight(.semibold)
                                        .foregroundStyle(.secondary)
                                    Text(item.amount.asCurrency)
                                        .font(.subheadline).fontWeight(.semibold)
                                }
                                .padding(.horizontal, 14).padding(.vertical, 8)
                                .background(Color.dormrSecondary)
                                .foregroundStyle(.primary)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
        }
    }

    private struct Suggestion { let percent: Double; let amount: Double }

    private var suggestions: [Suggestion] {
        guard let p = context.listingPrice, p > 0 else { return [] }
        let percents: [Double] = [0.90, 0.80, 0.70]
        let floor = OfferValidator.minOffer(for: p, role: context.role)
        return percents.compactMap { pct in
            let amt = OfferValidator.roundCents(p * pct)
            guard amt >= floor, amt < p else { return nil }
            return Suggestion(percent: pct, amount: amt)
        }
    }

    // MARK: - Footer / count

    @ViewBuilder
    private var offerCountFooter: some View {
        let used = context.myOfferCount
        let max = Constants.maxOffersPerListing
        let remaining = Swift.max(0, max - used)
        HStack(spacing: 6) {
            Image(systemName: "info.circle")
            Text(remaining == 0
                 ? "You've used all \(max) offers on this listing."
                 : "\(remaining) of \(max) offer\(remaining == 1 ? "" : "s") remaining.")
        }
        .font(.caption2)
        .foregroundStyle(remaining == 0 ? .red : .secondary)
        .frame(maxWidth: .infinity, alignment: .center)
    }

    // MARK: - Send button

    private var sendButton: some View {
        Button {
            if case .success(let amount) = result {
                onSubmit(amount)
                dismiss()
            }
        } label: {
            Text(context.role == .sellerCounter ? "Send counter" : "Send offer")
                .frame(maxWidth: .infinity)
                .padding()
                .background(isReady ? Color.dormrAccent : Color.gray.opacity(0.4))
                .foregroundStyle(.white)
                .fontWeight(.semibold)
                .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .disabled(!isReady)
        .padding(.horizontal, 16)
    }

    // MARK: - Derived state

    private var result: Result<Double, OfferValidator.ValidationError> {
        OfferValidator.validateText(amountText, context: context)
    }

    private var isReady: Bool {
        if case .success = result { return true }
        return false
    }

    /// Only surface errors once the user has typed something — otherwise
    /// the sheet always opens screaming "Enter an amount".
    private var liveError: String? {
        guard !amountText.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        if case .failure(let err) = result {
            return err.errorDescription
        }
        return nil
    }

    // MARK: - Input helpers

    /// Strip characters the decimal-pad keyboard still lets through (paste, autocorrect).
    /// Caps at two decimal digits so OfferValidator never sees more than 2.
    private static func sanitize(_ input: String) -> String {
        var seenDot = false
        var out = ""
        for ch in input {
            if ch.isNumber {
                out.append(ch)
            } else if ch == "." && !seenDot {
                seenDot = true
                out.append(ch)
            }
        }
        if let dotIndex = out.firstIndex(of: ".") {
            let after = out.index(after: dotIndex)
            let decimals = out.distance(from: after, to: out.endIndex)
            if decimals > 2 {
                let keepUpTo = out.index(after, offsetBy: 2)
                out = String(out[..<keepUpTo])
            }
        }
        return out
    }

    private func formatPlain(_ amount: Double) -> String {
        amount == amount.rounded()
            ? String(format: "%.0f", amount)
            : String(format: "%.2f", amount)
    }
}
