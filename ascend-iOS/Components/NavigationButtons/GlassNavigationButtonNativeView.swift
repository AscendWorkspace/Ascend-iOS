import UIKit

private enum NavigationButtonMetrics {
    static let height: CGFloat = 44
    static let minimumWidth: CGFloat = 44
    static let textInset: CGFloat = 12
    static let textSize: CGFloat = 17
    static let iconSize: CGFloat = 20
    static let pressedAlpha: CGFloat = 0.6
    static let releaseDuration: TimeInterval = 0.2
}

final class GlassNavigationButtonNativeView: UIView {
    private let glass = GlassBackgroundView(frame: .zero)
    private var transitionPlatterDetached = false
    private var previousPulseTrigger: Bool?
    private var scalePulse: ScreenNavigationScalePulse?
    private static let scalePulseKey = "navigation.inPlaceScalePulse"

    private func stopScalePulse() {
        scalePulse = nil
        glass.layer.removeAnimation(forKey: Self.scalePulseKey)
    }

    /// Use the same two-axis pulse as a matched screen-transition platter.
    /// Animate only the live glass subtree, not the SwiftUI layout or hit targets.
    private func playScalePulse(size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        let layer = glass.layer
        let now = CACurrentMediaTime()
        let oldAnimation = layer.animation(forKey: Self.scalePulseKey)
        let current: (scale: CGSize, velocity: CGSize)
        if let scalePulse, let oldAnimation {
            // beginTime is resolved by Core Animation at the first commit.
            let elapsed = oldAnimation.beginTime > 0
                ? max(0, layer.convertTime(now, from: nil) - oldAnimation.beginTime)
                : 0
            current = scalePulse.state(at: elapsed)
        } else {
            current = (CGSize(width: 1, height: 1), .zero)
        }
        let next = ScreenNavigationScalePulse(size: size,
                                             initialScale: current.scale,
                                             initialVelocity: current.velocity)
        let times = next.sampleTimes
        let animation = CAKeyframeAnimation(keyPath: "transform")
        animation.values = times.map { time in
            let scale = next.state(at: time).scale
            return NSValue(caTransform3D: CATransform3DMakeScale(scale.width, scale.height, 1))
        }
        animation.keyTimes = times.map { NSNumber(value: $0 / next.duration) }
        animation.duration = next.duration
        animation.calculationMode = .linear
        animation.fillMode = .backwards
        // A fresh pulse starts at the commit, so both sides share its origin.
        // A reversal already on screen continues from its current phase.
        if let oldAnimation, oldAnimation.beginTime > 0 {
            animation.beginTime = layer.convertTime(now, from: nil)
        }
        scalePulse = next
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.add(animation, forKey: Self.scalePulseKey)
        CATransaction.commit()
    }

    /// Keep the representable and its intrinsic size in SwiftUI's layout,
    /// but physically detach the native glass while the flight draws it.
    /// A layer opacity of zero is not a reliable visibility gate for UIGlassEffect.
    func setTransitionPlatterDetached(_ detached: Bool) {
        guard transitionPlatterDetached != detached else { return }
        transitionPlatterDetached = detached
        UIView.performWithoutAnimation {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if detached {
                stopScalePulse()
                glass.removeFromSuperview()
            } else {
                glass.frame = bounds
                addSubview(glass)
                setNeedsLayout()
                layoutIfNeeded()
            }
            CATransaction.commit()
        }
    }

    /// A flight owns its glass separately. Never install a CAFilter on the
    /// UIVisualEffectView's managed content layer; only filter this plain host.
    static func makeTransitionItemsView(
        item: GlassNavigationButtonItem,
        tint: GlassNavigationButtonTint,
        size: CGSize
    ) -> UIView {
        let host = UIView(frame: CGRect(origin: .zero, size: size))
        host.isUserInteractionEnabled = false
        host.accessibilityElementsHidden = true
        let button = NavigationActionButton(frame: host.bounds)
        button.update(item: item, tint: tint, isEnabled: item.isEnabled,
                      reduceMotion: true, animated: false)
        host.addSubview(button)
        button.setNeedsLayout()
        button.layoutIfNeeded()
        return host
    }

