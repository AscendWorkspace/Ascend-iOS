import UIKit
import QuartzCore

// MARK: - Tab Bar

final class TabBarNativeView: UIView {

    // MARK: - Configuration

    private let tabs = TabItem.allCases

    private let inset: CGFloat = 4
    private let liftedInset: CGFloat = 4

    private let movementDuration: TimeInterval = 0.4
    private let liftDuration: TimeInterval = 0.25
    private let minimumLiftDuration: TimeInterval = 0.22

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
    private var reduceMotion = false

    private var initialTouchX: CGFloat = 0
    private var initialLensCenter: CGFloat = 0
    private var lastTouchX: CGFloat = 0

    private var liftTimestamp: CFTimeInterval = 0
    private var gestureGeneration = 0

    private var lastLayoutSize: CGSize = .zero

    var onSelection: ((TabItem) -> Void)?

    private let motionController = LiquidLensMotionController()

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

    // MARK: - Accessibility Geometry

    func frameForTab(_ tab: TabItem) -> CGRect? {
        guard let index = tabs.firstIndex(of: tab),
              normalContent.arrangedSubviews.indices.contains(index) else {
            return nil
        }
        let item = normalContent.arrangedSubviews[index]
        guard !item.bounds.isEmpty else { return nil }
        return convert(item.bounds, from: item)
    }

    // MARK: - Reduce Motion

    func setReduceMotion(_ enabled: Bool) {
        guard reduceMotion != enabled else { return }
        reduceMotion = enabled
        guard enabled else { return }

        // This runs only when the accessibility setting changes, not when
        // the scene activates. Leave ordinary lens animations untouched.
        if isLifted {
            setLifted(false)
        }
        let currentTarget = isTracking
            ? (lens?.layer.position.x ?? fallbackSelection.center.x)
            : centerForIndex(selectedIndex)
        moveLens(to: currentTarget, duration: 0, flexEnabled: false)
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
        guard !lifted || !reduceMotion else { return }
        guard isLifted != lifted else {
            return
        }

        isLifted = lifted

        lensController.setLifted(
            lifted,
            animated: !reduceMotion
        )

        setLensSize(
            lifted: lifted,
            animated: !reduceMotion
        )

        let contentScale: CGFloat = lifted ? 1.15 : 1

        let updates = {
            self.restingBackground.alpha = lifted ? 0 : 1

            for container in self.selectedContent.arrangedSubviews {
                container.subviews.first?.transform = CGAffineTransform(
                    scaleX: contentScale,
                    y: contentScale
                )
            }
        }

        if reduceMotion {
            UIView.performWithoutAnimation(updates)
        } else {
            UIView.animate(
                withDuration: movementDuration,
                delay: 0,
                options: [
                    .allowUserInteraction,
                    .beginFromCurrentState,
                    .curveEaseInOut
                ],
                animations: updates
            )
        }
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

    // MARK: - Lens Movement

    private func moveLens(
        to x: CGFloat,
        duration: TimeInterval,
        flexEnabled: Bool
    ) {
        guard itemWidth > 0 else {
            return
        }

        let duration = reduceMotion ? 0 : duration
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

        motionController.move(
            lensLayer: lens.layer,
            punchoutLayer: punchoutView.layer,
            to: center,
            duration: duration,
            flexEnabled: flexEnabled,
            liftedWidth: liftedSize.width
        )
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

        if reduceMotion {
            setLifted(false)
            return
        }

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
            UIView.performWithoutAnimation(updates)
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
