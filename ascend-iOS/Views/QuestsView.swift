import SwiftUI

struct QuestsView: View {
    let topInset: CGFloat

    var body: some View {
        RootTabPage(tab: .quests, topInset: topInset) {
            Color.clear.frame(height: 0)
        }
    }
}
