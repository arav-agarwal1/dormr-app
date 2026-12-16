import Foundation

/// Depop-style offer validation. All rules live here so the chat sheet,
/// listing sheet, and view models stay in sync.
enum OfferValidator {

    /// Distinguishes who is sending the offer. Buyers are subject to the
    /// 60% floor, the 3-offer cap, and the "must beat last declined" rule.
    /// Sellers countering own the item, so they only need to stay below
    /// the asking price.
    enum Role {
        case buyer
        case sellerCounter
    }

    enum ValidationError: Error, LocalizedError, Equatable {
        case empty
        case nonNumeric
        case notPositive
        case tooManyDecimals
        case noPriceSet
        case belowMinimum(Double)
        case atOrAboveAsking(Double)
        case duplicateOfPending(Double)
        case mustExceedLastDeclined(Double)
        case maxOffersReached(Int)

        var errorDescription: String? {
            switch self {
            case .empty:
                return "Enter an amount."
            case .nonNumeric:
                return "Enter a valid number."
            case .notPositive:
                return "Offer must be more than $0."
            case .tooManyDecimals:
                return "Use at most 2 decimal places."
            case .noPriceSet:
                return "This listing has no set price."
            case .belowMinimum(let m):
                return "Minimum offer is \(m.asCurrency)."
            case .atOrAboveAsking(let p):
                return "Offer must be less than \(p.asCurrency). Use Buy Now to pay full price."
            case .duplicateOfPending(let a):
                return "You already have a pending offer for \(a.asCurrency)."
            case .mustExceedLastDeclined(let a):
                return "Your last offer of \(a.asCurrency) was declined. Try a higher amount."
            case .maxOffersReached(let n):
                return "You've reached the \(n)-offer limit on this listing."
            }
        }
    }

    struct Context {
        let listingPrice: Double?
        let pendingOfferAmount: Double?
        let lastDeclinedAmount: Double?
        let myOfferCount: Int
        let role: Role

        static func empty(price: Double?, role: Role = .buyer) -> Context {
            Context(listingPrice: price,
                    pendingOfferAmount: nil,
                    lastDeclinedAmount: nil,
                    myOfferCount: 0,
                    role: role)
        }
    }

    // MARK: - Bounds

    /// Lowest legal offer for the given role + listing price.
    static func minOffer(for price: Double, role: Role = .buyer) -> Double {
        switch role {
        case .buyer:
            return roundCents(price * Constants.minimumOfferPercent)
        case .sellerCounter:
            return 0.01
        }
    }

    /// Largest legal offer — strictly less than the asking price.
    static func maxOffer(for price: Double) -> Double {
        max(0.01, roundCents(price - 0.01))
    }

    // MARK: - Validation

    /// Validate raw user input (handles whitespace, currency symbols, commas).
    static func validateText(_ raw: String, context: Context) -> Result<Double, ValidationError> {
        let cleaned = raw
            .trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "$", with: "")
            .replacingOccurrences(of: ",", with: "")

        guard !cleaned.isEmpty else { return .failure(.empty) }

        if let dot = cleaned.firstIndex(of: ".") {
            let decimals = cleaned.distance(from: cleaned.index(after: dot), to: cleaned.endIndex)
            if decimals > 2 { return .failure(.tooManyDecimals) }
        }

        guard let parsed = Double(cleaned) else { return .failure(.nonNumeric) }
        return validate(amount: parsed, context: context)
    }

    static func validate(amount: Double, context: Context) -> Result<Double, ValidationError> {
        guard amount > 0 else { return .failure(.notPositive) }
        let rounded = roundCents(amount)

        guard let price = context.listingPrice, price > 0 else {
            return .failure(.noPriceSet)
        }
        if rounded >= price { return .failure(.atOrAboveAsking(price)) }

        switch context.role {
        case .buyer:
            let floor = minOffer(for: price, role: .buyer)
            if rounded < floor { return .failure(.belowMinimum(floor)) }

            if context.myOfferCount >= Constants.maxOffersPerListing {
                return .failure(.maxOffersReached(Constants.maxOffersPerListing))
            }

            if let pending = context.pendingOfferAmount,
               roundCents(pending) == rounded {
                return .failure(.duplicateOfPending(pending))
            }

            if let lastDec = context.lastDeclinedAmount,
               rounded <= roundCents(lastDec) {
                return .failure(.mustExceedLastDeclined(lastDec))
            }

        case .sellerCounter:
            break
        }
        return .success(rounded)
    }

    // MARK: - Helpers

    static func roundCents(_ value: Double) -> Double {
        (value * 100).rounded() / 100
    }
}
