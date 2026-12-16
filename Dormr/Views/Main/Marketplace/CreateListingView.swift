import SwiftUI
import PhotosUI

struct CreateListingView: View {
    let listingType: Listing.ListingType
    @EnvironmentObject var authVM: AuthViewModel
    @StateObject private var vm = CreateListingViewModel()
    @Environment(\.dismiss) private var dismiss
    @State private var selectedItems: [PhotosPickerItem] = []

    var body: some View {
        NavigationStack {
            Form {
                // Images
                Section("Photos \(vm.selectedImages.isEmpty ? "(required)" : "(\(vm.selectedImages.count))")") {
                    PhotosPicker(selection: $selectedItems, maxSelectionCount: 6, matching: .images) {
                        HStack {
                            Image(systemName: "photo.badge.plus")
                            Text(vm.selectedImages.isEmpty ? "Add photos" : "Change photos")
                        }
                    }
                    .onChange(of: selectedItems) { _, items in
                        Task {
                            vm.selectedImages = []
                            for item in items {
                                if let data = try? await item.loadTransferable(type: Data.self),
                                   let img = UIImage(data: data) {
                                    vm.selectedImages.append(img)
                                }
                            }
                        }
                    }
                    if !vm.selectedImages.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack {
                                ForEach(Array(vm.selectedImages.enumerated()), id: \.offset) { _, img in
                                    Image(uiImage: img)
                                        .resizable().scaledToFill()
                                        .frame(width: 80, height: 80)
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                }
                            }
                        }
                    }
                }

                // Details
                Section("Details") {
                    TextField("Title", text: $vm.title)
                    TextField("Description", text: $vm.description, axis: .vertical)
                        .lineLimit(3...6)
                    if listingType == .marketplace {
                        Picker("Category", selection: $vm.category) {
                            ForEach(Listing.ListingCategory.allCases, id: \.self) {
                                Text($0.rawValue)
                            }
                        }
                        HStack {
                            Text("$")
                            TextField("Price", text: $vm.price).keyboardType(.decimalPad)
                        }
                        if let p = vm.priceDouble {
                            Text("Lowest accepted offer: \((p * Constants.minimumOfferPercent).asCurrency) (60% of asking)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if listingType == .experience {
                        DatePicker("Date & Time", selection: $vm.happeningDate, in: Date()...)
                        TextField("Location (e.g. Student Center)", text: $vm.happeningLocation)
                    }
                }

                if let err = vm.errorMessage {
                    Section { Text(err).foregroundStyle(.red).font(.caption) }
                }
            }
            .navigationTitle("New \(listingType.tabLabel)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await post() }
                    } label: {
                        if vm.isLoading { ProgressView() }
                        else { Text("Post").fontWeight(.semibold) }
                    }
                    .disabled(!vm.canPost || vm.isLoading)
                }
            }
            .onAppear { vm.listingType = listingType }
            .onChange(of: vm.didPost) { _, posted in
                if posted { dismiss() }
            }
        }
    }

    private func post() async {
        guard let profile = authVM.profile else { return }
        await vm.post(profile: profile)
    }
}
