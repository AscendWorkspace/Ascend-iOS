import UIKit

final class GlassBackgroundView: UIView {
    private struct Configuration: Equatable {
        let material: GlassMaterial
        let isDark: Bool
        let isInteractive: Bool
    }

    private let effectView = UIVisualEffectView()
    private var configuration: Configuration?

    var contentView: UIView {
        effectView.contentView
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(effectView)
        isAccessibilityElement = false
        effectView.isAccessibilityElement = false
        effectView.contentView.isAccessibilityElement = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(
        material: GlassMaterial,
        isDark: Bool,
        isInteractive: Bool,
        animated: Bool = false
    ) {
        let configuration = Configuration(
            material: material,
            isDark: isDark,
            isInteractive: isInteractive
        )
        guard self.configuration != configuration else { return }
        let previous = self.configuration
        self.configuration = configuration

        effectView.overrideUserInterfaceStyle = isDark ? .dark : .light
        let effect = material.makeEffect(
            isDark: isDark,
            isInteractive: isInteractive
        )
        if animated, let previous, previous.isDark == isDark {
            UIView.animate(
                withDuration: 0.25,
                delay: 0,
                options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseInOut]
            ) {
                self.effectView.effect = effect
            }
        } else {
            effectView.effect = effect
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        effectView.frame = bounds
        // Let UIKit draw the glass outline, without clipping its interactive expansion.
        effectView.layer.cornerRadius = min(bounds.width, bounds.height) * 0.5
    }
}
