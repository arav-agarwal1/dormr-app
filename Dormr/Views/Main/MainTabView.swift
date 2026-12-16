import SwiftUI

struct MainTabView: View {
    @EnvironmentObject var authVM: AuthViewModel
    @StateObject private var marketplaceVM  = MarketplaceViewModel()
    @StateObject private var freeVM         = FreeItemsViewModel()
    @StateObject private var happeningsVM   = HappeningsViewModel()
    @StateObject private var conversationsVM = ConversationsViewModel()
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            MarketplaceView()
                .environmentObject(marketplaceVM)
                .tabItem { Label("Market", systemImage: "tag.fill") }
                .tag(0)

            FreeItemsView()
                .environmentObject(freeVM)
                .tabItem { Label("Free", systemImage: "gift.fill") }
                .tag(1)

            HappeningsView()
                .environmentObject(happeningsVM)
                .tabItem { Label("Happenings", systemImage: "calendar.badge.plus") }
                .tag(2)

            ConversationsView()
                .environmentObject(conversationsVM)
                .tabItem { Label("Messages", systemImage: "message.fill") }
                .badge(totalUnread)
                .tag(3)

            ProfileView()
                .tabItem { Label("Profile", systemImage: "person.fill") }
                .tag(4)
        }
        .onAppear { startAll() }
        .onDisappear { stopAll() }
    }

    private var totalUnread: Int {
        guard let uid = authVM.currentUID else { return 0 }
        return conversationsVM.conversations.reduce(0) { $0 + $1.unreadCount(for: uid) }
    }

    private func startAll() {
        guard let uid = authVM.currentUID else { return }
        marketplaceVM.startListening()
        freeVM.startListening()
        happeningsVM.startListening()
        conversationsVM.startListening(uid: uid)
    }

    private func stopAll() {
        marketplaceVM.stopListening()
        freeVM.stopListening()
        happeningsVM.stopListening()
        conversationsVM.stopListening()
    }
}
