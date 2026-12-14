import Foundation
import QuartzCore

/// Samples the existing lens trajectory and deformation without modifying layers.
struct LiquidLensMotionPlan {

    private static let flexResponse: CGFloat = 0.48
    private static let flexDamping: CGFloat = 0.82

    struct Sample {
        var position: CGFloat
        var velocity: CGFloat

        var scaleX: CGFloat
        var scaleY: CGFloat
        var drift: CGFloat

        var flexVelocity: CGFloat
        var deformation: CGFloat
    }

    let startTime: CFTimeInterval
    let interval: TimeInterval
    let samples: [Sample]

    func sample(
        at time: CFTimeInterval
    ) -> Sample {
        let elapsed = max(0, time - startTime)

        let index = min(
            Int(elapsed / interval),
            samples.count - 1
        )

        return samples[index]
    }

    // MARK: - Motion Curve

    private static func movementProgress(
        _ fraction: CGFloat
    ) -> CGFloat {
        let fraction = min(max(fraction, 0), 1)

        func bezier(
            _ t: CGFloat,
            _ a: CGFloat,
            _ b: CGFloat
        ) -> CGFloat {
            let u = 1 - t

            return 3 * u * u * t * a
                + 3 * u * t * t * b
                + t * t * t
        }

        var lower: CGFloat = 0
        var upper: CGFloat = 1

        for _ in 0..<20 {
            let middle = (lower + upper) / 2

            let x = bezier(
                middle,
                0.380,
                0.125
            )

            if x < fraction {
                lower = middle
            } else {
                upper = middle
            }
        }

        return bezier(
            (lower + upper) / 2,
            0.700,
            1.000
        )
    }

    // MARK: - Motion Planning

    static func make(
        from initial: Sample,
        to target: CGFloat,
        duration: TimeInterval,
        flexEnabled: Bool,
        startTime: CFTimeInterval,
        liftedWidth: CGFloat
    ) -> LiquidLensMotionPlan {
        let interval: TimeInterval = 1.0 / 120.0

        let totalDuration =
            duration + (flexEnabled ? 0.65 : 0)

        let frameCount = max(
            2,
            Int(ceil(totalDuration / interval))
        )

        let dt = CGFloat(interval)

        let omega = 2 * CGFloat.pi / flexResponse
        let stiffness = omega * omega
        let friction = 2 * flexDamping * omega

        var deformation = initial.deformation
        var flexVelocity = initial.flexVelocity

        var previousPosition = initial.position
        var filteredVelocity = initial.velocity

        var filteredAcceleration: CGFloat = 0

        var previousDrift = initial.drift

        var samples: [Sample] = [initial]

        let distance = target - initial.position

        let startingCurveVelocity =
            distance * (0.700 / 0.380)
            / CGFloat(max(duration, 0.001))

        let carriedVelocity =
            initial.velocity - startingCurveVelocity

        for frame in 1...frameCount {
            let time = Double(frame) * interval

            let fraction = CGFloat(
                min(time / max(duration, 0.001), 1)
            )

            let progress = movementProgress(fraction)

            let remaining = 1 - fraction

            let momentum =
                carriedVelocity
                * CGFloat(time)
                * remaining
                * remaining
                * exp(-4 * fraction)

            let currentPosition =
                initial.position
                + distance * progress
                + momentum

            let rawVelocity =
                (currentPosition - previousPosition) / dt

            let oldVelocity = filteredVelocity

            filteredVelocity +=
                (rawVelocity - filteredVelocity) * 0.3

            let acceleration =
                (abs(filteredVelocity) - abs(oldVelocity))
                / dt

            filteredAcceleration +=
                (acceleration - filteredAcceleration) * 0.3

            let targetDeformation: CGFloat

            if flexEnabled && time <= duration {
                targetDeformation = min(
                    max(filteredAcceleration / 2250, -1),
                    1
                )
            } else {
                targetDeformation = 0
            }

            let force =
                stiffness * (
                    targetDeformation - deformation
                )
                - friction * flexVelocity

            flexVelocity += force * dt
            deformation += flexVelocity * dt

            let scaleX: CGFloat

            if deformation >= 0 {
                scaleX = 1 + deformation * 0.15
            } else {
                scaleX = 1 + deformation * 0.20
            }

            let scaleY =
                1 - deformation * 0.20

            let direction: CGFloat

            if abs(filteredVelocity) < 1 {
                direction = 0
            } else {
                direction = filteredVelocity > 0 ? 1 : -1
            }

            let targetDrift =
                -(scaleX - 1)
                * liftedWidth
                * 0.5
                * direction

            previousDrift +=
                (targetDrift - previousDrift) * 0.18

            samples.append(
                Sample(
                    position: currentPosition,
                    velocity: filteredVelocity,
                    scaleX: scaleX,
                    scaleY: scaleY,
                    drift: previousDrift,
                    flexVelocity: flexVelocity,
                    deformation: deformation
                )
            )

            previousPosition = currentPosition
        }

        samples[samples.count - 1] = Sample(
            position: target,
            velocity: 0,
            scaleX: 1,
            scaleY: 1,
            drift: 0,
            flexVelocity: 0,
            deformation: 0
        )

        return LiquidLensMotionPlan(
            startTime: startTime,
            interval: interval,
            samples: samples
        )
    }
}
