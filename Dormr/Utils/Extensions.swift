import SwiftUI
import FirebaseFirestore

// MARK: - String helpers
extension String {
    var isValidEduEmail: Bool {
        let parts = lowercased().split(separator: "@")
        guard parts.count == 2 else { return false }
        let domain = String(parts[1])
        return Constants.allowedEmailDomains.contains(where: { domain == $0 || domain.hasSuffix(".\($0)") })
    }

    var isValidEmail: Bool {
        let regex = #"^[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}$"#
        return NSPredicate(format: "SELF MATCHES %@", regex).evaluate(with: self)
    }
}

// MARK: - Double helpers
extension Double {
    var asCurrency: String {
        let fmt = NumberFormatter()
        fmt.numberStyle = .currency
        fmt.currencyCode = "USD"
        return fmt.string(from: NSNumber(value: self)) ?? "$\(self)"
    }
}

// MARK: - Date helpers
extension Date {
    var relativeFormatted: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: self, relativeTo: Date())
    }

    var shortFormatted: String {
        let fmt = DateFormatter()
        fmt.dateStyle = .short
        fmt.timeStyle = .short
        return fmt.string(from: self)
    }
}

// MARK: - Timestamp helpers
extension Timestamp {
    var asDate: Date { dateValue() }
}

// MARK: - View helpers
extension View {
    func hideKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                        to: nil, from: nil, for: nil)
    }

    @ViewBuilder
    func `if`<T: View>(_ condition: Bool, transform: (Self) -> T) -> some View {
        if condition { transform(self) } else { self }
    }
}

// MARK: - Color
extension Color {
    static let dormrAccent  = Color("AccentColor")
    static let dormrBG      = Color(UIColor.systemBackground)
    static let dormrSecondary = Color(UIColor.secondarySystemBackground)
}
