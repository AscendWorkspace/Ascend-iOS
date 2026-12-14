import SwiftUI

struct SkillsView: View {
    let topInset: CGFloat

    var body: some View {
        RootTabPage(tab: .skills, topInset: topInset) {
            Color.clear.frame(height: 0)
        }
    }
}
