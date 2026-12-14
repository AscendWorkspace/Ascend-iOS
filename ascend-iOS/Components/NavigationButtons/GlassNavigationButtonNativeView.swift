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
        isRightToLeft: Bool
    ) {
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
                reduceMotion: reduceMotion
            )
            return button
        }

        let hasEnabledAction = orderedButtons.contains { $0.isEnabled }
        glass.update(
            material: tint.material(clear: clear),
            isDark: isDark,
            isInteractive: hasEnabledAction && !reduceMotion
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
        reduceMotion: Bool
    ) {
        action = item.action
        let motionChanged = self.reduceMotion != reduceMotion
        self.reduceMotion = reduceMotion

        if content != item.content {
            content = item.content
            switch item.content {
            case let .icon(name):
                glyph.image = UIImage(
                    systemName: name,
                    withConfiguration: UIImage.SymbolConfiguration(
                        pointSize: NavigationButtonMetrics.iconSize,
                        weight: .medium
                    )
                )?.withRenderingMode(.alwaysTemplate)
                glyph.isHidden = false
                textLabel.isHidden = true
                textLabel.text = nil
            case let .text(title, bold):
                textLabel.font = .systemFont(
                    ofSize: NavigationButtonMetrics.textSize,
                    weight: bold ? .bold : .medium
                )
                textLabel.text = title
                textLabel.isHidden = false
                glyph.isHidden = true
                glyph.image = nil
            }
            invalidateIntrinsicContentSize()
            setNeedsLayout()
        }

        self.isEnabled = isEnabled
        glyph.tintColor = tint.foregroundColor
        // Telegram dims disabled text while retaining the icon's normal tint.
        textLabel.textColor = isEnabled
            ? tint.foregroundColor
            : tint.foregroundColor.withAlphaComponent(0.5)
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
