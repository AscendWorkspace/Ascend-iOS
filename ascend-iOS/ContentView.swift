import SwiftUI

struct ContentView: View {

    @State private var controller = TabBarController()
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var swipeController = TabSwipeController()

    private let tabBarHeight: CGFloat = 64
    private let tabBarSideInset: CGFloat = 21

    var body: some View {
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
                        .offset(x: swipeController.pageBaseOffset(tab, width: geometry.size.width))
                        .allowsHitTesting(
                            controller.selectedTab == tab && !swipeController.isSettling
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
            .modifier(TabSwipeOffset(
                x: swipeController.pageTranslation(
                    width: geometry.size.width,
                    selectedTab: controller.selectedTab
                ),
                generation: swipeController.swipeGeneration,
                presentation: swipeController.swipePresentation
            ))
            .clipped()
            .contentShape(Rectangle())
            .gesture(
                TabSwipeGesture(
                    canBegin: { direction in
                        swipeController.canBeginSwipe(
                            direction,
                            horizontalSizeClass: horizontalSizeClass,
                            controller: controller
                        )
                    },
                    onEvent: { event in
                        swipeController.handleSwipe(
                            event,
                            width: geometry.size.width,
                            controller: controller,
                            reduceMotion: reduceMotion
                        )
                    }
                )
            )
            .onChange(of: geometry.size.width) { _, _ in
                swipeController.resetSwipe()
            }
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
                reduceMotion ? nil : TabBarController.slideAnimation,
                value: controller.isTabBarHidden
            )
            .overlay(alignment: .bottom) {
                TabBarComponent(
                    selectedTab: Binding(
                        get: { controller.selectedTab },
                        set: { tab in
                            swipeController.resetSwipe()
                            controller.activate(tab)
                        }
                    ),
                    isHidden: controller.isTabBarHidden
                )
                .frame(height: tabBarHeight)
                .padding(.horizontal, tabBarSideInset)
                .offset(
                    y: controller.isTabBarHidden
                        ? tabBarHeight + safeBottom + 12
                        : safeBottom - bottomInset
                )
                .animation(
                    reduceMotion ? nil : TabBarController.slideAnimation,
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
