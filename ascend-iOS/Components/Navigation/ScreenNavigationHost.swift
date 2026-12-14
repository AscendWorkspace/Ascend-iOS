import SwiftUI
import UIKit

/// A UIKit container owns the application screen stack. SwiftUI views are screen
/// content, not the transition container. The tab root is kept alive on push.
struct ScreenNavigationHost: UIViewControllerRepresentable {
    @Environment(\.colorScheme) private var colorScheme

    func makeUIViewController(context: Context) -> ScreenNavigationController {
        let controller = ScreenNavigationController()
        controller.synchronizeInterfaceStyle(colorScheme == .dark ? .dark : .light)
        let registry = ScreenNavigationBarRegistry()
        let root = UIHostingController(rootView: TabRootView(
            onAppearance: { [weak controller] in controller?.openAppearance() },
            onAnalytics: { [weak controller] in controller?.openAnalytics() },
            onTabNavigationStarted: { [weak controller] in controller?.tabNavigationStarted() }
        ).environment(\.screenNavigationBarRegistry, registry))
        controller.installRoot(root, registry: registry)
        return controller
    }

    func updateUIViewController(_ controller: ScreenNavigationController, context: Context) {
        controller.synchronizeInterfaceStyle(colorScheme == .dark ? .dark : .light)
    }
}
