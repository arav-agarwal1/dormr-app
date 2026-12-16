import SwiftUI
import Combine

struct EmailVerificationView: View {
    @EnvironmentObject var authVM: AuthViewModel
    @State private var isResending = false
    @State private var resendMessage: String?
    @State private var isChecking = false

    let timer = Timer.publish(every: 5, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 32) {
            Spacer()
            Image(systemName: "envelope.badge.fill")
                .font(.system(size: 72))
                .foregroundStyle(Color.dormrAccent)

            VStack(spacing: 8) {
                Text("Check your email")
                    .font(.title).fontWeight(.bold)
                Text("We sent a verification link to your email. Tap it, then come back here.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 32)
            }

            if let msg = resendMessage {
                Text(msg)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 12) {
                Button {
                    Task { await checkVerification() }
                } label: {
                    Group {
                        if isChecking { ProgressView().tint(.white) }
                        else { Text("I've verified my email") }
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.dormrAccent)
                    .foregroundStyle(.white)
                    .fontWeight(.semibold)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }

                Button {
                    Task { await resend() }
                } label: {
                    if isResending { ProgressView() }
                    else { Text("Resend email").foregroundStyle(.secondary) }
                }
                .font(.footnote)
                .disabled(isResending)

                Button("Sign out") { authVM.signOut() }
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
            .padding(.horizontal, 24)

            Spacer()
        }
        .onReceive(timer) { _ in
            Task { await authVM.reloadUser() }
        }
    }

    private func checkVerification() async {
        isChecking = true
        await authVM.reloadUser()
        isChecking = false
    }

    private func resend() async {
        isResending = true
        do {
            try await AuthService.shared.resendVerificationEmail()
            resendMessage = "Email resent!"
        } catch {
            resendMessage = error.localizedDescription
        }
        isResending = false
    }
}

