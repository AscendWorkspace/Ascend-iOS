import SwiftUI

struct QuestsView: View {
    @State private var searchText = ""
    
    var body: some View {
        NavigationStack {
            Color.clear
                .searchable(text: $searchText, prompt: "Search quests")
                .searchToolbarBehavior(.minimize)
                .toolbar {
                    DefaultToolbarItem(
                        kind: .search,
                        placement: .topBarTrailing
                    )
                }
        }
    }
}
