import UIKit

enum GlassMaterial: Equatable {
    case panel
    case untinted
    case clear
    case tinted(UIColor, clear: Bool = false)

    func makeEffect(isDark: Bool, isInteractive: Bool) -> UIGlassEffect {
        let style: UIGlassEffect.Style
        let tint: UIColor?

        switch self {
        case .panel:
            style = .regular
            tint = UIColor(white: 1, alpha: isDark ? 0.025 : 0.1)
        case .untinted:
            style = .regular
            tint = nil
        case .clear:
            style = .clear
            tint = isDark ? UIColor(white: 0, alpha: 0.28) : nil
        case let .tinted(color, clear):
            style = clear ? .clear : .regular
            tint = color
        }

        let effect = UIGlassEffect(style: style)
        // A flight can configure an effect before UIKit has propagated its
        // parent traits. Resolve dynamic tints for the requested appearance.
        effect.tintColor = tint?.resolvedColor(with: UITraitCollection(
            userInterfaceStyle: isDark ? .dark : .light
        ))
        effect.isInteractive = isInteractive
        return effect
    }
}
