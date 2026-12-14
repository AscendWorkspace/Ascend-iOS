import UIKit
import QuartzCore

// MARK: - Resting Selection Material

private final class TabBarRestingMaterialView: UIVisualEffectView {

    private var appliedDarkMode: Bool?
    private weak var appliedBackdrop: CALayer?

    private let backdropGroupName =
        "TabBarRestingMaterial-\(UUID().uuidString)"

    static let fallbackColor = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor.black.withAlphaComponent(0.20)
            : UIColor.black.withAlphaComponent(0.12)
    }

    init() {
        super.init(effect: UIBlurEffect(style: .light))

        clipsToBounds = true
        isUserInteractionEnabled = false

        hideSystemTint()

        registerForTraitChanges(
            [UITraitUserInterfaceStyle.self]
        ) { (view: TabBarRestingMaterialView, _: UITraitCollection) in
            view.appliedDarkMode = nil
            view.setNeedsLayout()
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()

        appliedDarkMode = nil
        appliedBackdrop = nil

        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        updateMaterial()
    }

    // MARK: - Color Matrix

    private static func colorMatrix(
        isDark: Bool
    ) -> [Float32] {
        if isDark {
            return [
                 1.1298, -0.2361, -0.0237, 0, -0.07,
                -0.0701,  0.9640, -0.0238, 0, -0.07,
                -0.0702, -0.2360,  1.1762, 0, -0.07,
                 0,       0,       0,      1,  0
            ]
        } else {
            return [
                 1.1851, -0.0502, -0.0050, 0, -0.20,
                -0.0149,  1.1499, -0.0051, 0, -0.20,
                -0.0149, -0.0500,  1.1949, 0, -0.20,
                 0,       0,       0,      1,  0
            ]
        }
    }

    // MARK: - Backdrop

    private func hideSystemTint() {
        for subview in subviews {
            guard subview !== contentView else {
                continue
            }

            let className = NSStringFromClass(
                type(of: subview)
            )

            if className.contains("VisualEffectSubview") {
                subview.isHidden = true
            }
        }
    }

    private func updateMaterial() {
        let isDark =
            traitCollection.userInterfaceStyle == .dark

        hideSystemTint()

        guard
            let backdrop = layer.sublayers?.first,
            backdrop.filters != nil
        else {
            contentView.backgroundColor =
                Self.fallbackColor

            return
        }

        if appliedDarkMode == isDark,
           appliedBackdrop === backdrop {
            return
        }

        guard
            let blurFilter = makeFilter("gaussianBlur"),
            let colorFilter = makeFilter("colorMatrix")
        else {
            contentView.backgroundColor =
                Self.fallbackColor

            return
        }

        let matrix = Self.colorMatrix(isDark: isDark)

        let matrixValue = matrix.withUnsafeBytes { bytes in
            NSValue(
                bytes: bytes.baseAddress!,
                objCType: "{CAColorMatrix=ffffffffffffffffffff}"
            )
        }

        blurFilter.setValue(
            NSNumber(value: 2.0),
            forKey: "inputRadius"
        )

        blurFilter.setValue(
            NSNumber(value: true),
            forKey: "inputNormalizeEdges"
        )

        colorFilter.setValue(
            matrixValue,
            forKey: "inputColorMatrix"
        )

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        backdrop.backgroundColor = nil
        backdrop.isOpaque = false

        backdrop.filters = [
            blurFilter,
            colorFilter
        ]

        if backdrop.responds(
            to: NSSelectorFromString("setScale:")
        ) {
            backdrop.setValue(
                NSNumber(value: 0.25),
                forKey: "scale"
            )
        }

        if backdrop.responds(
            to: NSSelectorFromString("setGroupName:")
        ) {
            backdrop.setValue(
                backdropGroupName,
                forKey: "groupName"
            )
        }

        contentView.backgroundColor = nil

        CATransaction.commit()

        appliedDarkMode = isDark
        appliedBackdrop = backdrop
    }

    private func makeFilter(
        _ name: String
    ) -> NSObject? {
        guard let filterClass = NSClassFromString("CAFilter")
                as AnyObject as? NSObjectProtocol
        else {
            return nil
        }

        let selector = NSSelectorFromString(
            "filterWithType:"
        )

        guard filterClass.responds(to: selector) else {
            return nil
        }

        return filterClass.perform(
            selector,
            with: name
        )?.takeUnretainedValue() as? NSObject
    }
}

