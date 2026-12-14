import UIKit
import QuartzCore

// MARK: - Tab Bar

final class TabBarNativeView: UIView {

    // Rendering, lens and gesture extensions share module-internal state.
    // MARK: - Configuration

    let tabs = TabItem.allCases

    private let inset: CGFloat = 4
    private let liftedInset: CGFloat = 4

    let movementDuration: TimeInterval = 0.4
    let liftDuration: TimeInterval = 0.25
    let minimumLiftDuration: TimeInterval = 0.22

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
    let contentContainer = UIView()

    // MARK: - Content

    let normalContent = UIStackView()
    let selectedContent = UIStackView()

    private let liftedContainer = UIView()
    let restingBackground = TabBarRestingMaterialView()

    let fallbackSelection = UIView()

    // MARK: - Lens

    let lensController = LiquidLensComponent()

    var lens: UIView? {
        lensController.nativeView
    }

    let punchoutView = UIView()
    private let punchoutSink = UIView()
    private let punchoutTarget = UIView()

    // MARK: - Gesture State

    var selectedIndex = 0

    var isTracking = false
    var isLifted = false
    var reduceMotion = false

    var initialTouchX: CGFloat = 0
    var initialLensCenter: CGFloat = 0
    var lastTouchX: CGFloat = 0

    var liftTimestamp: CFTimeInterval = 0
    var gestureGeneration = 0

    private var lastLayoutSize: CGSize = .zero

    var onSelection: ((TabItem) -> Void)?

    let motionController = LiquidLensMotionController()

    // MARK: - Geometry

    var itemWidth: CGFloat {
        max(0, bounds.width - inset * 2)
            / CGFloat(tabs.count)
    }

    var restingSize: CGSize {
        CGSize(
            width: itemWidth,
            height: bounds.height - inset * 2
        )
    }

    var liftedSize: CGSize {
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

    func centerForIndex(
        _ index: Int
    ) -> CGFloat {
        inset + itemWidth * (CGFloat(index) + 0.5)
    }

    func indexForPosition(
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

    func clampPosition(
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

}