    private var buttons: [String: NavigationActionButton] = [:]
    private var orderedButtons: [NavigationActionButton] = []
    private var isRightToLeft = false
    private var measuredSize: CGSize = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(glass)
        isAccessibilityElement = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(
        items: [GlassNavigationButtonItem],
        tint: GlassNavigationButtonTint,
        clear: Bool,
        isDark: Bool,
        isEnabled: Bool,
        reduceMotion: Bool,
        isRightToLeft: Bool,
        pulseTrigger: Bool? = nil,
        animated: Bool = false
    ) {
        let shouldPulse = previousPulseTrigger != nil && pulseTrigger != nil
            && previousPulseTrigger != pulseTrigger
        previousPulseTrigger = pulseTrigger
        if reduceMotion || pulseTrigger == nil || transitionPlatterDetached {
            stopScalePulse()
        }
        self.isRightToLeft = isRightToLeft
        overrideUserInterfaceStyle = isDark ? .dark : .light

        var seenIDs = Set<String>()
        let uniqueItems = items.filter { seenIDs.insert($0.id).inserted }
        for id in Array(buttons.keys) where !seenIDs.contains(id) {
            buttons.removeValue(forKey: id)?.removeFromSuperview()
        }

        orderedButtons = uniqueItems.map { item in
            let button: NavigationActionButton
            if let existing = buttons[item.id] {
                button = existing
            } else {
                button = NavigationActionButton(frame: .zero)
                buttons[item.id] = button
                glass.contentView.addSubview(button)
            }
            button.update(
                item: item,
                tint: tint,
                isEnabled: isEnabled && item.isEnabled,
                reduceMotion: reduceMotion,
                animated: animated && !transitionPlatterDetached
            )
            return button
        }

        let hasEnabledAction = orderedButtons.contains { $0.isEnabled }
        glass.update(
            material: tint.material(clear: clear),
            isDark: isDark,
            isInteractive: hasEnabledAction && !reduceMotion,
            animated: animated && !transitionPlatterDetached
        )
        glass.isHidden = orderedButtons.isEmpty
        accessibilityElements = orderedButtons.map { $0 as Any }

        let size = CGSize(
            width: orderedButtons.reduce(0) { $0 + $1.intrinsicContentSize.width },
            height: orderedButtons.isEmpty ? 0 : NavigationButtonMetrics.height
        )
        if measuredSize != size {
            measuredSize = size
            invalidateIntrinsicContentSize()
        }
        setNeedsLayout()
        if shouldPulse, !reduceMotion, !transitionPlatterDetached, window != nil {
            playScalePulse(size: size)
        }
    }

    override var intrinsicContentSize: CGSize {
        measuredSize
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        glass.frame = bounds

        // Keep hit targets fixed while UIKit animates the glass surface.
        var x = isRightToLeft ? bounds.width : 0
        for button in orderedButtons {
            let width = button.intrinsicContentSize.width
            if isRightToLeft { x -= width }
            button.frame = CGRect(x: x, y: 0, width: width, height: bounds.height)
            if !isRightToLeft { x += width }
        }
    }
}

private final class NavigationActionButton: UIButton {
    private let glyph = UIImageView()
    private let textLabel = UILabel()
    private let labelContainer = UIView()
    private var content: GlassNavigationButtonItem.Content?
    private var action: (() -> Void)?
    private var reduceMotion = false

