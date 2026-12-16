import SwiftUI

struct LoginView: View {
    @EnvironmentObject var authVM: AuthViewModel
    @State private var email = ""
    @State private var password = ""
    @State private var isLoading = false
    @State private var showPasswordReset = false
    @State private var resetSent = false

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Welcome back")
                        .font(.largeTitle).fontWeight(.black)
                    Text("Sign in to continue.")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)

                VStack(spacing: 14) {
                    DormrTextField("Email", text: $email, keyboardType: .emailAddress)
                    DormrSecureField("Password", text: $password)
                }

                if let err = authVM.errorMessage {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                Button {
                    Task { await signIn() }
                } label: {
                    Group {
                        if isLoading { ProgressView().tint(.white) }
                        else { Text("Sign in") }
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(!email.isEmpty && !password.isEmpty ? Color.dormrAccent : Color.gray.opacity(0.4))
                    .foregroundStyle(.white)
                    .fontWeight(.semibold)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }
                .disabled(email.isEmpty || password.isEmpty || isLoading)

                Button("Forgot password?") { showPasswordReset = true }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(24)
        }
        .navigationTitle("Sign in")
        .navigationBarTitleDisplayMode(.inline)
        .onTapGesture { hideKeyboard() }
        .alert("Reset Password", isPresented: $showPasswordReset) {
            TextField("Email", text: $email)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
            Button("Send reset link") {
                Task {
                    try? await AuthService.shared.sendPasswordReset(email: email)
                    resetSent = true
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Reset email sent", isPresented: $resetSent) {
            Button("OK") {}
        } message: {
            Text("Check your email for a password reset link.")
        }
    }

    private func signIn() async {
        authVM.errorMessage = nil
        isLoading = true
        await authVM.signIn(email: email, password: password)
        isLoading = false
    }
}
