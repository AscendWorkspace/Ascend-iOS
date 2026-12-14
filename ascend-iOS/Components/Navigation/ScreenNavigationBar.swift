import SwiftUI

/// Shared chrome for root tabs and pushed pages. Keep the existing glass groups
/// supplied by callers, so their identities and registered capsule roles survive.
struct ScreenNavigationBar<Leading: View, Trailing: View>: View {
    let title: String?
    @ViewBuilder let leading: () -> Leading
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        Group {
            if let title {
                ZStack {
                    Text(title)
                        .font(.system(size: 17, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                        .allowsHitTesting(false)
                    buttons
                }
            } else {
                buttons
            }
        }
        .frame(height: ScreenNavigationBarMetrics.height)
        .padding(.horizontal, 16)
    }

    private var buttons: some View {
        HStack {
            leading()
            Spacer(minLength: 0)
                .allowsHitTesting(false)
            trailing()
        }
    }
}

extension ScreenNavigationBar where Leading == EmptyView, Trailing == EmptyView {
    init(title: String) {
        self.init(title: title, leading: { EmptyView() }, trailing: { EmptyView() })
    }
}

extension ScreenNavigationBar where Leading == GlassNavigationButton, Trailing == EmptyView {
    init(title: String, onBack: @escaping () -> Void) {
        self.init(title: title, leading: {
            GlassNavigationButton(
                systemImage: "chevron.backward",
                accessibilityLabel: "Back",
                capsuleRole: .leading,
                action: onBack
            )
        }, trailing: { EmptyView() })
    }
}

/// Shared metrics for reserving scroll content beneath the sticky row.
enum ScreenNavigationBarMetrics {
    static let height: CGFloat = 44
    static let topSpacing: CGFloat = 4
    static func contentTop(_ safeTop: CGFloat) -> CGFloat { safeTop + topSpacing + height }
}
