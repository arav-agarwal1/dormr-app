import SwiftUI
import SafariServices

struct StripeOnboardingView: View {
    @EnvironmentObject var authVM: AuthViewModel
    @StateObject private var vm = ProfileViewModel()
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var onboardingURL: URL?
    @State private var showSafari = false

    var body: some View {
        ScrollView {
            VStack(spacing: 32) {
                Image(systemName: "creditcard.fill")
                    .font(.system(size: 60))
                    .foregroundStyle(Color.dormrAccent)
                    .padding(.top, 40)

                VStack(spacing: 8) {
                    Text("Set up payouts")
                        .font(.title2).fontWeight(.bold)
                    Text("Connect your bank account via Stripe to receive payments from your sales. Dormr takes a 5% platform fee.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 32)
                }

                if authVM.profile?.stripeOnboardingComplete == true {
                    Label("Payout account connected", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .font(.headline)
                } else {
                    Button {
                        Task { await startOnboarding() }
                    } label: {
                        Group {
                            if isLoading { ProgressView().tint(.white) }
                            else { Text("Connect with Stripe") }
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.dormrAccent)
                        .foregroundStyle(.white)
                        .fontWeight(.semibold)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    .disabled(isLoading)
                    .padding(.horizontal, 24)
                }

                if let err = errorMessage {
                    Text(err).font(.caption).foregroundStyle(.red)
                }
            }
        }
        .navigationTitle("Payout Setup")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showSafari) {
            if let url = onboardingURL {
                SafariView(url: url)
                    .onDisappear {
                        Task { await checkStatus() }
                    }
            }
        }
        .onOpenURL { url in
            // Handle dormr://stripe/return deep link
            if url.scheme == "dormr" && url.host == "stripe" {
                showSafari = false
                Task { await checkStatus() }
            }
        }
    }

    private func startOnboarding() async {
        isLoading = true
        defer { isLoading = false }
        do {
            // Idempotent: creates the Connect account on first use. The server
            // stores the account id privately, so the app never writes it.
            _ = try await StripeService.shared.createConnectAccount()
            let url = try await StripeService.shared.getOnboardingLink()
            onboardingURL = url
            showSafari = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func checkStatus() async {
        do {
            let complete = try await StripeService.shared.checkConnectStatus()
            if complete {
                // Update local profile
                if var p = authVM.profile {
                    p.stripeOnboardingComplete = true
                    authVM.profile = p
                }
            }
        } catch { /* no-op */ }
    }
}

struct SafariView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }
    func updateUIViewController(_ vc: SFSafariViewController, context: Context) {}
}
