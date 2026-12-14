import SwiftUI

struct ContentView: View {

    @State private var controller = TabBarController()

    private let tabBarHeight: CGFloat = 64
    private let tabBarSideInset: CGFloat = 21

    var body: some View {
        @Bindable var controller = controller

        GeometryReader { geometry in
            let safeBottom = geometry.safeAreaInsets.bottom

            let bottomInset = max(
                21,
                safeBottom - 13
            )

            let contentInset = max(
                0,
                tabBarHeight + bottomInset - safeBottom
            )

            ZStack {
                ForEach(TabItem.allCases) { tab in
                    tabContent(tab)
                        .frame(
                            maxWidth: .infinity,
                            maxHeight: .infinity
                        )
                        .opacity(
                            controller.selectedTab == tab ? 1 : 0
                        )
                        .allowsHitTesting(
                            controller.selectedTab == tab
                        )
                        .accessibilityHidden(
                            controller.selectedTab != tab
                        )
                }
            }
            .frame(
                maxWidth: .infinity,
                maxHeight: .infinity
            )
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Color.clear
                    .frame(
                        height: controller.isTabBarHidden
                            ? 0
                            : contentInset
                    )
                    .allowsHitTesting(false)
            }
            .animation(
                TabBarController.slideAnimation,
                value: controller.isTabBarHidden
            )
            .overlay(alignment: .bottom) {
                TabBarComponent(
                    selectedTab: $controller.selectedTab
                )
                .frame(height: tabBarHeight)
                .padding(.horizontal, tabBarSideInset)
                .offset(
                    y: controller.isTabBarHidden
                        ? tabBarHeight + safeBottom + 12
                        : safeBottom - bottomInset
                )
                .animation(
                    TabBarController.slideAnimation,
                    value: controller.isTabBarHidden
                )
                .allowsHitTesting(
                    !controller.isTabBarHidden
                )
                .accessibilityHidden(
                    controller.isTabBarHidden
                )
            }
        }
        .environment(controller)
    }

    @ViewBuilder
    private func tabContent(_ tab: TabItem) -> some View {
        switch tab {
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
}

#Preview {
    ContentView()
}
