import Foundation
import CoreGraphics

/// Transition progress is measured in screen widths; zero is the visible top screen.
/// Parameters match the Telegram / UIKit slide transition, not SwiftUI's default spring.
struct ScreenNavigationSpring {
    let response: CGFloat
    let dampingRatio: CGFloat

    static let tap = Self(response: 0.3, dampingRatio: 1)
    static let release = Self(response: 0.3, dampingRatio: 0.85)
    static let tracking = Self(response: 0.08, dampingRatio: 0.85)

    func step(_ state: ScreenNavigationState, toward target: CGFloat, dt: CGFloat,
              clampAtTarget: Bool) -> ScreenNavigationState {
        let t = max(0, dt)
        let omega = 2 * CGFloat.pi / response
        let offset = state.value - target
        let v = state.velocity
        let result: ScreenNavigationState
        if dampingRatio == 1 {
            let b = v + omega * offset
            let x = offset + b * t
            let decay = exp(-omega * t)
            result = .init(value: target + x * decay, velocity: (b - omega * x) * decay)
        } else {
            let decayRate = dampingRatio * omega
            let frequency = omega * sqrt(1 - dampingRatio * dampingRatio)
            let b = (v + decayRate * offset) / frequency
            let c = cos(frequency * t), s = sin(frequency * t)
            let x = offset * c + b * s
            let decay = exp(-decayRate * t)
            result = .init(value: target + decay * x,
                           velocity: decay * (frequency * (b * c - offset * s) - decayRate * x))
        }
        if clampAtTarget, offset != 0, (result.value - target) * offset <= 0 {
            return .init(value: target, velocity: 0)
        }
        return result
    }
}

struct ScreenNavigationState {
    var value: CGFloat
    var velocity: CGFloat = 0

    func isResting(at target: CGFloat) -> Bool {
        abs(value - target) < 0.0005 && abs(velocity) < 0.005
    }
}

/// Continuous spring solution. Search for rest at 480 Hz, then bake at 120 Hz.
/// The final keyframe is at the actual rest/crossing time, not the next sample.
struct ScreenNavigationCurve {
    let initial: ScreenNavigationState
    let target: CGFloat
    let spring: ScreenNavigationSpring
    let clamps: Bool
    let sampleTimes: [CFTimeInterval]
    let samples: [CGFloat]
    let duration: CFTimeInterval

    init(initial: ScreenNavigationState, target: CGFloat,
         spring: ScreenNavigationSpring, clamps: Bool,
         restValue: CGFloat = 0.0005, restVelocity: CGFloat = 0.005) {
        self.initial = initial
        self.target = target
        self.spring = spring
        self.clamps = clamps
        func raw(_ time: Double) -> ScreenNavigationState {
            if time <= 0 { return initial }
            return spring.step(initial, toward: target, dt: CGFloat(time), clampAtTarget: false)
        }
        func isResting(_ state: ScreenNavigationState) -> Bool {
            abs(state.value - target) < restValue && abs(state.velocity) < restVelocity
        }
        var rest = 0.0
        if !isResting(initial) {
            let step = 1.0 / 480.0
            var side = initial.value - target
            var previous = 0.0
            rest = 10.0
            for i in 1...4800 {
                let t = Double(i) * step
                let current = raw(t)
                if clamps {
                    if side == 0 {
                        side = current.value - target
                    } else if (current.value - target) * side <= 0 {
                        var low = previous
                        var high = t
                        for _ in 0..<30 {
                            let middle = (low + high) * 0.5
                            if (raw(middle).value - target) * side <= 0 { high = middle }
                            else { low = middle }
                        }
                        rest = high
                        break
                    }
                }
                if isResting(current) { rest = t; break }
                previous = t
            }
        }
        duration = rest
        var times = [0.0]
        if rest > 0 {
            var i = 1
            while Double(i) / 120 < rest {
                times.append(Double(i) / 120)
                i += 1
            }
            times.append(rest)
        }
        sampleTimes = times
        samples = times.map { $0 >= rest ? target : raw($0).value }
    }

    var keyTimes: [NSNumber] {
        sampleTimes.map { NSNumber(value: duration > 0 ? $0 / duration : 0) }
    }

    func state(at time: CFTimeInterval) -> ScreenNavigationState {
        guard time < duration else { return .init(value: target) }
        if time <= 0 { return initial }
        return spring.step(initial, toward: target, dt: CGFloat(max(0, time)), clampAtTarget: false)
    }
}

