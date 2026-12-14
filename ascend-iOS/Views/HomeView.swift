import SwiftUI

struct HomeView: View {
    var body: some View {
        GeometryReader { geometry in
            TabScrollView(tab: .home) {
                Text("Skills")
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: geometry.size.height)
            }
        }
    }
}
