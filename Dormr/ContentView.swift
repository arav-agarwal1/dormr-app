import SwiftUI

/// Root routing view. The auth state machine in AuthViewModel drives which
/// screen is shown — this is the only place routing logic lives.
struct ContentView: View {
    @EnvironmentObject var authVM: AuthViewModel

    var body: some View {
        Group {
            switch authVM.appState {
            case .loading:
                SplashView()

            case .unauthenticated:
                AuthRootView()
                    .transition(.opacity)

            case .pendingVerification:
                EmailVerificationView()
                    .transition(.opacity)

            case .onboarding:
                OnboardingContainerView()
                    .transition(.opacity)

            case .authenticated:
                MainTabView()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: authVM.appState)
    }
}

private struct SplashView: View {
    var body: some View {
        ZStack {
            Color.dormrBG.ignoresSafeArea()
            VStack(spacing: 8) {
                Text("dormr")
                    .font(.system(size: 52, weight: .black, design: .rounded))
                ProgressView()
                    .padding(.top, 12)
            }
        }
    }
}
