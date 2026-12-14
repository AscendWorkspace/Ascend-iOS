import SwiftUI
import Observation

@MainActor
@Observable
final class TabBarController {

    private(set) var selectedTab: TabItem = .home

    private var hiddenTabs: Set<TabItem> = []
    private var swipeDisabledTabs: Set<TabItem> = []
    private var reselectRevisions: [TabItem: Int] = [:]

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

    var isTabSwipeEnabled: Bool {
        !isTabBarHidden && !swipeDisabledTabs.contains(selectedTab)
    }

    func setTabSwipeEnabled(_ enabled: Bool, for tab: TabItem) {
        if enabled {
            swipeDisabledTabs.remove(tab)
        } else {
            swipeDisabledTabs.insert(tab)
        }
    }

    func reselectRevision(for tab: TabItem) -> Int {
        reselectRevisions[tab, default: 0]
    }

    func activate(_ tab: TabItem) {
        if selectedTab == tab {
            reselectRevisions[tab, default: 0] &+= 1
        } else {
            select(tab)
        }
    }

    func select(_ tab: TabItem) {
        selectedTab = tab
    }
}
