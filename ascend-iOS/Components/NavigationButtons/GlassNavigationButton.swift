import SwiftUI
import UIKit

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

    init(
        systemImage: String,
        accessibilityLabel: String,
        tint: GlassNavigationButtonTint = .standard,
        clear: Bool = false,
        isEnabled: Bool = true,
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
    }

    init(
        _ title: String,
        bold: Bool = false,
        tint: GlassNavigationButtonTint = .standard,
        clear: Bool = false,
        isEnabled: Bool = true,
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
    }

    var body: some View {
        GlassNavigationButtonGroup(items: [item], tint: tint, clear: clear)
    }
}

/// Multiple actions in one native glass capsule. Item IDs must be unique and stable.
struct GlassNavigationButtonGroup: View {
    let items: [GlassNavigationButtonItem]
    var tint: GlassNavigationButtonTint = .standard
    var clear = false

    var body: some View {
        GlassNavigationButtonRepresentable(items: items, tint: tint, clear: clear)
            .fixedSize(horizontal: true, vertical: true)
    }
}

private struct GlassNavigationButtonRepresentable: UIViewRepresentable {
    let items: [GlassNavigationButtonItem]
    let tint: GlassNavigationButtonTint
    let clear: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection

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
            isRightToLeft: layoutDirection == .rightToLeft
        )
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        uiView: GlassNavigationButtonNativeView,
        context: Context
    ) -> CGSize? {
        uiView.intrinsicContentSize
    }
}