// MARK: - Tab Bar

final class TabBarNativeView: UIView {

    // MARK: - Configuration

    private let tabs = TabItem.allCases

    private let inset: CGFloat = 4
    private let liftedInset: CGFloat = 4

    private let movementDuration: TimeInterval = 0.4
    private let liftDuration: TimeInterval = 0.25
    private let minimumLiftDuration: TimeInterval = 0.22

    private let flexResponse: CGFloat = 0.48
    private let flexDamping: CGFloat = 0.82

    // MARK: - Glass

    private let glassContainer: UIVisualEffectView = {
        let effect = UIGlassContainerEffect()
        effect.spacing = 7

        return UIVisualEffectView(effect: effect)
    }()

    private let backgroundView: UIVisualEffectView = {
        let effect = UIGlassEffect(style: .regular)

        effect.isInteractive = true
        effect.tintColor = nil

        return UIVisualEffectView(effect: effect)
    }()

    private let glassHost = UIView()
    private let contentContainer = UIView()

    // MARK: - Content

    private let normalContent = UIStackView()
    private let selectedContent = UIStackView()

    private let liftedContainer = UIView()
    private let restingBackground = TabBarRestingMaterialView()

    private let fallbackSelection = UIView()

    // MARK: - Lens

    private let lensController = LiquidLensComponent()

    private var lens: UIView? {
        lensController.nativeView
    }

    private let punchoutView = UIView()
    private let punchoutSink = UIView()
    private let punchoutTarget = UIView()

    // MARK: - Gesture State

    private var selectedIndex = 0

    private var isTracking = false
    private var isLifted = false

    private var initialTouchX: CGFloat = 0
    private var initialLensCenter: CGFloat = 0
    private var lastTouchX: CGFloat = 0

    private var liftTimestamp: CFTimeInterval = 0
    private var gestureGeneration = 0

    private var lastLayoutSize: CGSize = .zero

    var onSelection: ((TabItem) -> Void)?

    // MARK: - Motion State

    private struct MotionSample {
        var position: CGFloat
        var velocity: CGFloat

        var scaleX: CGFloat
        var scaleY: CGFloat
        var drift: CGFloat

        var flexVelocity: CGFloat
        var deformation: CGFloat
    }

    private struct MotionPlan {
        let startTime: CFTimeInterval
        let interval: TimeInterval
        let samples: [MotionSample]

        func sample(
            at time: CFTimeInterval
        ) -> MotionSample {
            let elapsed = max(0, time - startTime)

            let index = min(
                Int(elapsed / interval),
                samples.count - 1
            )

            return samples[index]
        }
    }

    private var motionPlan: MotionPlan?

    // MARK: - Geometry

    private var itemWidth: CGFloat {
        max(0, bounds.width - inset * 2)
            / CGFloat(tabs.count)
    }

    private var restingSize: CGSize {
        CGSize(
            width: itemWidth,
            height: bounds.height - inset * 2
        )
    }

    private var liftedSize: CGSize {
        CGSize(
            width: itemWidth + inset * 2 + liftedInset * 2,
            height: bounds.height + liftedInset * 2
        )
    }

    // MARK: - Initialization

