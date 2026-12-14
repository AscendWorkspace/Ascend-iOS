import SwiftUI

struct QuestsView: View {
    @Environment(TabBarController.self) private var tabBarController: TabBarController?
    @State private var searchText = ""
    @State private var isSearchPresented = false
    
    var body: some View {
        NavigationStack {
            TabScrollView(tab: .quests) {
                Color.clear.frame(height: 0)
            }
                .searchable(text: $searchText, isPresented: $isSearchPresented, prompt: "Search quests")
                .searchToolbarBehavior(.minimize)
                .toolbarBackground(Color(uiColor: .systemGroupedBackground), for: .navigationBar)
                .toolbar {
                    DefaultToolbarItem(
                        kind: .search,
                        placement: .topBarTrailing
                    )
                }
        }
        .onChange(of: isSearchPresented, initial: true) { _, presented in
            tabBarController?.setTabSwipeEnabled(!presented, for: .quests)
        }
    }
}
