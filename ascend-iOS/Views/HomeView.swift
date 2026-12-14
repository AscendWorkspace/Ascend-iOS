import SwiftUI

struct HomeView: View {
    let topInset: CGFloat

    var body: some View {
        RootTabPage(tab: .home, topInset: topInset) {
            Color.clear.frame(height: 0)
        }
    }
}