/// The two screen positions and dim share one continuous transition fraction.
struct ScreenNavigationGeometry {
    let topX: CGFloat
    let bottomX: CGFloat
    let dimWidth: CGFloat
    let dimX: CGFloat
    let dimAlpha: CGFloat

    init(progress: CGFloat, width: CGFloat, scale: CGFloat, direction: CGFloat) {
        let x = floor(progress * width * max(1, scale)) / max(1, scale)
        topX = x * direction
        bottomX = (progress - 1) * width * 0.3 * direction
        dimWidth = max(0, x + 62)
        dimX = direction > 0 ? 0 : width - dimWidth
        dimAlpha = min(1, max(0, 1 - progress)) * 0.1
    }
}

/// Three-event velocity/acceleration statistics and projected release position.
struct ScreenPopTracker {
    let width: CGFloat
    private var count = 0
    private var hasChange = false
    private var edgeFlick = true
    private var lastTranslation: CGFloat = 0
    private var lastTime: CFTimeInterval = 0
    private var lastEvent: CFTimeInterval = 0
    private var lastDisplacement: CGFloat = 0
    private var lastVelocity: CGFloat = 0
    private var lastAcceleration: CGFloat = 0
    private var velocities: [CGFloat] = []
    private var accelerations: [CGFloat] = []

    init(width: CGFloat) { self.width = max(1, width) }

    mutating func record(time: CFTimeInterval, translation: CGFloat, velocity: CGFloat, changed: Bool) {
        hasChange = hasChange || changed
        lastTranslation = translation
        let displacement = max(0, translation) / width
        let normalizedVelocity = velocity / width
        if count == 0 {
            velocities = [normalizedVelocity]
            accelerations = [0]
        } else {
            let eventDelta = time - lastEvent
            lastEvent = time
            guard eventDelta >= 0.01 || (eventDelta > 0.001 && displacement != lastDisplacement) else { return }
            let dt = CGFloat(time - lastTime)
            let raw = dt > 0 ? (normalizedVelocity - lastVelocity) / dt : lastAcceleration
            let acceleration = min(lastAcceleration + 5, max(lastAcceleration - 5, raw))
            lastAcceleration = acceleration
            velocities.append(normalizedVelocity)
            accelerations.append(acceleration)
            if velocities.count > 3 { velocities.removeFirst(); accelerations.removeFirst() }
            if abs(velocities.reduce(0, +) / CGFloat(velocities.count)) < 1.5 { edgeFlick = false }
        }
        count += 1
        lastTime = time
        lastEvent = time
        lastDisplacement = displacement
        lastVelocity = normalizedVelocity
    }

    func release(progress: CGFloat, velocity: CGFloat) -> (finish: Bool, velocity: CGFloat) {
        let meanVelocity = velocities.isEmpty ? 0 : velocities.reduce(0, +) / CGFloat(velocities.count)
        let meanAcceleration = accelerations.isEmpty ? 0 : accelerations.reduce(0, +) / CGFloat(accelerations.count)
        let finish: Bool
        let handoff: CGFloat
        if count >= 3, hasChange {
            let projected = progress + meanVelocity * 0.35 + 0.5 * meanAcceleration * 0.35 * 0.35
            finish = projected > min(187.5 / width, 0.5)
            handoff = lastVelocity
        } else {
            finish = hasChange && lastTranslation >= 10 && meanVelocity > 0
            handoff = velocity / width
        }
        return (finish, handoff * (edgeFlick ? 4.25 : 1))
    }
}

/// The two-axis toolbar ScalePulse. The new set grows immediately, while the
/// old set releases height and width at different times. Their scales multiply.
/// Unlike the screen spring, this follows the glass clock and can outlive a pop.
struct ScreenNavigationScalePulse {
    private static let heightDelay = 0.113
    private static let widthDelay = 0.142
    private let multiplier: CGSize
    private let rising: ScreenNavigationCurve
    private let fallingHeight: ScreenNavigationCurve
    private let fallingWidth: ScreenNavigationCurve
    private let carryWidth: ScreenNavigationCurve
    private let carryHeight: ScreenNavigationCurve

