import SwiftUI

struct DormrTextField: View {
    let placeholder: String
    @Binding var text: String
    var keyboardType: UIKeyboardType = .default
    var autocapitalization: TextInputAutocapitalization = .never

    init(_ placeholder: String, text: Binding<String>,
         keyboardType: UIKeyboardType = .default,
         autocapitalization: TextInputAutocapitalization = .never) {
        self.placeholder = placeholder
        _text = text
        self.keyboardType = keyboardType
        self.autocapitalization = autocapitalization
    }

    var body: some View {
        TextField(placeholder, text: $text)
            .keyboardType(keyboardType)
            .textInputAutocapitalization(autocapitalization)
            .autocorrectionDisabled()
            .padding()
            .background(Color.dormrSecondary)
            .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

struct DormrSecureField: View {
    let placeholder: String
    @Binding var text: String
    @State private var isVisible = false

    init(_ placeholder: String, text: Binding<String>) {
        self.placeholder = placeholder
        _text = text
    }

    var body: some View {
        HStack {
            Group {
                if isVisible {
                    TextField(placeholder, text: $text).autocorrectionDisabled()
                } else {
                    SecureField(placeholder, text: $text)
                        .textContentType(.oneTimeCode)
                }
            }
            .textInputAutocapitalization(.never)
            Button {
                isVisible.toggle()
            } label: {
                Image(systemName: isVisible ? "eye.slash" : "eye")
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(Color.dormrSecondary)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
