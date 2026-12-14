import SwiftUI
import Observation

@MainActor
@Observable
final class TabBarController {

    var selectedTab: TabItem = .home

    private var hiddenTabs: Set<TabItem> = []

    static let slideAnimation = Animation.timingCurve(
        0.33, 0.52,
        0.25, 0.99,
        duration: 0.4
    )

    var isTabBarHidden: Bool {
        hiddenTabs.contains(selectedTab)
    }

    func setTabBarHidden(
        _ hidden: Bool,
        for tab: TabItem
    ) {
        if hidden {
            hiddenTabs.insert(tab)
        } else {
            hiddenTabs.remove(tab)
        }
    }

    func setTabBarHidden(_ hidden: Bool) {
        setTabBarHidden(
            hidden,
            for: selectedTab
        )
    }

    func select(_ tab: TabItem) {
        selectedTab = tab
    }
}
