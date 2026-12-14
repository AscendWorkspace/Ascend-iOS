import SwiftUI
import UIKit

/// The navigation destination is ready for real profile statistics.
/// Do not display fabricated analytics while there is no data source.
struct ProfileAnalyticsView: View {
    let topInset: CGFloat
    let onBack: () -> Void

    var body: some View {
        ContentUnavailableView(
            "No Analytics Yet",
            systemImage: "chart.bar",
            description: Text("Your activity statistics will appear here.")
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.top, topInset + 48)
        .background(Color(uiColor: .systemGroupedBackground))
        .overlay(alignment: .top) {
            ZStack {
                Text("Analytics")
                    .font(.system(size: 17, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                    .allowsHitTesting(false)

                HStack {
                    GlassNavigationButton(
                        systemImage: "chevron.backward",
                        accessibilityLabel: "Back",
                        capsuleRole: .leading,
                        action: onBack
                    )
                    Spacer(minLength: 0)
                        .allowsHitTesting(false)
                }
            }
            .frame(height: 44)
            .padding(.horizontal, 16)
            .padding(.top, topInset + 4)
        }
    }
}
