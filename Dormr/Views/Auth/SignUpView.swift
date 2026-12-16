import SwiftUI

struct SignUpView: View {
    @EnvironmentObject var authVM: AuthViewModel
    @State private var email = ""
    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var isLoading = false
    @State private var localError: String?
    @Environment(\.dismiss) private var dismiss

    private var validationError: String? {
        if email.isEmpty { return nil }
        if !email.isValidEduEmail { return "Only @\(CampusConfig.primaryEmailDomain) email addresses are allowed." }
        if !password.isEmpty && password.count < 8 { return "Password must be at least 8 characters." }
        if !confirmPassword.isEmpty && password != confirmPassword { return "Passwords don't match." }
        return nil
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Create account")
                        .font(.largeTitle).fontWeight(.black)
                    Text("Use your @\(CampusConfig.primaryEmailDomain) email address.")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)

                VStack(spacing: 14) {
                    DormrTextField("you@\(CampusConfig.primaryEmailDomain)", text: $email,
                                   keyboardType: .emailAddress)
                    DormrSecureField("Password (8+ chars)", text: $password)
                    DormrSecureField("Confirm password", text: $confirmPassword)
                }

                if let err = validationError ?? localError ?? authVM.errorMessage {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                Button {
                    Task { await signUp() }
                } label: {
                    Group {
                        if isLoading {
                            ProgressView().tint(.white)
                        } else {
                            Text("Create account")
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(canSubmit ? Color.dormrAccent : Color.gray.opacity(0.4))
                    .foregroundStyle(.white)
                    .fontWeight(.semibold)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }
                .disabled(!canSubmit || isLoading)
            }
            .padding(24)
        }
        .navigationTitle("Sign up")
        .navigationBarTitleDisplayMode(.inline)
        .onTapGesture { hideKeyboard() }
    }

    private var canSubmit: Bool {
        email.isValidEduEmail &&
        password.count >= 8 &&
        password == confirmPassword &&
        validationError == nil
    }

    private func signUp() async {
        localError = nil
        authVM.errorMessage = nil
        isLoading = true
        await authVM.signUp(email: email, password: password)
        isLoading = false
    }
}
