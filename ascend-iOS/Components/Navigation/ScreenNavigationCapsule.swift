import UIKit
import QuartzCore

extension ScreenNavigationBarFlight {
    @MainActor
    final class Capsule {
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
}
