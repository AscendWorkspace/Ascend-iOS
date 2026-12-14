import SwiftUI
import UIKit

/// One independent glass surface, containing one or more navigation actions.
struct GlassNavigationButtonCapsule: Identifiable {
    let id: String
    let items: [GlassNavigationButtonItem]
    var tint: GlassNavigationButtonTint = .standard
    var clear = false
}

/// Independent capsules in a shared native glass container, rather than a single
/// glass background. Keep capsule and item IDs stable when changing spacing.
struct GlassNavigationButtonCapsules: View {
    let capsules: [GlassNavigationButtonCapsule]
    /// The actual gap between capsules, not the glass container's SDF smoothness.
    var spacing: CGFloat = 12

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        AnimatedLayout(capsules: capsules, spacing: spacing)
            .transaction { transaction in
                if reduceMotion {
                    transaction.animation = nil
                    transaction.disablesAnimations = true
                }
            }
            .fixedSize(horizontal: true, vertical: true)
    }

    private struct AnimatedLayout: View, Animatable {
        let capsules: [GlassNavigationButtonCapsule]
        var spacing: CGFloat

        var animatableData: CGFloat {
            get { spacing }
            set { spacing = newValue }
        }

        var body: some View {
            GlassNavigationCapsulesRepresentable(capsules: capsules, spacing: spacing)
        }
    }
}

private struct GlassNavigationCapsulesRepresentable: UIViewRepresentable {
    let capsules: [GlassNavigationButtonCapsule]
    let spacing: CGFloat

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection

    func makeUIView(context: Context) -> GlassNavigationCapsulesNativeView {
        let view = GlassNavigationCapsulesNativeView(frame: .zero)
        updateUIView(view, context: context)
        return view
    }

    func updateUIView(_ uiView: GlassNavigationCapsulesNativeView, context: Context) {
        uiView.update(
            capsules: capsules,
            spacing: spacing,
            isDark: colorScheme == .dark,
            isEnabled: isEnabled,
            reduceMotion: reduceMotion,
            isRightToLeft: layoutDirection == .rightToLeft
        )
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        uiView: GlassNavigationCapsulesNativeView,
        context: Context
    ) -> CGSize? {
        uiView.intrinsicContentSize
    }
}

private final class GlassNavigationCapsulesNativeView: UIView {
    // Telegram's navigation platters use smoothness 12, rather than the
    // general-purpose GlassBackgroundContainerView default of 7.
    private let glass = GlassBackgroundContainerView(spacing: 12)
    private var viewsByID: [String: GlassNavigationButtonNativeView] = [:]
    private var orderedViews: [GlassNavigationButtonNativeView] = []
    private var spacing: CGFloat = 12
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
        capsules: [GlassNavigationButtonCapsule],
        spacing: CGFloat,
        isDark: Bool,
        isEnabled: Bool,
        reduceMotion: Bool,
        isRightToLeft: Bool
    ) {
        self.spacing = spacing.isFinite ? max(0, spacing) : 12
        self.isRightToLeft = isRightToLeft
        overrideUserInterfaceStyle = isDark ? .dark : .light

        var seen = Set<String>()
        let visibleCapsules = capsules.filter {
            !$0.items.isEmpty && seen.insert($0.id).inserted
        }
        for id in Array(viewsByID.keys) where !seen.contains(id) {
            viewsByID.removeValue(forKey: id)?.removeFromSuperview()
        }

        orderedViews = visibleCapsules.map { capsule in
            let view: GlassNavigationButtonNativeView
            if let existing = viewsByID[capsule.id] {
                view = existing
            } else {
                view = GlassNavigationButtonNativeView(frame: .zero)
                viewsByID[capsule.id] = view
                glass.contentView.addSubview(view)
            }
            view.update(
                items: capsule.items,
                tint: capsule.tint,
                clear: capsule.clear,
                isDark: isDark,
                isEnabled: isEnabled,
                reduceMotion: reduceMotion,
                isRightToLeft: isRightToLeft
            )
            return view
        }

        accessibilityElements = orderedViews.flatMap { $0.accessibilityElements ?? [] }
        let sizes = orderedViews.map(\.intrinsicContentSize)
        let width = sizes.reduce(CGFloat.zero) { $0 + $1.width }
            + CGFloat(max(0, sizes.count - 1)) * self.spacing
        let size = CGSize(width: width, height: sizes.map(\.height).max() ?? 0)
        if size != measuredSize {
            measuredSize = size
            invalidateIntrinsicContentSize()
        }
        setNeedsLayout()
    }

    override var intrinsicContentSize: CGSize { measuredSize }

    override func layoutSubviews() {
        super.layoutSubviews()
        // SwiftUI interpolates the gap. Lay out the actual surfaces at that gap,
        // without adding another animation or scaling the hit targets.
        UIView.performWithoutAnimation {
            glass.frame = bounds
            var x = isRightToLeft ? bounds.width : 0
            for view in orderedViews {
                let size = view.intrinsicContentSize
                if isRightToLeft { x -= size.width }
                view.frame = CGRect(x: x, y: (bounds.height - size.height) * 0.5,
                                    width: size.width, height: size.height)
                view.layoutIfNeeded()
                x += isRightToLeft ? -spacing : size.width + spacing
            }
        }
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}
