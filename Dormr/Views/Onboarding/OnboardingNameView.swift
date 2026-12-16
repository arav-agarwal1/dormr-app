import SwiftUI

struct OnboardingNameView: View {
    @ObservedObject var vm: OnboardingViewModel

    var body: some View {
        VStack(spacing: 0) {
            // Scrollable content — safe when keyboard appears
            ScrollView {
                VStack(spacing: 24) {
                    Spacer().frame(height: 48)

                    VStack(spacing: 8) {
                        Text("What should we call you?")
                            .font(.title).fontWeight(.bold)
                            .multilineTextAlignment(.center)
                        Text("This is how other students will see you.")
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }

                    DormrTextField("Display name", text: $vm.displayName,
                                   autocapitalization: .words)
                        .onSubmit { if vm.canProceedFromName { vm.next() } }
                }
                .padding(.horizontal, 24)
            }

            // Button pinned outside the scroll view — never pushed off screen
            Button {
                vm.next()
            } label: {
                Text("Continue")
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(vm.canProceedFromName ? Color.dormrAccent : Color.gray.opacity(0.3))
                    .foregroundStyle(.white)
                    .fontWeight(.semibold)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            .disabled(!vm.canProceedFromName)
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 32)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onTapGesture { hideKeyboard() }
    }
}
