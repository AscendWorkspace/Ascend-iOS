import UIKit

/// A native glass container. Every child keeps its own glass effect and content.
final class GlassBackgroundContainerView: UIView {
    private let effectView: UIVisualEffectView

    var contentView: UIView { effectView.contentView }

    init(spacing: CGFloat = 7) {
        let effect = UIGlassContainerEffect()
        effect.spacing = spacing
        effectView = UIVisualEffectView(effect: effect)
        super.init(frame: .zero)
        addSubview(effectView)
        isAccessibilityElement = false
        effectView.isAccessibilityElement = false
        contentView.isAccessibilityElement = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        effectView.frame = bounds
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, alpha > 0.01, isUserInteractionEnabled,
              self.point(inside: point, with: event) else { return nil }

        // A glass bridge is decorative. Only the actual capsules receive touches.
        for child in contentView.subviews.reversed() {
            if let hit = child.hitTest(convert(point, to: child), with: event) {
                return hit
            }
        }
        return nil
    }
}
