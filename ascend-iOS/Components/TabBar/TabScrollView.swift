import SwiftUI

struct TabScrollView<Content: View>: View {
    let tab: TabItem
    @ViewBuilder let content: () -> Content

    @Environment(TabBarController.self) private var controller: TabBarController?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var position = ScrollPosition(edge: .top)

    var body: some View {
        ScrollView {
            content()
        }
        .scrollPosition($position)
        .onChange(of: controller?.reselectRevision(for: tab) ?? 0) { _, _ in
            guard controller?.selectedTab == tab else { return }
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) {
                position.scrollTo(edge: .top)
            }
        }
    }
}
