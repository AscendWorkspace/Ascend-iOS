import SwiftUI

struct ContentView: View {
    @State private var selectedTab: TabItem = .home

    var body: some View {
        ZStack {
            switch selectedTab {
            case .home:
                HomeView()

            case .skills:
                SkillsView()

            case .quests:
                QuestsView()

            case .profile:
                ProfileView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            TabBarComponent(selectedTab: $selectedTab)
                .frame(height: 64)
                .padding(.horizontal, 21)
                .padding(.bottom, -13)
        }
    }
}

#Preview {
    ContentView()
}
