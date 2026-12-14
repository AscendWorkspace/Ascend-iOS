import SwiftUI

struct SkillsView: View {
    @State private var searchText = ""
    
    
    var body: some View {
        NavigationStack {
            Color.clear
                .searchable(
                    text: $searchText,
                    prompt: "Search skills"
                )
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
