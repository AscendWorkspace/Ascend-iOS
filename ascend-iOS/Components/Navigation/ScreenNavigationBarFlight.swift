import SwiftUI
import UIKit

/// Unmatched capsules materialize in place. Matched equal-frame capsules
/// keep their glass and exchange foregrounds on the same independent spring.
/// Titles remain in their screen; glass samples the live moving content.
@MainActor
final class ScreenNavigationBarFlight {
    private final class Overlay: UIView {
        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            let hit = super.hitTest(point, with: event)
            return hit === self ? nil : hit
        }
    }

    /// Keep a lingering Back hit alive until UIKit has delivered its action.
    /// A spring completion during touch-down must not remove the tracking control.
    final class FlightHitButton: UIButton {
        var trackingEnded: (() -> Void)?

        override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
            super.endTracking(touch, with: event)
            notifyTrackingEnded()
        }

        override func cancelTracking(with event: UIEvent?) {
            super.cancelTracking(with: event)
            notifyTrackingEnded()
        }

        private func notifyTrackingEnded() {
            // UIKit may send touchUpInside after endTracking returns.
            DispatchQueue.main.async { [weak self] in self?.trackingEnded?() }
        }
    }

    private let overlay: Overlay
    private let top: ScreenNavigationBarRegistry
    private let bottom: ScreenNavigationBarRegistry
    private let capsules: [Capsule]
    private let sharedPlatters: [SharedPlatter]
    private var targetTop: Bool
    private var completion: (() -> Void)?
    private var restored = false
    private var changing = false

    init?(host: UIView, top: ScreenNavigationBarRegistry, bottom: ScreenNavigationBarRegistry,
          startsOnTop: Bool) {
        let topEntries = top.entries.filter { $0.value.view?.window != nil }
        let bottomEntries = bottom.entries.filter { $0.value.view?.window != nil }
        // Only lend bars that have completed layout. The Profile analytics icon
        // and the destination's back icon occupy the same standard glass circle.
        // Retain one live background for that matched pair rather than disabling
        // the entire flight or overlapping two independently rendered effects.
        guard !topEntries.isEmpty, !bottomEntries.isEmpty else { return nil }
        let matchedRoles = Set(topEntries.keys).intersection(bottomEntries.keys)
        var shared: [SharedPlatter] = []
        for role in matchedRoles {
            guard let t = topEntries[role], let b = bottomEntries[role],
                  let tv = t.view, let bv = b.view,
                  t.items.count == 1, b.items.count == 1,
                  t.tint == b.tint, t.clear == b.clear, t.isDark == b.isDark else { return nil }
            let tf = tv.convert(tv.bounds, to: host)
            let bf = bv.convert(bv.bounds, to: host)
            // Do not approximate other matched geometry or tint morphs here.
            let scale = host.window?.screen.scale ?? 1
            let tolerance = 1 / max(1, scale)
            guard tf.width > 0, tf.height > 0,
                  abs(tf.minX - bf.minX) <= tolerance,
                  abs(tf.minY - bf.minY) <= tolerance,
                  abs(tf.width - bf.width) <= tolerance,
                  abs(tf.height - bf.height) <= tolerance else { return nil }
            shared.append(SharedPlatter(
                role: role, frame: startsOnTop ? tf : bf,
                material: t.tint.material(clear: t.clear), isDark: t.isDark,
                changesContent: t.items[0].content != b.items[0].content
            ))
        }
        let reduce = UIAccessibility.isReduceMotionEnabled
        var all: [Capsule] = []
        for (isTop, entries) in [(true, topEntries), (false, bottomEntries)] {
            for (role, entry) in entries {
                guard let source = entry.view, entry.items.count == 1,
                      source.bounds.width > 0, source.bounds.height > 0 else { return nil }
                let frame = source.convert(source.bounds, to: host)
                guard host.bounds.intersects(frame) else { return nil }
                all.append(Capsule(role: role, isTop: isTop, entry: entry, frame: frame,
                                   startsOnTop: startsOnTop, reduce: reduce,
                                   drawsGlass: !matchedRoles.contains(role)))
            }
        }
        self.top = top
        self.bottom = bottom
        targetTop = startsOnTop
        capsules = all
        sharedPlatters = shared
        overlay = Overlay(frame: host.bounds)
        overlay.isAccessibilityElement = false
        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for platter in sharedPlatters { overlay.addSubview(platter.host) }
        for capsule in capsules {
            if let platter = sharedPlatters.first(where: { $0.role == capsule.role }) {
                platter.add(capsule)
            } else {
                overlay.addSubview(capsule.container)
            }
        }
        for capsule in capsules { overlay.addSubview(capsule.hitButton) }
        host.addSubview(overlay)
        for platter in sharedPlatters { platter.prepareGlass() }
        for capsule in capsules { capsule.prepareGlass() }
        top.hold()
        bottom.hold()
        CATransaction.commit()
        for capsule in capsules {
            capsule.hitButton.trackingEnded = { [weak self] in self?.checkCompletion() }
        }
        for capsule in capsules where !(capsule.isTop && capsule.role == .leading) {
            let action = capsule.activate
            capsule.activate = { [weak self] in
                self?.restore()
                action?()
            }
        }
    }

    /// Resume the same glass flight when a push has finished but its glass is
    /// still settling. Do not return the native capsules only to detach them
    /// again for the pop. The renderer, icon springs and ScalePulse stay alive.
    func resumePop(host: UIView, top: ScreenNavigationBarRegistry,
                   bottom: ScreenNavigationBarRegistry) -> Bool {
        guard !restored, completion != nil, targetTop,
              self.top === top, self.bottom === bottom,
              overlay.superview === host, overlay.bounds.size == host.bounds.size else { return false }
        completion = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        top.hold()
        bottom.hold()
        for capsule in capsules { capsule.hitButton.isHidden = true }
        CATransaction.commit()
        return true
    }

    func bringToFront(in host: UIView) {
        guard !restored, overlay.superview === host else { return }
        host.bringSubviewToFront(overlay)
    }

    func lingeringBackHit(at point: CGPoint, event: UIEvent?) -> UIView? {
        guard completion != nil, event == nil || event?.type == .touches else { return nil }
        return backHit(at: point)
    }

    func switchToTop(_ isTop: Bool, continuing: Bool) {
        guard !restored else { return }
        let changesSide = targetTop != isTop
        targetTop = isTop
        for capsule in capsules { capsule.hitButton.isHidden = true }
        changing = true
        if changesSide {
            for platter in sharedPlatters {
                platter.animate(toTop: isTop, continuing: continuing) { [weak self] in
                    self?.checkCompletion()
                }
            }
        }
        for capsule in capsules where capsule.drawsGlass {
            capsule.animate(to: capsule.isTop == isTop ? 0 : 1, continuing: continuing) { [weak self] in
                self?.checkCompletion()
            }
        }
        changing = false
        checkCompletion()
    }

    func restrictionView(at point: CGPoint) -> UIView? {
        guard !restored else { return nil }
        return capsules.first(where: { $0.isTop == targetTop && $0.frame.contains(point) })?.hitButton
    }

    func backHit(at point: CGPoint) -> UIView? {
        guard targetTop, !restored,
              let capsule = capsules.first(where: { $0.isTop && $0.role == .leading && $0.frame.contains(point) }) else { return nil }
        capsule.hitButton.isHidden = false
        return capsule.hitButton
    }

    func destinationHit(at point: CGPoint) -> UIView? {
        guard !restored, let capsule = capsules.first(where: { $0.isTop == targetTop && $0.frame.contains(point) }) else { return nil }
        capsule.hitButton.isHidden = false
        return capsule.hitButton
    }

    func screenFinished(_ completion: @escaping () -> Void) {
        if restored { completion(); return }
        self.completion = completion
        // Retain both loans until the whole flight settles. A quick Back can
        // resume this flight, including the covered screen, without reattaching
        // and immediately detaching its native effect in the same run loop.
        for capsule in capsules { capsule.hitButton.isHidden = capsule.isTop != targetTop }
        checkCompletion()
    }

    /// Like Telegram's lingering bar, a real touch on the destination bar
    /// interrupts the hold so the original UIKit control handles the press.
    func handOverIfNeeded(at point: CGPoint, event: UIEvent?) -> Bool {
        guard !restored, completion != nil,
              event == nil || event?.type == .touches,
              capsules.contains(where: { $0.isTop == targetTop && $0.frame.contains(point) }) else { return false }
        restore()
        return true
    }

    private func checkCompletion() {
        guard !restored, !changing, completion != nil,
              capsules.allSatisfy({ !$0.isAnimating && !$0.hitButton.isTracking }),
              sharedPlatters.allSatisfy({ !$0.isAnimating }) else { return }
        restore()
    }

    func restore() {
        guard !restored else { return }
        restored = true
        // One non-animated transaction: remove the temporary native material,
        // then put the original glass back. Avoid committing a model state with
        // two effects (or neither), including inside a SwiftUI animation.
        UIView.performWithoutAnimation {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            overlay.removeFromSuperview()
            top.release()
            bottom.release()
            CATransaction.commit()
        }
        let callback = completion
        completion = nil
        callback?()
    }
}