    override init(frame: CGRect) {
        super.init(frame: frame)

        labelContainer.isUserInteractionEnabled = false
        labelContainer.isAccessibilityElement = false
        glyph.isAccessibilityElement = false
        glyph.contentMode = .center
        textLabel.isAccessibilityElement = false
        textLabel.textAlignment = .center

        addSubview(labelContainer)
        labelContainer.addSubview(glyph)
        labelContainer.addSubview(textLabel)
        addTarget(self, action: #selector(handlePress), for: .touchUpInside)
        isAccessibilityElement = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(
        item: GlassNavigationButtonItem,
        tint: GlassNavigationButtonTint,
        isEnabled: Bool,
        reduceMotion: Bool,
        animated: Bool
    ) {
        action = item.action
        let motionChanged = self.reduceMotion != reduceMotion
        self.reduceMotion = reduceMotion

        let contentChanged = content != item.content
        let shouldTransition = animated && content != nil && contentChanged
        self.isEnabled = isEnabled

        let updateContent = {
            if contentChanged {
                self.content = item.content
                switch item.content {
                case let .icon(name):
                    self.glyph.image = UIImage(
                        systemName: name,
                        withConfiguration: UIImage.SymbolConfiguration(
                            pointSize: NavigationButtonMetrics.iconSize,
                            weight: .medium
                        )
                    )?.withRenderingMode(.alwaysTemplate)
                    self.glyph.isHidden = false
                    self.textLabel.isHidden = true
                    self.textLabel.text = nil
                case let .text(title, bold):
                    self.textLabel.font = .systemFont(
                        ofSize: NavigationButtonMetrics.textSize,
                        weight: bold ? .bold : .medium
                    )
                    self.textLabel.text = title
                    self.textLabel.isHidden = false
                    self.glyph.isHidden = true
                    self.glyph.image = nil
                }
                self.invalidateIntrinsicContentSize()
                self.setNeedsLayout()
            }
            self.glyph.tintColor = tint.foregroundColor
            // Telegram dims disabled text while retaining the icon's normal tint.
            self.textLabel.textColor = isEnabled
                ? tint.foregroundColor
                : tint.foregroundColor.withAlphaComponent(0.5)
        }
        if shouldTransition {
            UIView.transition(
                with: labelContainer,
                duration: 0.2,
                options: [.transitionCrossDissolve, .beginFromCurrentState, .allowUserInteraction],
                animations: updateContent
            )
        } else {
            updateContent()
        }
        accessibilityLabel = item.accessibilityLabel
        accessibilityTraits = isEnabled ? .button : [.button, .notEnabled]
        if !isEnabled || motionChanged {
            updateHighlight(animated: false)
        }
    }

    override var intrinsicContentSize: CGSize {
        let width: CGFloat
        switch content {
        case .icon:
            width = glyph.image?.size.width ?? 0
        case .text:
            width = ceil(textLabel.intrinsicContentSize.width) + NavigationButtonMetrics.textInset * 2
        case nil:
            width = 0
        }
        return CGSize(
            width: max(NavigationButtonMetrics.minimumWidth, width),
            height: NavigationButtonMetrics.height
        )
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        labelContainer.frame = bounds
        glyph.frame = labelContainer.bounds
        textLabel.frame = labelContainer.bounds.insetBy(dx: NavigationButtonMetrics.textInset, dy: 0)
    }

    override var isHighlighted: Bool {
        didSet {
            guard oldValue != isHighlighted else { return }
            updateHighlight(animated: !isHighlighted && !reduceMotion)
        }
    }

    private func updateHighlight(animated: Bool) {
        let alpha: CGFloat = isEnabled && isHighlighted ? NavigationButtonMetrics.pressedAlpha : 1
        if animated {
            UIView.animate(
                withDuration: NavigationButtonMetrics.releaseDuration,
                delay: 0,
                options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseInOut]
            ) {
                self.labelContainer.alpha = alpha
            }
        } else {
            labelContainer.layer.removeAllAnimations()
            UIView.performWithoutAnimation {
                labelContainer.alpha = alpha
            }
        }
    }

    @objc private func handlePress() {
        guard isEnabled else { return }
        action?()
    }

    override func accessibilityActivate() -> Bool {
        guard isEnabled, action != nil else { return false }
        handlePress()
        return true
    }
}
