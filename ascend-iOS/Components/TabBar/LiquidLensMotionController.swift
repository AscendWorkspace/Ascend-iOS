import UIKit
import QuartzCore

/// Owns the motion timeline and applies synchronized lens and punchout keyframes.
@MainActor
final class LiquidLensMotionController {

    private var motionPlan: LiquidLensMotionPlan?

    func move(
        lensLayer: CALayer,
        punchoutLayer: CALayer,
        to center: CGPoint,
        duration: TimeInterval,
        flexEnabled: Bool,
        liftedWidth: CGFloat
    ) {
        let layers = [
            lensLayer,
            punchoutLayer
        ]

        if duration <= 0 {
            motionPlan = nil

            CATransaction.begin()
            CATransaction.setDisableActions(true)

            for layer in layers {
                layer.removeAnimation(
                    forKey: "lensPosition"
                )

                layer.removeAnimation(
                    forKey: "lensFlex"
                )

                layer.position = center
                layer.transform = CATransform3DIdentity
            }

            CATransaction.commit()

            return
        }

        let now = CACurrentMediaTime()

        let presentation =
            lensLayer.presentation() ?? lensLayer

        let initial = motionPlan?.sample(at: now)
            ?? LiquidLensMotionPlan.Sample(
                position: presentation.position.x,
                velocity: 0,
                scaleX: 1,
                scaleY: 1,
                drift: 0,
                flexVelocity: 0,
                deformation: 0
            )

        let plan = LiquidLensMotionPlan.make(
            from: initial,
            to: center.x,
            duration: duration,
            flexEnabled: flexEnabled,
            startTime: now,
            liftedWidth: liftedWidth
        )

        motionPlan = plan

        let animationDuration =
            Double(plan.samples.count - 1)
            * plan.interval

        let positions: [NSValue] = plan.samples.map {
            sample in

            NSValue(
                cgPoint: CGPoint(
                    x: sample.position,
                    y: center.y
                )
            )
        }

        let transforms: [NSValue] = plan.samples.map {
            sample in

            var transform = CATransform3DMakeScale(
                sample.scaleX,
                sample.scaleY,
                1
            )

            transform.m41 = sample.drift

            return NSValue(
                caTransform3D: transform
            )
        }

        let keyTimes: [NSNumber] = plan.samples.indices.map {
            index in

            NSNumber(
                value: Double(index)
                    / Double(plan.samples.count - 1)
            )
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        for layer in layers {
            layer.position = center
            layer.transform = CATransform3DIdentity

            let positionAnimation = CAKeyframeAnimation(
                keyPath: "position"
            )

            positionAnimation.values = positions
            positionAnimation.keyTimes = keyTimes
            positionAnimation.duration = animationDuration

            positionAnimation.calculationMode = .linear

            positionAnimation.beginTime =
                layer.convertTime(now, from: nil)

            let flexAnimation = CAKeyframeAnimation(
                keyPath: "transform"
            )

            flexAnimation.values = transforms
            flexAnimation.keyTimes = keyTimes
            flexAnimation.duration = animationDuration

            flexAnimation.calculationMode = .linear

            flexAnimation.beginTime =
                layer.convertTime(now, from: nil)

            layer.add(
                positionAnimation,
                forKey: "lensPosition"
            )

            layer.add(
                flexAnimation,
                forKey: "lensFlex"
            )
        }

        CATransaction.commit()
    }
}
