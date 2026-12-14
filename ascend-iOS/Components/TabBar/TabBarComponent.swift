import SwiftUI

enum TabItem: String, CaseIterable, Identifiable {
    case home
    case skills
    case quests
    case profile

    var id: String {
        rawValue
    }

    var title: String {
        rawValue.capitalized
    }

    var icon: String {
        switch self {
        case .home:
            "house"

        case .skills:
            "brain.head.profile"

        case .quests:
            "checklist"

        case .profile:
            "person"
        }
    }
}

struct TabBarComponent: UIViewRepresentable {

    @Binding var selectedTab: TabItem
    var isHidden = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeCoordinator() -> TabBarAccessibility {
        TabBarAccessibility()
    }

    func makeUIView(
        context: Context
    ) -> TabBarNativeView {
        let view = TabBarNativeView(frame: .zero)

        view.onSelection = { tab in
            selectedTab = tab
        }

        view.setReduceMotion(reduceMotion)
        view.select(selectedTab)
        context.coordinator.update(
            view: view,
            selectedTab: selectedTab,
            isHidden: isHidden
        )

        return view
    }

    func updateUIView(
        _ uiView: TabBarNativeView,
        context: Context
    ) {
        uiView.onSelection = { tab in
            selectedTab = tab
        }

        uiView.setReduceMotion(reduceMotion)
        uiView.select(selectedTab)
        context.coordinator.update(
            view: uiView,
            selectedTab: selectedTab,
            isHidden: isHidden
        )
    }
}

#Preview {
    @Previewable @State var selectedTab: TabItem = .home

    VStack {
        Spacer()

        TabBarComponent(selectedTab: $selectedTab)
            .frame(height: 64)
            .padding(.horizontal, 20)
    }
}