    init(size: CGSize, initialScale: CGSize = CGSize(width: 1, height: 1),
         initialVelocity: CGSize = .zero) {
        func axis(_ length: CGFloat) -> CGFloat {
            length > 0 ? sqrt(min(1.2, 1 + 16 / length)) : 1
        }
        multiplier = CGSize(width: axis(size.width), height: axis(size.height))
        func curve(_ initial: ScreenNavigationState, _ target: CGFloat,
                   response: CGFloat, damping: CGFloat) -> ScreenNavigationCurve {
            ScreenNavigationCurve(initial: initial, target: target,
                                  spring: .init(response: response, dampingRatio: damping),
                                  clamps: false, restValue: 0.001, restVelocity: 0.01)
        }
        rising = curve(.init(value: 0), 1, response: 0.292, damping: 0.5)
        fallingHeight = curve(.init(value: 1), 0, response: 0.416, damping: 1 - 0.416)
        fallingWidth = curve(.init(value: 1), 0, response: 0.416, damping: 0.5)
        // On a reversal keep the current size and velocity rather than flashing
        // back to identity. A fresh pulse has zero carry on both axes.
        carryWidth = curve(.init(value: initialScale.width - 1, velocity: initialVelocity.width),
                           0, response: 0.416, damping: 0.75)
        carryHeight = curve(.init(value: initialScale.height - 1, velocity: initialVelocity.height),
                            0, response: 0.416, damping: 0.75)
    }

    var duration: CFTimeInterval {
        max(rising.duration, fallingHeight.duration + Self.heightDelay,
            fallingWidth.duration + Self.widthDelay, carryWidth.duration, carryHeight.duration)
    }

    func state(at time: CFTimeInterval) -> (scale: CGSize, velocity: CGSize) {
        if time >= duration { return (CGSize(width: 1, height: 1), .zero) }
        let up = rising.state(at: time)
        func axis(_ m: CGFloat, _ down: ScreenNavigationState,
                  _ carry: ScreenNavigationState) -> ScreenNavigationState {
            let slope = m - 1 / m
            let a = 1 / m + slope * up.value
            let b = 1 / m + slope * down.value
            return .init(value: a * b + carry.value,
                         velocity: slope * (up.velocity * b + down.velocity * a) + carry.velocity)
        }
        let x = axis(multiplier.width, fallingWidth.state(at: time - Self.widthDelay),
                     carryWidth.state(at: time))
        let y = axis(multiplier.height, fallingHeight.state(at: time - Self.heightDelay),
                     carryHeight.state(at: time))
        return (CGSize(width: x.value, height: y.value), CGSize(width: x.velocity, height: y.velocity))
    }

    var sampleTimes: [CFTimeInterval] {
        var times = [0.0]
        var i = 1
        while Double(i) / 120 < duration {
            times.append(Double(i) / 120)
            i += 1
        }
        times.append(duration)
        return times
    }
}


/// One matched platter has two complementary foregrounds and a shape pulse.
/// Both foregrounds use the same presentation phase, even on a retarget.
struct ScreenNavigationMatchedMotion {
    let progress: ScreenNavigationCurve
    let pulse: ScreenNavigationScalePulse?

    init(initial: ScreenNavigationState, toTop: Bool, size: CGSize,
         initialScale: CGSize, initialScaleVelocity: CGSize,
         pulseEnabled: Bool, reduceMotion: Bool) {
        progress = ScreenNavigationCurve(initial: initial, target: toTop ? 1 : 0,
            spring: .init(response: 0.416, dampingRatio: reduceMotion ? 1 : 0.75),
            clamps: false, restValue: 0.001, restVelocity: 0.01)
        pulse = pulseEnabled && !reduceMotion
            ? ScreenNavigationScalePulse(size: size, initialScale: initialScale,
                                         initialVelocity: initialScaleVelocity) : nil
    }

    var duration: CFTimeInterval { max(progress.duration, pulse?.duration ?? 0) }

    var sampleTimes: [CFTimeInterval] {
        var times = [0.0]
        var i = 1
        while Double(i) / 120 < duration {
            times.append(Double(i) / 120)
            i += 1
        }
        if duration > 0 { times.append(duration) }
        return times
    }

    func amounts(at time: CFTimeInterval) -> (top: CGFloat, bottom: CGFloat) {
        let p = min(1, max(0, progress.state(at: time).value))
        return (1 - p, p)
    }

    func scale(at time: CFTimeInterval) -> (scale: CGSize, velocity: CGSize) {
        pulse?.state(at: time) ?? (CGSize(width: 1, height: 1), .zero)
    }
}
