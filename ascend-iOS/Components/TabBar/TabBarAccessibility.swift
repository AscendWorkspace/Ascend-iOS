import UIKit

@MainActor
final class TabBarAccessibility {
    private var elements: [TabElement] = []
    private weak var container: TabBarNativeView?

    func update(view: TabBarNativeView, selectedTab: TabItem, isHidden: Bool) {
        if container !== view {
            container = view
            elements = TabItem.allCases.map { tab in
                TabElement(view: view, tab: tab)
            }
            view.isAccessibilityElement = false
            view.accessibilityTraits = .tabBar
            view.accessibilityElements = elements
        }

        view.accessibilityElementsHidden = isHidden
        for element in elements {
            element.accessibilityTraits = element.tab == selectedTab
                ? [.button, .selected] : [.button]
        }
    }

    private final class TabElement: UIAccessibilityElement {
        weak var tabBarView: TabBarNativeView?
        let tab: TabItem

        init(view: TabBarNativeView, tab: TabItem) {
            self.tabBarView = view
            self.tab = tab
            super.init(accessibilityContainer: view)

            isAccessibilityElement = true
            accessibilityLabel = tab.title
            accessibilityIdentifier = "tab-bar.\(tab.rawValue)"
        }

        // Compute the frame at query time, including layout and bar visibility.
        override var accessibilityFrame: CGRect {
            get {
                guard let view = tabBarView,
                      let rect = view.frameForTab(tab) else { return .zero }
                return UIAccessibility.convertToScreenCoordinates(rect, in: view)
            }
            set { super.accessibilityFrame = newValue }
        }

        override func accessibilityActivate() -> Bool {
            guard let view = tabBarView,
                  !view.accessibilityElementsHidden,
                  let action = view.onSelection else { return false }

            // Use the same activation callback as the touch recognizer.
            action(tab)
            return true
        }
    }
}
