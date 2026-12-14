import SwiftUI
import UIKit

struct AppearanceView: View {
    let topInset: CGFloat
    let onBack: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedIcon: AppIconOption?
    @State private var isChangingIcon = false
    @State private var errorMessage: String?

    private let navigationHeight: CGFloat = 44
    private let navigationTopSpacing: CGFloat = 4

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("APP ICON")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 16)
                    .accessibilityAddTraits(.isHeader)

                HStack(spacing: 0) {
                    ForEach(AppIconOption.allCases) { option in
                        iconButton(option)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.vertical, 16)
                .padding(.horizontal, 12)
                .background(
                    Color(uiColor: .secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 26, style: .continuous)
                )
                .disabled(isChangingIcon)

                if selectedIcon == nil {
                    Text("The default icon follows the system appearance. Choose an icon to change it.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, topInset + navigationTopSpacing + navigationHeight + 24)
            .padding(.bottom, 24)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemGroupedBackground))
        .overlay(alignment: .top) {
            navigationBar
                .padding(.top, topInset + navigationTopSpacing)
        }
        .onAppear(perform: refreshSelection)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, !isChangingIcon {
                refreshSelection()
            }
        }
        .alert("App Icon", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var navigationBar: some View {
        ZStack {
            Text("Appearance")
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
        .frame(height: navigationHeight)
        .padding(.horizontal, 16)
    }

    private func iconButton(_ option: AppIconOption) -> some View {
        let isSelected = selectedIcon == option

        return Button {
            Task { await changeIcon(to: option) }
        } label: {
            VStack(spacing: 9) {
                option.preview

                Text(option.title)
                    .font(.system(size: 15))
                    .foregroundStyle(.primary)

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22))
                    .foregroundStyle(isSelected ? Color.accentColor : Color(uiColor: .tertiaryLabel))
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func refreshSelection() {
        selectedIcon = UIApplication.shared.alternateIconName.flatMap(AppIconOption.init(rawValue:))
    }

    private func changeIcon(to option: AppIconOption) async {
        guard !isChangingIcon, selectedIcon != option else { return }
        guard UIApplication.shared.supportsAlternateIcons else {
            errorMessage = "Changing the app icon is not supported on this device."
            return
        }

        isChangingIcon = true
        defer { isChangingIcon = false }

        do {
            try await UIApplication.shared.setAlternateIconName(option.rawValue)
            refreshSelection()
        } catch {
            refreshSelection()
            errorMessage = "Couldn't change the app icon. Please try again."
        }
    }
}

#Preview {
    GeometryReader { geometry in
        AppearanceView(topInset: geometry.safeAreaInsets.top, onBack: {})
            .ignoresSafeArea(.container, edges: .top)
    }
}
