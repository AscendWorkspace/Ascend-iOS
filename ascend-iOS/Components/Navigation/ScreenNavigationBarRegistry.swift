import SwiftUI
import UIKit

private struct ScreenNavigationBarRegistryKey: EnvironmentKey {
    static let defaultValue: ScreenNavigationBarRegistry? = nil
}

extension EnvironmentValues {
    var screenNavigationBarRegistry: ScreenNavigationBarRegistry? {
        get { self[ScreenNavigationBarRegistryKey.self] }
        set { self[ScreenNavigationBarRegistryKey.self] = newValue }
    }
}

/// The hosting view retains its layout. Only its native capsule is suppressed
/// while the transition draws the same content in a separate live glass layer.
@MainActor
final class ScreenNavigationBarRegistry {
    final class Entry {
        weak var view: GlassNavigationButtonNativeView?
        let items: [GlassNavigationButtonItem]
        let tint: GlassNavigationButtonTint
        let clear: Bool
        let isDark: Bool
        let isRightToLeft: Bool

        init(view: GlassNavigationButtonNativeView, items: [GlassNavigationButtonItem],
             tint: GlassNavigationButtonTint, clear: Bool, isDark: Bool, isRightToLeft: Bool) {
            self.view = view
            self.items = items
            self.tint = tint
            self.clear = clear
            self.isDark = isDark
            self.isRightToLeft = isRightToLeft
        }
    }

    private(set) var entries: [ScreenNavigationCapsuleRole: Entry] = [:]
    private var held = false
    private struct HeldView {
        weak var view: GlassNavigationButtonNativeView?
        let interaction: Bool
        let accessibilityHidden: Bool
    }
    private var heldViews: [ObjectIdentifier: HeldView] = [:]

    func register(role: ScreenNavigationCapsuleRole, view: GlassNavigationButtonNativeView,
                  items: [GlassNavigationButtonItem], tint: GlassNavigationButtonTint,
                  clear: Bool, isDark: Bool, isRightToLeft: Bool) {
        entries[role] = Entry(view: view, items: items, tint: tint, clear: clear,
                              isDark: isDark, isRightToLeft: isRightToLeft)
        if held { hide(view) }
    }

    private func hide(_ view: GlassNavigationButtonNativeView) {
        let key = ObjectIdentifier(view)
        if heldViews[key] == nil {
            heldViews[key] = HeldView(view: view, interaction: view.isUserInteractionEnabled,
                                      accessibilityHidden: view.accessibilityElementsHidden)
        }
        view.setTransitionPlatterDetached(true)
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
    }

    func hold() {
        held = true
        for entry in entries.values {
            if let view = entry.view { hide(view) }
        }
    }

    func release() {
        held = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for entry in heldViews.values {
            entry.view?.setTransitionPlatterDetached(false)
            entry.view?.isUserInteractionEnabled = entry.interaction
            entry.view?.accessibilityElementsHidden = entry.accessibilityHidden
        }
        heldViews.removeAll()
        CATransaction.commit()
    }
}
