import SwiftUI

/// FIX: Delete account now calls the Cloud Function which properly
/// cleans up Firestore data, Storage, open transactions, and Auth user —
/// in that order — before signing out.
struct SettingsView: View {
    @EnvironmentObject var authVM: AuthViewModel
    @State private var showDeleteConfirm = false
    @State private var showFinalDeleteConfirm = false
    @State private var isDeleting = false
    @State private var deleteError: String?
    @State private var showStripeOnboarding = false

    var body: some View {
        Form {
            // Account
            Section("Account") {
                HStack {
                    Text("Email")
                    Spacer()
                    Text(authVM.profile?.email ?? "")
                        .foregroundStyle(.secondary)
                }
                NavigationLink("Edit Profile") {
                    EditProfileView()
                }
            }

            // Payments
            Section("Payments") {
                NavigationLink {
                    StripeOnboardingView()
                } label: {
                    HStack {
                        Text("Stripe Payout Setup")
                        Spacer()
                        if authVM.profile?.stripeOnboardingComplete == true {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        } else {
                            Text("Required to sell").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }

            // About
            Section("About") {
                HStack {
                    Text("Version")
                    Spacer()
                    Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Text("Allowed schools")
                    Spacer()
                    Text(Constants.allowedEmailDomains.joined(separator: ", "))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            // Danger zone
            Section {
                Button("Sign out") {
                    authVM.signOut()
                }
                .foregroundStyle(.red)

                Button("Delete account") {
                    showDeleteConfirm = true
                }
                .foregroundStyle(.red)
            } header: {
                Text("Danger Zone")
            } footer: {
                Text("Deleting your account permanently removes your profile, all listings, and any pending payments.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            if let err = deleteError {
                Section { Text(err).foregroundStyle(.red).font(.caption) }
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        // First confirmation
        .confirmationDialog(
            "Delete account?",
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("Continue", role: .destructive) { showFinalDeleteConfirm = true }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will delete your profile, listings, and cancel any open transactions.")
        }
        // Final confirmation
        .alert("Are you absolutely sure?", isPresented: $showFinalDeleteConfirm) {
            Button("Delete my account", role: .destructive) {
                Task { await deleteAccount() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This cannot be undone.")
        }
        .overlay {
            if isDeleting {
                ZStack {
                    Color.black.opacity(0.4).ignoresSafeArea()
                    VStack(spacing: 16) {
                        ProgressView()
                        Text("Deleting account…")
                            .foregroundStyle(.white)
                    }
                }
            }
        }
    }

    private func deleteAccount() async {
        isDeleting = true
        do {
            try await authVM.deleteAccount()
            // Auth state listener will navigate to .unauthenticated automatically
        } catch {
            isDeleting = false
            deleteError = error.localizedDescription
        }
    }
}
