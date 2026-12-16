import SwiftUI

struct AuthRootView: View {
    @State private var showSignUp = false

    var body: some View {
        NavigationStack {
            ZStack {
                Color.dormrBG.ignoresSafeArea()
                VStack(spacing: 32) {
                    Spacer()
                    VStack(spacing: 8) {
                        Text("dormr")
                            .font(.system(size: 48, weight: .black, design: .rounded))
                        Text("Your campus marketplace.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text("\(CampusConfig.schoolName) students only")
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.dormrAccent)
                            .clipShape(Capsule())
                            .padding(.top, 4)
                    }
                    Spacer()
                    VStack(spacing: 12) {
                        NavigationLink {
                            SignUpView()
                        } label: {
                            Text("Create account")
                                .frame(maxWidth: .infinity)
                                .padding()
                                .background(Color.dormrAccent)
                                .foregroundStyle(.white)
                                .fontWeight(.semibold)
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                        NavigationLink {
                            LoginView()
                        } label: {
                            Text("Sign in")
                                .frame(maxWidth: .infinity)
                                .padding()
                                .background(Color.dormrSecondary)
                                .foregroundStyle(.primary)
                                .fontWeight(.semibold)
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 40)
                }
            }
            .navigationBarHidden(true)
        }
    }
}
