import UIKit
import QuartzCore

extension ScreenNavigationBarFlight {
    /// One live glass shape and its two foregrounds share the same scale pulse.
    /// No alpha is applied to the host: native glass must stay in the hierarchy.
    @MainActor
    final class SharedPlatter {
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
}
