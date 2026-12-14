import SwiftUI

struct ProfileView: View {

    @Environment(TabBarController.self)
    private var tabBarController

    var body: some View {
        VStack {
            Button {
                tabBarController.setTabBarHidden(
                    !tabBarController.isTabBarHidden,
                    for: .profile
                )
            } label: {
                Text(
                    tabBarController.isTabBarHidden
                        ? "Show Tab Bar"
                        : "Hide Tab Bar"
                )
            }
            .buttonStyle(.glassProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#Preview {
    ProfileView()
        .environment(TabBarController())
}
