import SwiftUI
import UIKit

final class ScreenNavigationController: UIViewController, UIGestureRecognizerDelegate {
    // Transition extensions share this module-internal state.
    var stack: [UIViewController] = []
    private var barRegistries: [ObjectIdentifier: ScreenNavigationBarRegistry] = [:]
    var barFlight: ScreenNavigationBarFlight?
    var cornerStates: [CornerState] = []
    var statusBarController: UIViewController?

    struct CornerState {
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
    var active: Transition?
    private var layoutSize: CGSize = .zero
    let dim = UIView()
    let shadow = UIView()
    var direction: CGFloat = 1
    var animationGeneration = 0
    var trackingLink: CADisplayLink?
    var trackingTime: CFTimeInterval?
    var running: RunningCurve?
    var state = ScreenNavigationState(value: 0)
    var dragTarget: CGFloat = 0
    var dragBase: CGFloat = 0
    var tracker: ScreenPopTracker?
    private var appearanceTarget: CGFloat?

    struct Transition {
        let top: UIViewController
        let bottom: UIViewController
        let isPush: Bool
    }

    struct RunningCurve {
        let curve: ScreenNavigationCurve
        let start: CFTimeInterval
        let atCommit: Bool
    }

    lazy var pan: ScreenNavigationPan = {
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

    func beginTransition(top: UIViewController, bottom: UIViewController, initial: CGFloat) {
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

    func updateAppearance(toward target: CGFloat, animated: Bool) {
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

    func finish(at target: CGFloat) {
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

}

private final class ScreenNavigationContainerView: UIView {
    weak var owner: ScreenNavigationController?

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard bounds.contains(point), isUserInteractionEnabled, !isHidden, alpha > 0.01 else { return nil }
        return owner?.transitionHitTest(point, event: event) ?? super.hitTest(point, with: event)
    }
}
