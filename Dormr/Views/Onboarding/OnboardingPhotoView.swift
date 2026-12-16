import SwiftUI
import PhotosUI

struct OnboardingPhotoView: View {
    @ObservedObject var vm: OnboardingViewModel
    @State private var photoItem: PhotosPickerItem?

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 28) {
                    Spacer().frame(height: 40)

                    VStack(spacing: 8) {
                        Text("Add a profile photo")
                            .font(.title).fontWeight(.bold)
                        Text("Help others recognize you at pickup.")
                            .foregroundStyle(.secondary)
                    }

                    PhotosPicker(selection: $photoItem, matching: .images) {
                        ZStack {
                            Circle()
                                .fill(Color.dormrSecondary)
                                .frame(width: 140, height: 140)
                            if let img = vm.selectedImage {
                                Image(uiImage: img)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 140, height: 140)
                                    .clipShape(Circle())
                            } else {
                                VStack(spacing: 8) {
                                    Image(systemName: "person.crop.circle.badge.plus")
                                        .font(.system(size: 44))
                                        .foregroundStyle(Color.dormrAccent)
                                    Text("Tap to add")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .onChange(of: photoItem) { _, newItem in
                        Task { @MainActor in
                            if let data = try? await newItem?.loadTransferable(type: Data.self),
                               let img = UIImage(data: data) {
                                vm.selectedImage = img
                            }
                        }
                    }
                }
                .padding(.horizontal, 24)
            }

            Button {
                vm.next()
            } label: {
                Text(vm.selectedImage != nil ? "Continue" : "Skip for now")
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.dormrAccent)
                    .foregroundStyle(.white)
                    .fontWeight(.semibold)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 32)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
