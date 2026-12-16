import SwiftUI

struct OnboardingContainerView: View {
    @EnvironmentObject var authVM: AuthViewModel
    @StateObject private var vm = OnboardingViewModel()

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Progress indicator
                HStack(spacing: 6) {
                    ForEach(OnboardingViewModel.Step.allCases, id: \.self) { step in
                        Capsule()
                            .fill(step.rawValue <= vm.currentStep.rawValue
                                  ? Color.dormrAccent
                                  : Color.gray.opacity(0.2))
                            .frame(height: 4)
                            .animation(.spring(), value: vm.currentStep)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 4)

                // Step content — must fill remaining height so Spacers work
                Group {
                    switch vm.currentStep {
                    case .name:    OnboardingNameView(vm: vm)
                    case .photo:   OnboardingPhotoView(vm: vm)
                    case .pickup:  OnboardingPickupView(vm: vm, authVM: authVM)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.asymmetric(
                    insertion: .move(edge: .trailing),
                    removal: .move(edge: .leading)
                ))
                .animation(.spring(), value: vm.currentStep)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.dormrBG.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .alert("Error", isPresented: Binding(
                get: { vm.errorMessage != nil },
                set: { if !$0 { vm.errorMessage = nil } }
            )) {
                Button("OK") { vm.errorMessage = nil }
            } message: {
                Text(vm.errorMessage ?? "")
            }
        }
        .onAppear {
            // Pre-fill with existing profile data if any
            if let p = authVM.profile {
                vm.displayName = p.displayName
                vm.pickupLocationType = p.pickupLocationType
                vm.pickupLocationValue = p.pickupLocationValue
            }
        }
    }
}