    override init(frame: CGRect) {
        super.init(frame: frame)

        configureHierarchy()
        configureGesture()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Hierarchy

    private func configureHierarchy() {
        clipsToBounds = false

        glassContainer.clipsToBounds = false
        backgroundView.clipsToBounds = false

        glassContainer.isUserInteractionEnabled = true
        backgroundView.isUserInteractionEnabled = true

        addSubview(glassContainer)

        glassContainer.contentView.addSubview(glassHost)

        glassHost.addSubview(backgroundView)

        backgroundView.contentView.addSubview(
            contentContainer
        )

        contentContainer.clipsToBounds = false
        contentContainer.isUserInteractionEnabled = false

        backgroundView.layer.cornerCurve = .circular

        configureStack(
            normalContent,
            selected: false
        )

        configureStack(
            selectedContent,
            selected: true
        )

        liftedContainer.addSubview(restingBackground)
        liftedContainer.addSubview(selectedContent)

        punchoutView.backgroundColor = .black
        punchoutView.isUserInteractionEnabled = false
        punchoutView.layer.compositingFilter = "destOut"

        punchoutSink.isHidden = true
        punchoutSink.isUserInteractionEnabled = false

        punchoutSink.addSubview(punchoutTarget)

        if let lens {
            contentContainer.addSubview(liftedContainer)
            contentContainer.addSubview(lens)
            contentContainer.addSubview(normalContent)
            contentContainer.addSubview(punchoutView)
            contentContainer.addSubview(punchoutSink)

            lensController.configure(
                container: glassHost,
                content: liftedContainer,
                punchoutTarget: punchoutTarget
            )
        } else {
            configureFallback()

            contentContainer.addSubview(fallbackSelection)
            contentContainer.addSubview(normalContent)
        }
    }

    private func configureFallback() {
        fallbackSelection.backgroundColor =
            TabBarRestingMaterialView.fallbackColor

        fallbackSelection.isUserInteractionEnabled = false
        fallbackSelection.layer.cornerCurve = .circular
    }

    // MARK: - Tab Items

    private func configureStack(
        _ stack: UIStackView,
        selected: Bool
    ) {
        stack.axis = .horizontal
        stack.distribution = .fillEqually
        stack.spacing = 0
        stack.isUserInteractionEnabled = false

        for tab in tabs {
            let icon = UIImageView(
                image: UIImage(systemName: tab.icon)?
                    .withRenderingMode(.alwaysTemplate)
            )

            icon.preferredSymbolConfiguration =
                UIImage.SymbolConfiguration(
                    pointSize: 24,
                    weight: .regular
                )

            icon.contentMode = .scaleAspectFit

            icon.tintColor = selected
                ? .systemBlue
                : .label

            let title = UILabel()

            title.text = tab.title
            title.textAlignment = .center

            title.font = .systemFont(
                ofSize: 10,
                weight: selected ? .semibold : .medium
            )

            title.textColor = selected
                ? .systemBlue
                : .label

            let item = UIStackView(
                arrangedSubviews: [icon, title]
            )

            item.axis = .vertical
            item.alignment = .center
            item.spacing = 4

            icon.widthAnchor.constraint(
                equalToConstant: 28
            ).isActive = true

            icon.heightAnchor.constraint(
                equalToConstant: 28
            ).isActive = true

            title.heightAnchor.constraint(
                equalToConstant: 12
            ).isActive = true

            let container = UIView()

            container.addSubview(item)

            item.translatesAutoresizingMaskIntoConstraints = false

            NSLayoutConstraint.activate([
                item.centerXAnchor.constraint(
                    equalTo: container.centerXAnchor
                ),
                item.centerYAnchor.constraint(
                    equalTo: container.centerYAnchor
                )
            ])

            stack.addArrangedSubview(container)
        }
    }

    // MARK: - Layout

    override func layoutSubviews() {
        super.layoutSubviews()

        guard bounds.size != lastLayoutSize else {
            return
        }

        lastLayoutSize = bounds.size

        glassContainer.frame = bounds
        glassContainer.layoutIfNeeded()

        glassHost.frame =
            glassContainer.contentView.bounds

        backgroundView.frame = glassHost.bounds

        backgroundView.layer.cornerRadius =
            backgroundView.bounds.height / 2

        backgroundView.layoutIfNeeded()

        contentContainer.frame =
            backgroundView.contentView.bounds

        liftedContainer.frame =
            contentContainer.bounds

        restingBackground.frame =
            liftedContainer.bounds

        let contentFrame = contentContainer.bounds
            .insetBy(dx: inset, dy: inset)

        normalContent.frame = contentFrame
        selectedContent.frame = contentFrame

        guard itemWidth > 0,
              bounds.height > inset * 2
        else {
            return
        }

        let center = centerForIndex(selectedIndex)

        setLensSize(
            lifted: isLifted,
            animated: false
        )

        moveLens(
            to: center,
            duration: 0,
            flexEnabled: false
        )
    }

    private func centerForIndex(
        _ index: Int
    ) -> CGFloat {
        inset + itemWidth * (CGFloat(index) + 0.5)
    }

    private func indexForPosition(
        _ x: CGFloat
    ) -> Int {
        guard itemWidth > 0 else {
            return 0
        }

        return min(
            max(Int((x - inset) / itemWidth), 0),
            tabs.count - 1
        )
    }

    private func clampPosition(
        _ x: CGFloat
    ) -> CGFloat {
        min(
            max(x, centerForIndex(0)),
            centerForIndex(tabs.count - 1)
        )
    }

    // MARK: - External Selection

    func select(_ tab: TabItem) {
        guard
            let index = tabs.firstIndex(of: tab),
            selectedIndex != index,
            !isTracking
        else {
            return
        }

        selectedIndex = index

        moveLens(
            to: centerForIndex(index),
            duration: movementDuration,
            flexEnabled: isLifted
        )
    }

    // MARK: - Lift

    private func setLifted(_ lifted: Bool) {
        guard isLifted != lifted else {
            return
        }

        isLifted = lifted

        lensController.setLifted(
            lifted,
            animated: true
        )

        setLensSize(
            lifted: lifted,
            animated: true
        )

        let contentScale: CGFloat = lifted ? 1.15 : 1

        UIView.animate(
            withDuration: movementDuration,
            delay: 0,
            options: [
                .allowUserInteraction,
                .beginFromCurrentState,
                .curveEaseInOut
            ],
            animations: {
                self.restingBackground.alpha =
                    lifted ? 0 : 1

                for container in self.selectedContent
                    .arrangedSubviews {

                    container.subviews.first?.transform =
                        CGAffineTransform(
                            scaleX: contentScale,
                            y: contentScale
                        )
                }
            }
        )
    }

    private func setLensSize(
        lifted: Bool,
        animated: Bool
    ) {
        let size = lifted ? liftedSize : restingSize

        guard size.width > 0,
              size.height > 0
        else {
            return
        }

        let newBounds = CGRect(
            origin: .zero,
            size: size
        )

        let updates = {
            self.lens?.bounds = newBounds

            self.punchoutView.bounds = newBounds

            self.punchoutView.layer.cornerRadius =
                min(size.width, size.height) / 2

            self.lens?.layoutIfNeeded()

            self.fallbackSelection.bounds = newBounds

            self.fallbackSelection.layer.cornerRadius =
                min(size.width, size.height) / 2
        }

        if animated {
            UIView.animate(
                springDuration: liftDuration,
                bounce: 0,
                initialSpringVelocity: 0,
                delay: 0,
                options: [
                    .allowUserInteraction,
                    .beginFromCurrentState
                ],
                animations: updates
            )
        } else {
            UIView.performWithoutAnimation(updates)
        }
    }

    // MARK: - Motion Curve

    private func movementProgress(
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

    private func makeMotionPlan(
        from initial: MotionSample,
        to target: CGFloat,
        duration: TimeInterval,
        flexEnabled: Bool,
        startTime: CFTimeInterval
    ) -> MotionPlan {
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

        var samples: [MotionSample] = [initial]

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
                * liftedSize.width
                * 0.5
                * direction

            previousDrift +=
                (targetDrift - previousDrift) * 0.18

            samples.append(
                MotionSample(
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

        samples[samples.count - 1] = MotionSample(
            position: target,
            velocity: 0,
            scaleX: 1,
            scaleY: 1,
            drift: 0,
            flexVelocity: 0,
            deformation: 0
        )

        return MotionPlan(
            startTime: startTime,
            interval: interval,
            samples: samples
        )
    }

    // MARK: - Lens Movement

    private func moveLens(
        to x: CGFloat,
        duration: TimeInterval,
        flexEnabled: Bool
    ) {
        guard itemWidth > 0 else {
            return
        }

        let target = clampPosition(x)

        guard let lens else {
            moveFallback(
                to: target,
                duration: duration
            )
            return
        }

        let center = CGPoint(
            x: target,
            y: contentContainer.bounds.midY
        )

        let layers = [
            lens.layer,
            punchoutView.layer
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
            lens.layer.presentation() ?? lens.layer

        let initial = motionPlan?.sample(at: now)
            ?? MotionSample(
                position: presentation.position.x,
                velocity: 0,
                scaleX: 1,
                scaleY: 1,
                drift: 0,
                flexVelocity: 0,
                deformation: 0
            )

        let plan = makeMotionPlan(
            from: initial,
            to: target,
            duration: duration,
            flexEnabled: flexEnabled,
            startTime: now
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

    // MARK: - Gesture

    private func configureGesture() {
        let gesture = UILongPressGestureRecognizer(
            target: self,
            action: #selector(handleSelection(_:))
        )

        gesture.minimumPressDuration = 0
        gesture.allowableMovement = .greatestFiniteMagnitude

        gesture.numberOfTouchesRequired = 1

        gesture.cancelsTouchesInView = false
        gesture.delaysTouchesBegan = false
        gesture.delaysTouchesEnded = false

        addGestureRecognizer(gesture)
    }

    @objc private func handleSelection(
        _ gesture: UILongPressGestureRecognizer
    ) {
        let x = gesture.location(in: self).x

        switch gesture.state {

        case .began:
            gestureGeneration += 1

            isTracking = true

            initialTouchX = x
            lastTouchX = x

            let index = indexForPosition(x)

            initialLensCenter = centerForIndex(index)

            liftTimestamp = CACurrentMediaTime()

            setLifted(true)

            moveLens(
                to: initialLensCenter,
                duration: movementDuration,
                flexEnabled: true
            )

        case .changed:
            lastTouchX = x

            let translation =
                x - initialTouchX

            let target =
                initialLensCenter + translation

            moveLens(
                to: target,
                duration: 0.08,
                flexEnabled: true
            )

        case .ended:
            selectedIndex = indexForPosition(lastTouchX)

            finishGesture()

            onSelection?(tabs[selectedIndex])

        case .cancelled, .failed:
            finishGesture()

        default:
            break
        }
    }

    private func finishGesture() {
        guard isTracking else {
            return
        }

        isTracking = false

        let generation = gestureGeneration

        let target = centerForIndex(selectedIndex)

        moveLens(
            to: target,
            duration: movementDuration,
            flexEnabled: true
        )

        let elapsed =
            CACurrentMediaTime() - liftTimestamp

        let remaining = max(
            0,
            minimumLiftDuration - elapsed
        )

        DispatchQueue.main.asyncAfter(
            deadline: .now() + remaining
        ) { [weak self] in
            guard
                let self,
                self.gestureGeneration == generation,
                !self.isTracking
            else {
                return
            }

            self.setLifted(false)
        }
    }

    // MARK: - Fallback

    private func moveFallback(
        to x: CGFloat,
        duration: TimeInterval
    ) {
        let updates = {
            self.fallbackSelection.center = CGPoint(
                x: x,
                y: self.contentContainer.bounds.midY
            )

            self.updateFallbackColors()
        }

        if duration > 0 {
            UIView.animate(
                withDuration: duration,
                delay: 0,
                options: [
                    .beginFromCurrentState,
                    .allowUserInteraction,
                    .curveEaseInOut
                ],
                animations: updates
            )
        } else {
            updates()
        }
    }

    private func updateFallbackColors() {
        for (index, container) in normalContent
            .arrangedSubviews.enumerated() {

            let selected = index == selectedIndex

            guard let stack =
                container.subviews.first as? UIStackView
            else {
                continue
            }

            for view in stack.arrangedSubviews {
                if let icon = view as? UIImageView {
                    icon.tintColor =
                        selected ? .systemBlue : .label
                }

                if let title = view as? UILabel {
                    title.textColor =
                        selected ? .systemBlue : .label
                }
            }
        }
    }
}
