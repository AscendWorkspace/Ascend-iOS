import SwiftUI

/// Names match the Icon Composer files registered as alternate app icons.
enum AppIconOption: String, CaseIterable, Identifiable {
    case light = "AppIconLight"
    case dark = "AppIconDark"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var preview: some View {
        // Use the original logo artwork. Icon Composer renders the actual
        // Home Screen icon; this is a lightweight in-app representation.
        ZStack {
            RoundedRectangle(cornerRadius: 19)
                .fill(self == .light ? Color.white : Color.black)

            Image("LaunchLogo")
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .foregroundStyle(self == .light ? Color.black : Color.white)
                .padding(9)
        }
        .frame(width: 80, height: 80)
        .overlay {
            RoundedRectangle(cornerRadius: 19)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        }
        .accessibilityHidden(true)
    }
}
