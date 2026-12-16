import SwiftUI
import PhotosUI

struct EditProfileView: View {
    @EnvironmentObject var authVM: AuthViewModel
    @StateObject private var vm = ProfileViewModel()
    @State private var displayName = ""
    @State private var pickupType: UserProfile.PickupLocationType = .dorm
    @State private var pickupValue = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var selectedImage: UIImage?
    @State private var isSaving = false
    @State private var saveError: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section("Profile Photo") {
                HStack {
                    Spacer()
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        ZStack {
                            Circle()
                                .fill(Color.dormrSecondary)
                                .frame(width: 90, height: 90)
                            if let img = selectedImage {
                                Image(uiImage: img)
                                    .resizable().scaledToFill()
                                    .frame(width: 90, height: 90)
                                    .clipShape(Circle())
                            } else {
                                AsyncImage(url: URL(string: authVM.profile?.profilePhotoURL ?? "")) { phase in
                                    switch phase {
                                    case .success(let img): img.resizable().scaledToFill()
                                    default: Image(systemName: "person.fill").font(.largeTitle)
                                        .foregroundStyle(.quaternary)
                                    }
                                }
                                .frame(width: 90, height: 90)
                                .clipShape(Circle())
                            }
                            Image(systemName: "pencil.circle.fill")
                                .foregroundStyle(Color.dormrAccent)
                                .font(.title2)
                                .offset(x: 30, y: 30)
                        }
                    }
                    .onChange(of: photoItem) { _, item in
                        Task {
                            if let data = try? await item?.loadTransferable(type: Data.self),
                               let img = UIImage(data: data) {
                                selectedImage = img
                            }
                        }
                    }
                    Spacer()
                }
            }

            Section("Display Name") {
                TextField("Name", text: $displayName)
                    .autocorrectionDisabled()
            }

            Section("Pickup Location") {
                Picker("Type", selection: $pickupType) {
                    ForEach(UserProfile.PickupLocationType.allCases, id: \.self) {
                        Text($0.label)
                    }
                }
                .onChange(of: pickupType) { _, _ in pickupValue = "" }

                switch pickupType {
                case .dorm:
                    Picker("Dorm", selection: $pickupValue) {
                        Text("Select dorm").tag("")
                        ForEach(Constants.Campus.dorms, id: \.self) { Text($0).tag($0) }
                    }
                case .apartment:
                    TextField("Address (near campus)", text: $pickupValue)
                case .commuter:
                    Picker("Building", selection: $pickupValue) {
                        Text("Select building").tag("")
                        ForEach(Constants.Campus.buildings, id: \.self) { Text($0).tag($0) }
                    }
                }
            }

            if let err = saveError {
                Section { Text(err).foregroundStyle(.red).font(.caption) }
            }
        }
        .navigationTitle("Edit Profile")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await save() }
                } label: {
                    if isSaving { ProgressView() }
                    else { Text("Save").fontWeight(.semibold) }
                }
                .disabled(isSaving || displayName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear {
            if let p = authVM.profile {
                displayName = p.displayName
                pickupType = p.pickupLocationType
                pickupValue = p.pickupLocationValue
            }
        }
    }

    private func save() async {
        guard var profile = authVM.profile else { return }
        isSaving = true
        defer { isSaving = false }

        profile.displayName = displayName.trimmingCharacters(in: .whitespaces)
        profile.pickupLocationType = pickupType
        profile.pickupLocationValue = pickupValue

        do {
            let updated = try await vm.updateProfile(profile: profile, newImage: selectedImage)
            authVM.profile = updated
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }
}
