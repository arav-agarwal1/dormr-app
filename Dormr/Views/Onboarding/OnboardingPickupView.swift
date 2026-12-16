import SwiftUI

struct OnboardingPickupView: View {
    @ObservedObject var vm: OnboardingViewModel
    var authVM: AuthViewModel

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 24) {
                    Spacer().frame(height: 40)

                    VStack(spacing: 8) {
                        Text("Where do you want to meet?")
                            .font(.title).fontWeight(.bold)
                            .multilineTextAlignment(.center)
                        Text("This auto-fills on every listing you post. You can edit it later.")
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }

                    Picker("Location type", selection: $vm.pickupLocationType) {
                        ForEach(UserProfile.PickupLocationType.allCases, id: \.self) { type in
                            Text(type.label).tag(type)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: vm.pickupLocationType) { _, _ in
                        vm.pickupLocationValue = ""
                    }

                    switch vm.pickupLocationType {
                    case .dorm:
                        Picker(vm.pickupLocationType.placeholder, selection: $vm.pickupLocationValue) {
                            Text("Select dorm").tag("")
                            ForEach(Constants.Campus.dorms, id: \.self) { Text($0).tag($0) }
                        }
                        .pickerStyle(.menu)
                        .padding()
                        .background(Color.dormrSecondary)
                        .clipShape(RoundedRectangle(cornerRadius: 12))

                    case .apartment:
                        DormrTextField("Street address (near campus)",
                                       text: $vm.pickupLocationValue,
                                       autocapitalization: .words)

                    case .commuter:
                        Picker(vm.pickupLocationType.placeholder, selection: $vm.pickupLocationValue) {
                            Text("Select building").tag("")
                            ForEach(Constants.Campus.buildings, id: \.self) { Text($0).tag($0) }
                        }
                        .pickerStyle(.menu)
                        .padding()
                        .background(Color.dormrSecondary)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
                .padding(.horizontal, 24)
            }

            Button {
                Task { await vm.save(authVM: authVM) }
            } label: {
                Group {
                    if vm.isLoading { ProgressView().tint(.white) }
                    else { Text("Finish setup") }
                }
                .frame(maxWidth: .infinity)
                .padding()
                .background(vm.canProceedFromPickup ? Color.dormrAccent : Color.gray.opacity(0.3))
                .foregroundStyle(.white)
                .fontWeight(.semibold)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            .disabled(!vm.canProceedFromPickup || vm.isLoading)
            .padding(.horizontal, 24)
            .padding(.top, 12)

            Button {
                Task { await vm.saveSkippingPickup(authVM: authVM) }
            } label: {
                Text("Set up later")
                    .foregroundStyle(.secondary)
                    .fontWeight(.medium)
            }
            .disabled(vm.isLoading)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onTapGesture { hideKeyboard() }
    }
}
