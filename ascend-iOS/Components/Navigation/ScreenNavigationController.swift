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

final class ScreenNavigationController: UIViewController, UIGestureRecognizerDelegate {
    private var stack: [UIViewController] = []
    private var barRegistries: [ObjectIdentifier: ScreenNavigationBarRegistry] = [:]
    private var barFlight: ScreenNavigationBarFlight?
    private var cornerStates: [CornerState] = []
    private var statusBarController: UIViewController?

    private struct CornerState {
        let screen: UIView
        let radius: CGFloat
        let curve: CALayerCornerCurve
        let clips: Bool
    }

    /// All separate hosting controllers and their native glass inherit the same
    /// appearance. A flight is built from the old bar's material and cannot be
    /// reused across a theme change. Resolve the screen before handing glass back.
    func synchronizeInterfaceStyle(_ style: UIUserInterfaceStyle) {
        guard overrideUserInterfaceStyle != style else { return }
        UIView.performWithoutAnimation {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if active != nil {
                let target = running?.curve.target ?? 0
                interruptMotion()
                finish(at: target)
            }
            barFlight?.restore()
            barFlight = nil
            overrideUserInterfaceStyle = style
            setNeedsStatusBarAppearanceUpdate()
            CATransaction.commit()
        }
    }

    override var childForStatusBarStyle: UIViewController? { statusBarController ?? stack.last }
    override var childForStatusBarHidden: UIViewController? { statusBarController ?? stack.last }
    override var shouldAutomaticallyForwardAppearanceMethods: Bool { false }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        stack.last?.beginAppearanceTransition(true, animated: animated)
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        stack.last?.endAppearanceTransition()
    }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if let running { finish(at: running.curve.target) }
        else if active != nil { finish(at: 0) }
        barFlight?.restore()
        barFlight = nil
        stack.last?.beginAppearanceTransition(false, animated: animated)
    }
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        stack.last?.endAppearanceTransition()
    }
    private var active: Transition?
    private var layoutSize: CGSize = .zero
    private let dim = UIView()
    private let shadow = UIView()
    private var direction: CGFloat = 1
    private var animationGeneration = 0
    private var trackingLink: CADisplayLink?
    private var trackingTime: CFTimeInterval?
    private var running: RunningCurve?
    private var state = ScreenNavigationState(value: 0)
    private var dragTarget: CGFloat = 0
    private var dragBase: CGFloat = 0
    private var tracker: ScreenPopTracker?
    private var appearanceTarget: CGFloat?

    private struct Transition {
        let top: UIViewController
        let bottom: UIViewController
        let isPush: Bool
    }

    private struct RunningCurve {
        let curve: ScreenNavigationCurve
        let start: CFTimeInterval
        let atCommit: Bool
    }

    private lazy var pan: ScreenNavigationPan = {
        let recognizer = ScreenNavigationPan(target: self, action: #selector(handlePan(_:)))
        recognizer.maximumNumberOfTouches = 1
        recognizer.delaysTouchesBegan = false
        recognizer.cancelsTouchesInView = true
        recognizer.delegate = self
        recognizer.canStart = { [weak self] in
            guard let self else { return false }
            return self.stack.count > 1 && !UIAccessibility.isVoiceOverRunning
                && (self.active == nil || self.running?.curve.target == 0)
        }
        recognizer.restrictionHitTest = { [weak self] point, event in
            self?.gestureHitTest(point, event: event)
        }
        recognizer.allowedScrollTypesMask = .continuous
        return recognizer
    }()

    override func loadView() {
        let container = ScreenNavigationContainerView()
        container.owner = self
        view = container
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        // The container is visible in the safe areas and between moving screens.
        view.backgroundColor = .systemGroupedBackground
        view.clipsToBounds = true
        dim.backgroundColor = .black
        dim.isUserInteractionEnabled = false
        shadow.isUserInteractionEnabled = false
        shadow.layer.shadowColor = UIColor.black.cgColor
        shadow.layer.shadowOpacity = 0.04
        shadow.layer.shadowRadius = 12
        shadow.layer.shadowOffset = CGSize(width: 0, height: -3)
        view.addGestureRecognizer(pan)
    }

    func installRoot(_ controller: UIViewController, registry: ScreenNavigationBarRegistry) {
        guard stack.isEmpty else { return }
        loadViewIfNeeded()
        stack.append(controller)
        barRegistries[ObjectIdentifier(controller)] = registry
        attach(controller)
        updateIdleScreen()
    }

    /// The lingering glass is outside the tab root, so moving a tab does not
    /// move it. End that loan before moving the tab's own navigation chrome.
    func tabNavigationStarted() {
        guard stack.count == 1 else { return }
        if active != nil {
            // Touches may reach the root before a committed pop has settled.
            guard let running, running.curve.target == 1 else { return }
            finish(at: 1)
        }
        barFlight?.restore()
        barFlight = nil
    }

    func openAppearance() {
        guard stack.count == 1 else { return }
        if active != nil {
            guard let running, running.curve.target == 1, elapsed(running) >= 0.25 else { return }
            finish(at: 1)
        }
        let registry = ScreenNavigationBarRegistry()
        let screen = UIHostingController(rootView: GeometryReader { [weak self] geometry in
            AppearanceView(topInset: geometry.safeAreaInsets.top, onBack: { [weak self] in
                self?.pop()
            })
            .ignoresSafeArea(.container, edges: .top)
            .accessibilityAction(.escape) { [weak self] in self?.pop() }
        }.environment(\.screenNavigationBarRegistry, registry))
        push(screen, registry: registry)
    }

    func openAnalytics() {
        guard stack.count == 1 else { return }
        if active != nil {
            guard let running, running.curve.target == 1, elapsed(running) >= 0.25 else { return }
            finish(at: 1)
        }
        let registry = ScreenNavigationBarRegistry()
        let screen = UIHostingController(rootView: GeometryReader { [weak self] geometry in
            ProfileAnalyticsView(topInset: geometry.safeAreaInsets.top, onBack: { [weak self] in
                self?.pop()
            })
            .ignoresSafeArea(.container, edges: .top)
            .accessibilityAction(.escape) { [weak self] in self?.pop() }
        }.environment(\.screenNavigationBarRegistry, registry))
        push(screen, registry: registry)
    }

    /// The same push/pop mechanism can be used by other settings screens.
    func push(_ controller: UIViewController, registry: ScreenNavigationBarRegistry? = nil) {
        if active != nil {
            guard let running, running.curve.target == 1, elapsed(running) >= 0.25 else { return }
            finish(at: 1)
        }
        guard let bottom = stack.last else { return }
        stack.append(controller)
        barRegistries[ObjectIdentifier(controller)] = registry
        attach(controller)
        beginTransition(top: controller, bottom: bottom, initial: 1)
        settle(to: 0, spring: .tap, velocity: 0, continuing: false)
    }

    func pop() {
        guard stack.count > 1 else { return }
        let continuing = active != nil
        if continuing {
            guard tracker == nil, running?.curve.target == 0 else { return }
            interruptMotion()
        } else {
            beginTransition(top: stack[stack.count - 1], bottom: stack[stack.count - 2], initial: 0)
        }
        settle(to: 1, spring: .tap, velocity: state.velocity, continuing: continuing)
    }

    private func attach(_ controller: UIViewController) {
        addChild(controller)
        let screen = controller.view!
        screen.backgroundColor = .systemGroupedBackground
        screen.clipsToBounds = true
        view.addSubview(screen)
        size(screen)
        controller.didMove(toParent: self)
        screen.setNeedsLayout()
        screen.layoutIfNeeded()
    }

    private func size(_ screen: UIView) {
        screen.bounds = CGRect(origin: .zero, size: view.bounds.size)
        screen.center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let newSize = view.bounds.size
        guard newSize != layoutSize else { return }
        let wasLaidOut = layoutSize != .zero
        layoutSize = newSize
        if wasLaidOut, active != nil {
            // Rotation invalidates the sampled pixel geometry. Resolve to the
            // committed destination (or cancel an unfinished gesture).
            let target = running?.curve.target ?? 0
            interruptMotion()
            tracker = nil
            finish(at: target)
        }
        for controller in stack { size(controller.view) }
        if active == nil {
            barFlight?.restore()
            barFlight = nil
            direction = view.effectiveUserInterfaceLayoutDirection == .rightToLeft ? -1 : 1
            pan.direction = direction
        }
    }

    private func beginTransition(top: UIViewController, bottom: UIViewController, initial: CGFloat) {
        let topRegistry = barRegistries[ObjectIdentifier(top)]
        let bottomRegistry = barRegistries[ObjectIdentifier(bottom)]
        let resumesFlight: Bool
        if initial == 0, let topRegistry, let bottomRegistry, let barFlight {
            resumesFlight = barFlight.resumePop(host: view, top: topRegistry, bottom: bottomRegistry)
        } else {
            resumesFlight = false
        }
        if !resumesFlight {
            barFlight?.restore()
            barFlight = nil
        }
        direction = view.effectiveUserInterfaceLayoutDirection == .rightToLeft ? -1 : 1
        pan.direction = direction
        active = Transition(top: top, bottom: bottom, isPush: initial == 1)
        state = .init(value: initial)
        appearanceTarget = initial
        top.view.isHidden = false
        bottom.view.isHidden = false
        // The container, not the screens, arbitrates touches during a transition.
        top.view.isUserInteractionEnabled = true
        bottom.view.isUserInteractionEnabled = true
        top.view.accessibilityElementsHidden = true
        bottom.view.accessibilityElementsHidden = true
        view.bringSubviewToFront(bottom.view)
        view.addSubview(dim)
        view.addSubview(shadow)
        view.bringSubviewToFront(top.view)
        size(bottom.view)
        size(top.view)
        size(dim)
        size(shadow)
        let radius = displayCornerRadius()
        cornerStates = [top.view!, bottom.view!].map { screen in
            let state = CornerState(screen: screen, radius: screen.layer.cornerRadius,
                                    curve: screen.layer.cornerCurve, clips: screen.clipsToBounds)
            screen.layer.cornerCurve = .continuous
            screen.layer.cornerRadius = radius
            screen.clipsToBounds = true
            return state
        }
        shadow.layer.shadowPath = UIBezierPath(roundedRect: shadow.bounds, cornerRadius: radius).cgPath
        // The incoming hosting view receives its appearance before we read its bar.
        updateAppearance(toward: initial == 1 ? 0 : 1, animated: !UIAccessibility.isReduceMotionEnabled)
        top.view.setNeedsLayout()
        bottom.view.setNeedsLayout()
        top.view.layoutIfNeeded()
        bottom.view.layoutIfNeeded()
        if resumesFlight {
            barFlight?.bringToFront(in: view)
        } else if let topRegistry, let bottomRegistry {
            barFlight = ScreenNavigationBarFlight(host: view, top: topRegistry, bottom: bottomRegistry,
                                                   startsOnTop: initial == 0)
        }
        statusBarController = initial == 0 ? top : bottom
        apply(initial)
    }

    private func updateAppearance(toward target: CGFloat, animated: Bool) {
        guard let active, appearanceTarget != target else { return }
        appearanceTarget = target
        if view.window != nil {
            // Balance an already-started appearance pair before changing direction.
            if appearancePending {
                active.top.endAppearanceTransition()
                active.bottom.endAppearanceTransition()
            }
            active.top.beginAppearanceTransition(target == 0, animated: animated)
            active.bottom.beginAppearanceTransition(target == 1, animated: animated)
            appearancePending = true
        }
    }

    private var appearancePending = false

    private func displayCornerRadius() -> CGFloat {
        guard let window = view.window else { return 0 }
        let screen = window.screen
        let size = window.bounds.size
        let display = screen.bounds.size
        guard abs(min(size.width, size.height) - min(display.width, display.height)) < 1,
              abs(max(size.width, size.height) - max(display.width, display.height)) < 1 else { return 0 }
        // The same display-radius lookup used by Telegram's native reference tools.
        let key = "_displayCornerRadius"
        guard screen.responds(to: NSSelectorFromString(key)),
              let value = screen.value(forKey: key) as? NSNumber else { return 0 }
        return max(0, CGFloat(value.doubleValue))
    }

    private func restoreCorners() {
        for state in cornerStates {
            state.screen.layer.cornerRadius = state.radius
            state.screen.layer.cornerCurve = state.curve
            state.screen.clipsToBounds = state.clips
        }
        cornerStates.removeAll()
    }

    private func geometry(_ progress: CGFloat) -> ScreenNavigationGeometry {
        ScreenNavigationGeometry(progress: progress, width: view.bounds.width,
                                 scale: view.window?.screen.scale ?? traitCollection.displayScale,
                                 direction: direction)
    }

    private func apply(_ progress: CGFloat) {
        guard let active else { return }
        let g = geometry(progress)
        let center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        active.top.view.layer.position = CGPoint(x: center.x + g.topX, y: center.y)
        active.bottom.view.layer.position = CGPoint(x: center.x + g.bottomX, y: center.y)
        shadow.layer.position = CGPoint(x: center.x + g.topX, y: center.y)
        dim.layer.bounds = CGRect(x: 0, y: 0, width: g.dimWidth, height: view.bounds.height)
        dim.layer.position = CGPoint(x: g.dimX + g.dimWidth / 2, y: center.y)
        dim.layer.opacity = Float(g.dimAlpha)
        CATransaction.commit()
        if tracker != nil { updateSwipeStatusBar(progress) }
    }

    private func updateSwipeStatusBar(_ progress: CGFloat) {
        guard let active else { return }
        let controller = progress >= 0.3 ? active.bottom : active.top
        if statusBarController !== controller {
            statusBarController = controller
            setNeedsStatusBarAppearanceUpdate()
        }
    }

    private func settle(to target: CGFloat, spring: ScreenNavigationSpring, velocity: CGFloat, continuing: Bool) {
        guard let active else { return }
        stopTracking()
        updateAppearance(toward: target, animated: !UIAccessibility.isReduceMotionEnabled)
        if target == 1, stack.last === active.top {
            stack.removeLast()
        }
        if UIAccessibility.isReduceMotionEnabled || view.bounds.width <= 0 {
            barFlight?.restore()
            barFlight = nil
            finish(at: target)
            return
        }
        state.velocity = velocity
        let curve = ScreenNavigationCurve(initial: state, target: target, spring: spring,
                                          clamps: spring.dampingRatio < 1)
        let start = CACurrentMediaTime()
        running = RunningCurve(curve: curve, start: start, atCommit: !continuing)
        animationGeneration += 1
        let generation = animationGeneration
        if curve.duration <= 0 {
            barFlight?.switchToTop(target == 0, continuing: continuing)
            finish(at: target)
            return
        }
        let layouts = curve.samples.map { geometry($0) }
        let center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            guard let self, self.animationGeneration == generation else { return }
            self.finish(at: target)
        }
        apply(target)
        func install(_ layer: CALayer, key: String, values: [Any]) {
            let animation = CAKeyframeAnimation(keyPath: key)
            animation.values = values
            animation.keyTimes = curve.keyTimes
            animation.duration = curve.duration
            // Initial motion starts at the commit, not at the time Swift entered this method.
            if continuing { animation.beginTime = layer.convertTime(start, from: nil) }
            animation.calculationMode = .linear
            animation.fillMode = .backwards
            layer.add(animation, forKey: "ascend.navigation." + key)
        }
        func point(_ x: CGFloat) -> NSValue { NSValue(cgPoint: CGPoint(x: x, y: center.y)) }
        install(active.top.view.layer, key: "position", values: layouts.map { point(center.x + $0.topX) })
        install(active.bottom.view.layer, key: "position", values: layouts.map { point(center.x + $0.bottomX) })
        install(shadow.layer, key: "position", values: layouts.map { point(center.x + $0.topX) })
        install(dim.layer, key: "position", values: layouts.map { point($0.dimX + $0.dimWidth / 2) })
        install(dim.layer, key: "bounds", values: layouts.map {
            NSValue(cgRect: CGRect(x: 0, y: 0, width: $0.dimWidth, height: view.bounds.height))
        })
        install(dim.layer, key: "opacity", values: layouts.map { NSNumber(value: Double($0.dimAlpha)) })
        CATransaction.commit()
        // Separate transaction/clock: glass may still be animating when the screens settle.
        barFlight?.switchToTop(target == 0, continuing: continuing)
        startDisplayLink()
    }

    private func elapsed(_ running: RunningCurve) -> CFTimeInterval {
        if let layer = active?.top.view.layer,
           let animation = layer.animation(forKey: "ascend.navigation.position"), animation.beginTime > 0 {
            return max(0, layer.convertTime(CACurrentMediaTime(), from: nil) - animation.beginTime)
        }
        return running.atCommit ? 0 : max(0, CACurrentMediaTime() - running.start)
    }

    /// Catch an in-flight transition at its presentation time, rather than restarting
    /// from a model-layer endpoint. Invalidates the previous completion.
    private func interruptMotion() {
        animationGeneration += 1
        if let running {
            state = running.curve.state(at: elapsed(running))
            // Read the presented position, not the endpoint in the model layer.
            if let top = active?.top.view.layer.presentation(), view.bounds.width > 0 {
                state.value = (top.position.x - view.bounds.midX) / (view.bounds.width * direction)
            }
        }
        running = nil
        stopTracking()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        apply(state.value)
        removeMotionAnimations()
        CATransaction.commit()
    }

    private func removeMotionAnimations() {
        guard let active else { return }
        for layer in [active.top.view.layer, active.bottom.view.layer, shadow.layer, dim.layer] {
            for key in ["position", "bounds", "opacity"] {
                layer.removeAnimation(forKey: "ascend.navigation." + key)
            }
        }
    }

    private func finish(at target: CGFloat) {
        guard let active else { return }
        animationGeneration += 1
        running = nil
        tracker = nil
        stopTracking()
        updateAppearance(toward: target, animated: false)
        if appearancePending {
            active.top.endAppearanceTransition()
            active.bottom.endAppearanceTransition()
            appearancePending = false
        }
        removeMotionAnimations()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        size(active.top.view)
        size(active.bottom.view)
        restoreCorners()
        dim.removeFromSuperview()
        shadow.removeFromSuperview()
        CATransaction.commit()
        if target == 1 {
            let removed = active.top
            if stack.last === removed { stack.removeLast() }
            barRegistries.removeValue(forKey: ObjectIdentifier(removed))
            removed.willMove(toParent: nil)
            removed.view.removeFromSuperview()
            removed.removeFromParent()
        }
        self.active = nil
        appearanceTarget = nil
        state = .init(value: 0)
        updateIdleScreen()
        statusBarController = stack.last
        setNeedsStatusBarAppearanceUpdate()
        if let flight = barFlight {
            flight.screenFinished { [weak self, weak flight] in
                guard let self, self.barFlight === flight else { return }
                self.barFlight = nil
            }
        }
        UIAccessibility.post(notification: .screenChanged, argument: nil)
    }

    private func updateIdleScreen() {
        for controller in stack {
            let visible = controller === stack.last
            controller.view.isHidden = !visible
            controller.view.isUserInteractionEnabled = visible
            controller.view.accessibilityElementsHidden = !visible
        }
    }

    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        let width = max(1, view.bounds.width)
        let translation = recognizer.translation(in: view).x * direction
        let velocity = recognizer.velocity(in: view).x * direction
        let time = CACurrentMediaTime()
        switch recognizer.state {
        case .began:
            guard stack.count > 1 else { return }
            if let active {
                guard running?.curve.target == 0 else { return }
                interruptMotion()
                // A caught push starts its pop from zero; a returning pop keeps its current phase.
                dragBase = active.isPush ? 0 : state.value
            } else {
                beginTransition(top: stack[stack.count - 1], bottom: stack[stack.count - 2], initial: 0)
                dragBase = 0
            }
            dragTarget = min(1, max(0, dragBase))
            tracker = ScreenPopTracker(width: width)
            tracker?.record(time: time, translation: translation, velocity: velocity, changed: false)
            updateAppearance(toward: 1, animated: true)
            trackFinger()
        case .changed:
            guard tracker != nil else { return }
            dragTarget = min(1, max(0, dragBase + translation / width))
            tracker?.record(time: time, translation: translation, velocity: velocity, changed: true)
            trackFinger()
        case .ended:
            guard var tracker else { return }
            tracker.record(time: time, translation: translation, velocity: velocity, changed: false)
            let decision = tracker.release(progress: dragTarget, velocity: velocity)
            self.tracker = nil
            settle(to: decision.finish ? 1 : 0, spring: .release, velocity: decision.velocity, continuing: true)
        case .cancelled, .failed:
            guard tracker != nil else { return }
            tracker = nil
            settle(to: 0, spring: .tap, velocity: 0, continuing: true)
        default: break
        }
    }

    private func trackFinger() {
        if UIAccessibility.isReduceMotionEnabled { return }
        startDisplayLink()
    }

    private func startDisplayLink() {
        guard trackingLink == nil else { return }
        let proxy = ScreenNavigationDisplayLinkTarget(owner: self)
        let link = CADisplayLink(target: proxy, selector: #selector(ScreenNavigationDisplayLinkTarget.tick(_:)))
        let maximum = Float(view.window?.screen.maximumFramesPerSecond ?? 60)
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: maximum, preferred: maximum)
        trackingTime = nil
        trackingLink = link
        link.add(to: .main, forMode: .common)
    }

    fileprivate func trackingFrame(_ link: CADisplayLink) {
        if let running, tracker == nil {
            updateSwipeStatusBar(running.curve.state(at: elapsed(running)).value)
            return
        }
        guard tracker != nil else { stopTracking(); return }
        let dt = trackingTime.map { CGFloat(link.timestamp - $0) } ?? 0
        trackingTime = link.timestamp
        state = ScreenNavigationSpring.tracking.step(state, toward: dragTarget, dt: dt, clampAtTarget: true)
        apply(state.value)
        if state.isResting(at: dragTarget) {
            state = .init(value: dragTarget)
            apply(dragTarget)
        }
    }

    private func stopTracking() {
        trackingLink?.invalidate()
        trackingLink = nil
        trackingTime = nil
    }

    private func presentedHit(_ controller: UIViewController, point: CGPoint, event: UIEvent?) -> UIView? {
        let screen = controller.view!
        var local = view.convert(point, to: screen)
        if let presented = screen.layer.presentation() {
            local.x -= presented.position.x - screen.layer.position.x
            local.y -= presented.position.y - screen.layer.position.y
        }
        return screen.hitTest(local, with: event)
    }

    private func gestureHitTest(_ point: CGPoint, event: UIEvent?) -> UIView? {
        if let capsule = barFlight?.restrictionView(at: point) { return capsule }
        if let active { return presentedHit(active.top, point: point, event: event) }
        return stack.last.flatMap { presentedHit($0, point: point, event: event) }
    }

    fileprivate func transitionHitTest(_ point: CGPoint, event: UIEvent?) -> UIView? {
        guard let active else {
            // A Back press is another navigation transition, not an ordinary
            // bar interaction. Keep the existing renderer for the ensuing pop.
            if let back = barFlight?.lingeringBackHit(at: point, event: event) { return back }
            // During a glass linger the original control, not the flight's
            // transparent forwarding button, must receive a new press.
            if barFlight?.handOverIfNeeded(at: point, event: event) == true,
               let destination = stack.last {
                return presentedHit(destination, point: point, event: event)
            }
            return nil
        }
        if tracker == nil, let running {
            // Like Telegram's back hole, the incoming back action can reverse a push.
            if running.curve.target == 0, let back = barFlight?.backHit(at: point) { return back }
            if elapsed(running) >= 0.25 {
                let heading = running.curve.target == 0 ? active.top : active.bottom
                if let hit = barFlight?.destinationHit(at: point) { return hit }
                return presentedHit(heading, point: point, event: event) ?? view
            }
        }
        return view
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === pan, pan.numberOfTouches == 0 else { return true }
        let v = pan.velocity(in: view)
        let x = v.x * direction
        return stack.count > 1 && x >= 4 && !(abs(v.y) > 4 && abs(v.y) > abs(x) * 2.5)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        false
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        gestureRecognizer === pan && otherGestureRecognizer is UIPanGestureRecognizer && !(otherGestureRecognizer is ScreenNavigationPan)
    }
}

private final class ScreenNavigationDisplayLinkTarget: NSObject {
    weak var owner: ScreenNavigationController?
    init(owner: ScreenNavigationController) { self.owner = owner }
    @objc func tick(_ link: CADisplayLink) {
        guard let owner else { link.invalidate(); return }
        owner.trackingFrame(link)
    }
}

private final class ScreenNavigationContainerView: UIView {
    weak var owner: ScreenNavigationController?

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard bounds.contains(point), isUserInteractionEnabled, !isHidden, alpha > 0.01 else { return nil }
        return owner?.transitionHitTest(point, event: event) ?? super.hitTest(point, with: event)
    }
}
