import SwiftUI

struct RootTabPage<Content: View>: View {
    let tab: TabItem
    let topInset: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        TabScrollView(tab: tab) {
            content()
                .frame(maxWidth: .infinity)
                .padding(.top, ScreenNavigationBarMetrics.contentTop(topInset))
        }
        .overlay(alignment: .top) {
            ScreenNavigationBar(title: tab.title)
                .padding(.top, topInset + ScreenNavigationBarMetrics.topSpacing)
                .allowsHitTesting(false)
        }
    }
}
