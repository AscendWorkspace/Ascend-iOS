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
    private final class FlightHitButton: UIButton {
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

    /// Shared pulse clock for both a matched platter and a returning standalone
    /// platter. The model transform stays at identity throughout the keyframes.
    @MainActor
    private final class PlatterPulse {
        private var pulse: ScreenNavigationScalePulse?
        private var start: CFTimeInterval = 0
        private var awaitingCommit = false
        private var generation = 0
        private static let animationKey = "ascend.bar.scalePulse"

        var isAnimating: Bool { pulse != nil }

        func animate(on layer: CALayer, size: CGSize, continuing: Bool,
                     amplitude: CGFloat = 1, settled: @escaping () -> Void) {
            guard !UIAccessibility.isReduceMotionEnabled, size.width > 0, size.height > 0 else { return }
            let now = CACurrentMediaTime()
            let oldAnimation = layer.animation(forKey: Self.animationKey)
            let current: (scale: CGSize, velocity: CGSize)
            if let pulse {
                let elapsed: CFTimeInterval
                if let oldAnimation, oldAnimation.beginTime > 0 {
                    elapsed = max(0, layer.convertTime(now, from: nil) - oldAnimation.beginTime)
                } else {
                    elapsed = awaitingCommit ? 0 : max(0, now - start)
                }
                current = pulse.state(at: elapsed)
            } else {
                current = (CGSize(width: 1, height: 1), .zero)
            }
            let hadPendingCommit = awaitingCommit && (oldAnimation?.beginTime ?? 0) == 0
            let next = ScreenNavigationScalePulse(size: size,
                                                 initialScale: current.scale,
                                                 initialVelocity: current.velocity)
            generation += 1
            let token = generation
            pulse = next
            start = now
            awaitingCommit = !continuing || hadPendingCommit
            let times = next.sampleTimes
            let animation = CAKeyframeAnimation(keyPath: "transform")
            animation.values = times.map { time in
                let scale = next.state(at: time).scale
                return NSValue(caTransform3D: CATransform3DMakeScale(
                    1 + (scale.width - 1) * amplitude,
                    1 + (scale.height - 1) * amplitude, 1))
            }
            animation.keyTimes = times.map { NSNumber(value: $0 / next.duration) }
            animation.duration = next.duration
            animation.calculationMode = .linear
            animation.fillMode = .backwards
            if !awaitingCommit { animation.beginTime = layer.convertTime(now, from: nil) }

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            CATransaction.setCompletionBlock { [weak self] in
                guard let self, self.generation == token else { return }
                self.pulse = nil
                self.awaitingCommit = false
                settled()
            }
            layer.transform = CATransform3DIdentity
            layer.add(animation, forKey: Self.animationKey)
            CATransaction.commit()
        }
    }

    @MainActor
    private final class Capsule {
        let role: ScreenNavigationCapsuleRole
        let isTop: Bool
        // Matched roles have a single separate shared glass surface.
        // Keep the live effect and the blurred foreground in separate siblings.
        let drawsGlass: Bool
        let container = UIView()
        let glass = GlassBackgroundView(frame: .zero)
        let items: UIView
        let material: GlassMaterial
        let isDark: Bool
        let hitButton = FlightHitButton(frame: .zero)
        var activate: (() -> Void)?
        let frame: CGRect
        let blur: NSObject?
        let maxScaleX: CGFloat
        let maxScaleY: CGFloat
        let reduce: Bool
        var target: CGFloat
        var running: ScreenNavigationCurve?
        private let arrivalPulse = PlatterPulse()
        var isAnimating: Bool { running != nil || arrivalPulse.isAnimating }
        var generation = 0
        var start: CFTimeInterval = 0
        var atCommit = false

        init(role: ScreenNavigationCapsuleRole, isTop: Bool, entry: ScreenNavigationBarRegistry.Entry,
             frame: CGRect, startsOnTop: Bool, reduce: Bool, drawsGlass: Bool) {
            self.role = role
            self.isTop = isTop
            self.frame = frame
            self.reduce = reduce
            self.drawsGlass = drawsGlass
            target = isTop == startsOnTop ? 0 : 1
            // Telegram's matched items shrink to 0.2; unmatched items grow to 1.2.
            maxScaleX = reduce ? 1 : (drawsGlass ? min(1.2, 1 + 16 / max(1, frame.width)) : 0.2)
            maxScaleY = reduce ? 1 : (drawsGlass ? min(1.2, 1 + 16 / max(1, frame.height)) : 0.2)
            blur = reduce ? nil : Self.makeBlur()
            material = entry.tint.material(clear: entry.clear)
            isDark = entry.isDark
            items = GlassNavigationButtonNativeView.makeTransitionItemsView(
                item: entry.items[0], tint: entry.tint, size: frame.size
            )
            container.frame = frame
            container.isUserInteractionEnabled = false
            container.overrideUserInterfaceStyle = entry.isDark ? .dark : .light
            glass.frame = container.bounds
            glass.isUserInteractionEnabled = false
            hitButton.frame = frame
            hitButton.isAccessibilityElement = false
            hitButton.isHidden = true
            // A transparent rendered pixel keeps the back hole hittable on iOS 26+.
            hitButton.layer.contents = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { _ in }.cgImage
            activate = entry.items.first?.action
            hitButton.addAction(UIAction { [weak self] _ in self?.activate?() }, for: .touchUpInside)
        }

        /// The effect must join the live window hierarchy before installing its
        /// material and before suppressing the corresponding on-screen capsule.
        func prepareGlass() {
            // An absent platter must really be absent, not a transparent effect.
            if target == 0 {
                attachVisuals()
                apply(0)
            }
        }

        private func attachVisuals() {
            guard items.superview !== container else { return }
            if drawsGlass {
                glass.frame = container.bounds
                container.addSubview(glass)
                glass.update(material: material, isDark: isDark, isInteractive: false)
                glass.setNeedsLayout()
                glass.layoutIfNeeded()
            }
            container.addSubview(items)
        }

        private static func makeBlur() -> NSObject? {
            guard let cls = NSClassFromString("CAFilter") as AnyObject as? NSObjectProtocol else { return nil }
            let selector = NSSelectorFromString("filterWithType:")
            guard cls.responds(to: selector),
                  let filter = cls.perform(selector, with: "gaussianBlur")?.takeUnretainedValue() as? NSObject else { return nil }
            filter.setValue(NSNumber(value: 0), forKey: "inputRadius")
            return filter
        }

        private func transform(_ amount: CGFloat) -> CATransform3D {
            CATransform3DMakeScale(1 + amount * (maxScaleX - 1), 1 + amount * (maxScaleY - 1), 1)
        }

        private func apply(_ amount: CGFloat, keepGlassLive: Bool = false,
                           blursItems: Bool = true) {
            let d = min(1, max(0, amount))
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            // UIKit may stop drawing an effect whose model hierarchy is fully
            // transparent, even if its presentation opacity is still visible.
            // While flying, the effect stays live; its own keyframes do the fade.
            if drawsGlass {
                glass.layer.opacity = keepGlassLive ? 1 : Float(1 - d)
                glass.layer.transform = transform(amount)
            }
            items.layer.opacity = Float(1 - d)
            items.layer.transform = transform(amount)
            if blursItems, let blur, d > 0 || keepGlassLive {
                blur.setValue(NSNumber(value: Double(d * 10)), forKey: "inputRadius")
                items.layer.filters = [blur]
            } else {
                // Clearing the model radius alone is insufficient while an old
                // render-server keyframe still owns the filter's inputRadius.
                items.layer.removeAnimation(forKey: "ascend.bar.filters.gaussianBlur.inputRadius")
                items.layer.filters = nil
                blur?.setValue(NSNumber(value: 0), forKey: "inputRadius")
            }
            CATransaction.commit()
        }

        private func finishVisuals(at amount: CGFloat) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            apply(amount)
            for layer in [glass.layer, items.layer] {
                for key in ["opacity", "transform", "filters.gaussianBlur.inputRadius"] {
                    layer.removeAnimation(forKey: "ascend.bar." + key)
                }
            }
            // A leaving platter is no longer drawn after its spring settles.
            // This also prevents a retained native effect from briefly flashing
            // when the next animation changes its model opacity.
            if amount == 1 {
                glass.removeFromSuperview()
                items.removeFromSuperview()
            } else {
                items.layer.filters = nil
            }
            CATransaction.commit()
        }

        // A matched pair is baked by its platter, never by two independent
        // capsule clocks. Keep both item hosts attached until that bake settles.
        func prepareMatched(to amount: CGFloat) {
            target = amount
            attachVisuals()
            apply(amount, keepGlassLive: true, blursItems: blur != nil)
        }

        func installMatched(amounts: [CGFloat], timing: [NSNumber],
                            duration: CFTimeInterval, origin: CFTimeInterval?) {
            func install(_ key: String, _ values: [Any]) {
                let a = CAKeyframeAnimation(keyPath: key)
                a.values = values
                a.keyTimes = timing
                a.duration = duration
                a.calculationMode = .linear
                a.fillMode = .both
                // Keep the terminal sample available until the entire platter
                // settles; a late completion must not expose the model early.
                a.isRemovedOnCompletion = false
                if let origin { a.beginTime = items.layer.convertTime(origin, from: nil) }
                items.layer.add(a, forKey: "ascend.bar." + key)
            }
            install("opacity", amounts.map { NSNumber(value: Double(1 - $0)) })
            install("transform", amounts.map { NSValue(caTransform3D: transform($0)) })
            if blur != nil {
                install("filters.gaussianBlur.inputRadius", amounts.map { NSNumber(value: Double($0 * 10)) })
            }
        }

        func finishMatched(to amount: CGFloat) {
            finishVisuals(at: amount)
        }

        private func presentedState() -> ScreenNavigationState {
            guard let running else { return .init(value: target) }
            let layer = drawsGlass ? glass.layer : items.layer
            let elapsed: Double
            if let animation = layer.animation(forKey: "ascend.bar.opacity"), animation.beginTime > 0 {
                elapsed = max(0, layer.convertTime(CACurrentMediaTime(), from: nil) - animation.beginTime)
            } else {
                elapsed = atCommit ? 0 : max(0, CACurrentMediaTime() - start)
            }
            return running.state(at: elapsed)
        }

        func animate(to newTarget: CGFloat, continuing: Bool, settled: @escaping () -> Void) {
            guard target != newTarget else { return }
            let initial = presentedState()
            let clockLayer = drawsGlass ? glass.layer : items.layer
            let pendingCommit = running != nil && atCommit
                && (clockLayer.animation(forKey: "ascend.bar.opacity")?.beginTime ?? 0) == 0
            // Standalone arrivals (such as Edit on a pop) keep their text sharp.
            // An interrupted dematerialization must not carry its blur velocity
            // into the return. Presence and scale still carry their spring state.
            let blursItems = blur != nil && !(drawsGlass && newTarget == 0)
            target = newTarget
            let spring = ScreenNavigationSpring(response: 0.416, dampingRatio: reduce ? 1 : 0.75)
            let curve = ScreenNavigationCurve(initial: initial, target: newTarget, spring: spring, clamps: !drawsGlass,
                                              restValue: 0.001, restVelocity: 0.01)
            generation += 1
            let token = generation
            running = curve
            start = CACurrentMediaTime()
            atCommit = !continuing || pendingCommit
            guard curve.duration > 0 else {
                running = nil
                finishVisuals(at: newTarget)
                settled()
                return
            }
            CATransaction.begin()
            CATransaction.setCompletionBlock { [weak self] in
                guard let self, self.generation == token else { return }
                self.running = nil
                self.finishVisuals(at: newTarget)
                settled()
            }
            CATransaction.setDisableActions(true)
            attachVisuals()
            apply(newTarget, keepGlassLive: true, blursItems: blursItems)
            // A standalone capsule on the revealed screen has no matched
            // platter to trigger ScalePulse (for example Profile's Edit).
            // Give it the same spring timing on return. Materialization already
            // scales the children, so reduce the additional pulse amplitude to
            // avoid stacking two full-size swells (roughly 30% instead of 20%).
            // Do not touch the live glass's opacity or foreground blur here.
            if drawsGlass, !isTop, newTarget == 0, !reduce {
                arrivalPulse.animate(on: container.layer, size: frame.size,
                                     continuing: continuing, amplitude: 0.65, settled: settled)
            }
            func install(_ layer: CALayer, key: String, values: [Any], holdEnd: Bool = false) {
                let a = CAKeyframeAnimation(keyPath: key)
                a.values = values
                a.keyTimes = curve.keyTimes
                a.duration = curve.duration
                a.calculationMode = .linear
                a.fillMode = holdEnd ? .both : .backwards
                a.isRemovedOnCompletion = !holdEnd
                if !atCommit { a.beginTime = layer.convertTime(start, from: nil) }
                layer.add(a, forKey: "ascend.bar." + key)
            }
            let opacities = curve.samples.map { NSNumber(value: Double(1 - min(1, max(0, $0)))) }
            let transforms = curve.samples.map { NSValue(caTransform3D: transform($0)) }
            if drawsGlass {
                install(glass.layer, key: "opacity", values: opacities, holdEnd: true)
                install(glass.layer, key: "transform", values: transforms)
            }
            install(items.layer, key: "opacity", values: opacities)
            install(items.layer, key: "transform", values: transforms)
            if blursItems {
                install(items.layer, key: "filters.gaussianBlur.inputRadius", values: curve.samples.map { NSNumber(value: Double(min(1, max(0, $0)) * 10)) })
            }
            CATransaction.commit()
        }
    }

    /// One live glass shape and its two foregrounds share the same scale pulse.
    /// No alpha is applied to the host: native glass must stay in the hierarchy.
    @MainActor
    private final class SharedPlatter {
        let role: ScreenNavigationCapsuleRole
        let host: UIView
        let glass: GlassBackgroundView
        let material: GlassMaterial
        let isDark: Bool
        let changesContent: Bool
        private var members: [Capsule] = []
        private var motion: ScreenNavigationMatchedMotion?
        private let marker = CALayer()
        private var generation = 0
        private var origin: CFTimeInterval?
        private static let clockKey = "ascend.bar.matchedClock"
        private static let pulseKey = "ascend.bar.matchedPulse"
        var isAnimating: Bool { motion != nil }

        init(role: ScreenNavigationCapsuleRole, frame: CGRect,
             material: GlassMaterial, isDark: Bool, changesContent: Bool) {
            self.role = role
            self.material = material
            self.isDark = isDark
            self.changesContent = changesContent
            host = UIView(frame: frame)
            host.isUserInteractionEnabled = false
            host.overrideUserInterfaceStyle = isDark ? .dark : .light
            glass = GlassBackgroundView(frame: CGRect(origin: .zero, size: frame.size))
            glass.isUserInteractionEnabled = false
            host.addSubview(glass)
            // A non-drawing marker has the same lifetime as the platter, not
            // either disappearing icon. Its resolved beginTime remains readable.
            marker.frame = CGRect(x: 0, y: 0, width: 1, height: 1)
            host.layer.addSublayer(marker)
        }

        func prepareGlass() {
            glass.update(material: material, isDark: isDark, isInteractive: false)
            glass.setNeedsLayout()
            glass.layoutIfNeeded()
        }

        func add(_ capsule: Capsule) {
            members.append(capsule)
            capsule.container.frame = host.bounds
            host.addSubview(capsule.container)
        }

        private func resolveOrigin() {
            guard origin == nil,
                  let animation = marker.animation(forKey: Self.clockKey),
                  animation.beginTime > 0 else { return }
            origin = marker.convertTime(animation.beginTime, to: nil)
        }

        func animate(toTop: Bool, continuing: Bool, settled: @escaping () -> Void) {
            guard let top = members.first(where: { $0.isTop }) else { return }
            resolveOrigin()
            let now = CACurrentMediaTime()
            let elapsed = origin.map { max(0, now - $0) } ?? 0
            let initial = motion?.progress.state(at: elapsed)
                ?? ScreenNavigationState(value: top.target == 0 ? 1 : 0)
            let scale: (scale: CGSize, velocity: CGSize) = motion?.scale(at: elapsed)
                ?? (CGSize(width: 1, height: 1), .zero)
            let pendingCommit = motion != nil && origin == nil
            let next = ScreenNavigationMatchedMotion(initial: initial, toTop: toTop,
                size: host.bounds.size, initialScale: scale.scale, initialScaleVelocity: scale.velocity,
                pulseEnabled: changesContent, reduceMotion: UIAccessibility.isReduceMotionEnabled)
            generation += 1
            let token = generation
            origin = continuing && !pendingCommit ? now : nil
            motion = next
            guard next.duration > 0 else {
                finish(toTop: toTop)
                settled()
                return
            }
            let times = next.sampleTimes
            let keyTimes = times.map { NSNumber(value: $0 / next.duration) }
            let bakeOrigin = origin
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for capsule in members {
                capsule.prepareMatched(to: capsule.isTop == toTop ? 0 : 1)
                capsule.installMatched(amounts: times.map {
                    let amounts = next.amounts(at: $0)
                    return capsule.isTop ? amounts.top : amounts.bottom
                }, timing: keyTimes, duration: next.duration, origin: bakeOrigin)
            }
            host.layer.transform = CATransform3DIdentity
            let pulse = CAKeyframeAnimation(keyPath: "transform")
            pulse.values = times.map { time in
                let scale = next.scale(at: time).scale
                return NSValue(caTransform3D: CATransform3DMakeScale(scale.width, scale.height, 1))
            }
            pulse.keyTimes = keyTimes
            pulse.duration = next.duration
            pulse.calculationMode = .linear
            pulse.fillMode = .both
            pulse.isRemovedOnCompletion = false
            if let bakeOrigin { pulse.beginTime = host.layer.convertTime(bakeOrigin, from: nil) }
            host.layer.add(pulse, forKey: Self.pulseKey)

            let clock = CABasicAnimation(keyPath: "position.x")
            clock.fromValue = 0.0
            clock.toValue = 1.0
            clock.duration = next.duration
            clock.timingFunction = CAMediaTimingFunction(name: .linear)
            clock.fillMode = .both
            clock.isRemovedOnCompletion = false
            if let bakeOrigin { clock.beginTime = marker.convertTime(bakeOrigin, from: nil) }
            // Only the marker owns completion. Neither icon can finish the
            // group just because its opacity or transform has stopped changing.
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            CATransaction.setCompletionBlock { [weak self] in
                guard let self, self.generation == token else { return }
                self.finish(toTop: toTop)
                settled()
            }
            marker.add(clock, forKey: Self.clockKey)
            CATransaction.commit()
            CATransaction.commit()
        }

        private func finish(toTop: Bool) {
            motion = nil
            origin = nil
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for capsule in members { capsule.finishMatched(to: capsule.isTop == toTop ? 0 : 1) }
            host.layer.transform = CATransform3DIdentity
            host.layer.removeAnimation(forKey: Self.pulseKey)
            marker.removeAnimation(forKey: Self.clockKey)
            CATransaction.commit()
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
