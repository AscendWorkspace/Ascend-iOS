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
        .padding(.top, ScreenNavigationBarMetrics.contentTop(topInset))
        .background(Color(uiColor: .systemGroupedBackground))
        .overlay(alignment: .top) {
            ScreenNavigationBar(title: "Analytics", onBack: onBack)
                .padding(.top, topInset + ScreenNavigationBarMetrics.topSpacing)
        }
    }
}
