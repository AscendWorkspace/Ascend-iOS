import SwiftUI

struct ContentView: View {
    var body: some View {
        ScreenNavigationHost()
            .ignoresSafeArea(.container)
    }
}

/// The tab interface is the root screen of the application navigation stack.
struct TabRootView: View {
    let onAppearance: () -> Void
    let onAnalytics: () -> Void
    let onTabNavigationStarted: () -> Void

    @State private var controller = TabBarController()
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var swipeController = TabSwipeController()

    private let tabBarHeight: CGFloat = 64
    private let tabBarSideInset: CGFloat = 21

    var body: some View {
        GeometryReader { geometry in
            let safeTop = geometry.safeAreaInsets.top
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
                    tabContent(tab, topInset: safeTop)
                        .frame(
                            maxWidth: .infinity,
                            maxHeight: .infinity
                        )
                        // Only Profile scrolls into the status-bar region.
                        .padding(.top, tab == .profile ? 0 : safeTop)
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
                        if case .began = event {
                            onTabNavigationStarted()
                        }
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
            // Expand the clipped page viewport, not just the Profile scroll view.
            .ignoresSafeArea(.container, edges: .top)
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
                            if tab != controller.selectedTab {
                                onTabNavigationStarted()
                            }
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
        // Keep the entire root, including the home-indicator area and the
        // transparent tab bar inset, on the same background as its pages.
        .background {
            Color(uiColor: .systemGroupedBackground)
                .ignoresSafeArea(.container)
        }
        .onChange(of: controller.selectedTab) { _, _ in
            // Also cover selection changes not initiated by the tab bar.
            onTabNavigationStarted()
        }
        .environment(controller)
    }

    @ViewBuilder
    private func tabContent(_ tab: TabItem, topInset: CGFloat) -> some View {
        switch tab {
        case .home:
            HomeView()

        case .skills:
            SkillsView()

        case .quests:
            QuestsView()

        case .profile:
            ProfileView(
                topInset: topInset,
                showsNavigation: swipeController.isPageParticipating(
                    .profile, selectedTab: controller.selectedTab
                ),
                onAppearance: onAppearance,
                onAnalytics: onAnalytics
            )
        }
    }
}

#Preview {
    ContentView()
}
