import SwiftUI
import UIKit

/// Capsule roles are stable across screens. Equal-frame, equal-material pairs
/// can keep one glass surface while their foreground items exchange.
enum ScreenNavigationCapsuleRole: Hashable, Sendable {
    case leading
    case trailing
}

enum GlassNavigationButtonTint: Equatable {
    case standard
    case accent

    func material(clear: Bool) -> GlassMaterial {
        switch self {
        case .standard:
            clear ? .clear : .panel
        case .accent:
            .tinted(.systemBlue, clear: clear)
        }
    }

    var foregroundColor: UIColor {
        switch self {
        case .standard: .label
        case .accent: .white
        }
    }
}

struct GlassNavigationButtonItem: Identifiable {
    enum Content: Equatable {
        case icon(String)
        case text(String, bold: Bool)
    }

    let id: String
    let content: Content
    let accessibilityLabel: String
    let isEnabled: Bool
    let action: () -> Void

    init(
        id: String,
        systemImage: String,
        accessibilityLabel: String,
        isEnabled: Bool = true,
        action: @escaping () -> Void
    ) {
        self.id = id
        self.content = .icon(systemImage)
        self.accessibilityLabel = accessibilityLabel
        self.isEnabled = isEnabled
        self.action = action
    }

    init(
        id: String,
        title: String,
        bold: Bool = false,
        accessibilityLabel: String? = nil,
        isEnabled: Bool = true,
        action: @escaping () -> Void
    ) {
        self.id = id
        self.content = .text(title, bold: bold)
        self.accessibilityLabel = accessibilityLabel ?? title
        self.isEnabled = isEnabled
        self.action = action
    }
}

struct GlassNavigationButton: View {
    let item: GlassNavigationButtonItem
    var tint: GlassNavigationButtonTint = .standard
    var clear = false
    var capsuleRole: ScreenNavigationCapsuleRole?

    init(
        systemImage: String,
        accessibilityLabel: String,
        tint: GlassNavigationButtonTint = .standard,
        clear: Bool = false,
        isEnabled: Bool = true,
        capsuleRole: ScreenNavigationCapsuleRole? = nil,
        action: @escaping () -> Void
    ) {
        item = GlassNavigationButtonItem(
            id: "button",
            systemImage: systemImage,
            accessibilityLabel: accessibilityLabel,
            isEnabled: isEnabled,
            action: action
        )
        self.tint = tint
        self.clear = clear
        self.capsuleRole = capsuleRole
    }

    init(
        _ title: String,
        bold: Bool = false,
        tint: GlassNavigationButtonTint = .standard,
        clear: Bool = false,
        isEnabled: Bool = true,
        capsuleRole: ScreenNavigationCapsuleRole? = nil,
        action: @escaping () -> Void
    ) {
        item = GlassNavigationButtonItem(
            id: "button",
            title: title,
            bold: bold,
            isEnabled: isEnabled,
            action: action
        )
        self.tint = tint
        self.clear = clear
        self.capsuleRole = capsuleRole
    }

    var body: some View {
        GlassNavigationButtonGroup(
            items: [item], tint: tint, clear: clear, capsuleRole: capsuleRole
        )
    }
}

/// Multiple actions in one native glass capsule. Item IDs must be unique and stable.
struct GlassNavigationButtonGroup: View {
    let items: [GlassNavigationButtonItem]
    var tint: GlassNavigationButtonTint = .standard
    var clear = false
    var animatesContentChanges = false
    // Explicit mode changes pulse every capsule in the row, independently
    // of SwiftUI transaction propagation or item identity.
    var pulseTrigger: Bool? = nil
    var capsuleRole: ScreenNavigationCapsuleRole? = nil

    var body: some View {
        GlassNavigationButtonRepresentable(
            items: items,
            tint: tint,
            clear: clear,
            animatesContentChanges: animatesContentChanges,
            pulseTrigger: pulseTrigger,
            capsuleRole: capsuleRole
        )
        .fixedSize(horizontal: true, vertical: true)
    }
}

private struct GlassNavigationButtonRepresentable: UIViewRepresentable {
    let items: [GlassNavigationButtonItem]
    let tint: GlassNavigationButtonTint
    let clear: Bool
    let animatesContentChanges: Bool
    let pulseTrigger: Bool?
    let capsuleRole: ScreenNavigationCapsuleRole?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.screenNavigationBarRegistry) private var screenNavigationBarRegistry

    func makeUIView(context: Context) -> GlassNavigationButtonNativeView {
        let view = GlassNavigationButtonNativeView(frame: .zero)
        updateUIView(view, context: context)
        return view
    }

    func updateUIView(_ uiView: GlassNavigationButtonNativeView, context: Context) {
        uiView.update(
            items: items,
            tint: tint,
            clear: clear,
            isDark: colorScheme == .dark,
            isEnabled: isEnabled,
            reduceMotion: reduceMotion,
            isRightToLeft: layoutDirection == .rightToLeft,
            pulseTrigger: pulseTrigger,
            animated: animatesContentChanges && !reduceMotion
                && !context.transaction.disablesAnimations
                && context.transaction.animation != nil
        )
        if let role = capsuleRole {
            screenNavigationBarRegistry?.register(
                role: role, view: uiView, items: items, tint: tint, clear: clear,
                isDark: colorScheme == .dark, isRightToLeft: layoutDirection == .rightToLeft
            )
        }
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        uiView: GlassNavigationButtonNativeView,
        context: Context
    ) -> CGSize? {
        uiView.intrinsicContentSize
    }
}
