import SwiftUI
import PhotosUI
import UIKit

struct ProfileView: View {
    let topInset: CGFloat
    // Native glass is not reliably clipped by an offscreen SwiftUI tab.
    // Remove only the navigation row; keep the Profile state and scroll view.
    var showsNavigation = true
    var onAppearance: () -> Void = {}
    var onAnalytics: () -> Void = {}

    @AppStorage("profile.nickname") private var nickname = "User"
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(TabBarController.self) private var tabBarController

    @State private var isEditing = false
    @State private var draftNickname = ""
    @FocusState private var nicknameFocused: Bool
    @State private var savedAvatar: UIImage?
    @State private var draftAvatar: ProfileAvatarStore.PreparedAvatar?
    @State private var photoSelection: PhotosPickerItem?
    @State private var errorMessage: String?

    private let avatarSize: CGFloat = 125
    private let headerOffset: CGFloat = -35
    private let navigationHeight: CGFloat = 44
    private let navigationTopSpacing: CGFloat = 4

    var body: some View {
        TabScrollView(tab: .profile) {
            VStack(spacing: 24) {
                VStack(spacing: 8) {
                    avatar
                    identityLabel
                }
                .offset(y: headerOffset)
                .padding(.bottom, headerOffset)

                profileDetails
            }
            .frame(maxWidth: .infinity)
            .padding(.top, topInset + navigationTopSpacing + navigationHeight)
            .padding(.bottom, 24)
        }
        .overlay(alignment: .top) {
            if showsNavigation {
                navigationButtons
                    .padding(.top, topInset + navigationTopSpacing)
                    .transition(.identity)
            }
        }
        .task {
            savedAvatar = ProfileAvatarStore.load()
        }
        .task(id: photoSelection) {
            guard let selection = photoSelection else { return }
            await loadPhoto(selection)
        }
        .alert("Profile", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var navigationButtons: some View {
        HStack {
            GlassNavigationButtonGroup(
                items: [leadingItem],
                animatesContentChanges: true,
                pulseTrigger: isEditing,
                capsuleRole: .leading
            )

            Spacer(minLength: 0)
                .allowsHitTesting(false)

            // Keep the same UIKit button and capsule while changing the content.
            GlassNavigationButtonGroup(
                items: [primaryItem],
                tint: isEditing ? .accent : .standard,
                animatesContentChanges: true,
                pulseTrigger: isEditing,
                capsuleRole: .trailing
            )
        }
        .frame(height: navigationHeight)
        .padding(.horizontal, 16)
    }

    private var leadingItem: GlassNavigationButtonItem {
        GlassNavigationButtonItem(
            id: "profile-leading",
            systemImage: isEditing ? "xmark" : "chart.bar",
            accessibilityLabel: isEditing ? "Cancel" : "Analytics",
            action: {
                if isEditing {
                    cancelEditing()
                } else {
                    openAnalytics()
                }
            }
        )
    }

    private var primaryItem: GlassNavigationButtonItem {
        if isEditing {
            return .init(
                id: "profile-edit",
                systemImage: "checkmark",
                accessibilityLabel: "Done",
                isEnabled: photoSelection == nil && !trimmedDraftNickname.isEmpty,
                action: saveEditing
            )
        } else {
            return .init(
                id: "profile-edit",
                title: "Edit",
                action: beginEditing
            )
        }
    }

    private var displayName: String {
        let name = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "User" : name
    }

    private var trimmedDraftNickname: String {
        draftNickname.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var profileDetails: some View {
        // Both views keep their identity throughout the edit animation.
        // Collapse the inactive section, including its background and hit targets.
        VStack(spacing: 0) {
            ProfileSettingsSection(onAppearance: openAppearance)
                .opacity(isEditing ? 0 : 1)
                .frame(height: isEditing ? 0 : nil, alignment: .top)
                .clipped()
                .allowsHitTesting(!isEditing)
                .accessibilityHidden(isEditing)

            nicknameEditor
                .opacity(isEditing ? 1 : 0)
                .frame(height: isEditing ? nil : 0, alignment: .top)
                .clipped()
                .allowsHitTesting(isEditing)
                .accessibilityHidden(!isEditing)
        }
        .padding(.horizontal, 16)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: isEditing)
    }

    private var nicknameEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                TextField("Nickname", text: $draftNickname)
                    .font(.system(size: 17))
                    .textContentType(.nickname)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .focused($nicknameFocused)
                    .onSubmit { nicknameFocused = false }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)

                Button {
                    draftNickname = ""
                    nicknameFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 17, weight: .regular))
                        .foregroundStyle(Color(uiColor: .tertiaryLabel))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear nickname")
                .opacity(nicknameFocused && !draftNickname.isEmpty ? 1 : 0)
                .allowsHitTesting(nicknameFocused && !draftNickname.isEmpty)
                .accessibilityHidden(!nicknameFocused || draftNickname.isEmpty)
            }
            .padding(.leading, 16)
            .padding(.trailing, 4)
            .frame(minHeight: 52)
            .background(
                Color(uiColor: .secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 26, style: .continuous)
            )
            // Include the padding and the empty clear-button slot in the tap
            // target, without replacing the field's cursor/selection gestures.
            .contentShape(Rectangle())
            .simultaneousGesture(TapGesture().onEnded {
                if isEditing { nicknameFocused = true }
            })

            Text("Enter your name and add an optional profile photo")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
        }
    }

    private var avatar: some View {
        ZStack {
            Circle()
                .fill(Color.accentColor.opacity(0.16))

            if let image = (isEditing ? draftAvatar?.image : nil) ?? savedAvatar {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: avatarSize, height: avatarSize)
                    .transition(.opacity)
            } else {
                Text((isEditing ? trimmedDraftNickname : displayName).first.map { String($0).uppercased() } ?? "U")
                    .font(.system(size: 64, weight: .medium))
                    .foregroundStyle(Color.accentColor)
            }
        }
        .frame(width: avatarSize, height: avatarSize)
        .clipShape(Circle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Profile photo")
        .accessibilityAddTraits(.isImage)
    }

    private var identityLabel: some View {
        ZStack {
            if isEditing {
                PhotosPicker(selection: $photoSelection, matching: .images) {
                    HStack(spacing: 6) {
                        if photoSelection != nil {
                            ProgressView()
                                .controlSize(.small)
                        }
                        Text("Change Photo")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(Color.accentColor)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(photoSelection != nil)
                .transition(.opacity)
            } else {
                Text(displayName)
                    .font(.system(size: 28))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .transition(.opacity)
            }
        }
        .frame(height: 44)
        .padding(.horizontal, 16)
    }

    private func openAppearance() {
        guard !isEditing else { return }
        onAppearance()
    }

    private func openAnalytics() {
        guard !isEditing else { return }
        onAnalytics()
    }

    private func beginEditing() {
        guard !isEditing else { return }
        draftAvatar = nil
        photoSelection = nil
        draftNickname = displayName
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
            isEditing = true
            tabBarController.setTabBarHidden(true, for: .profile)
        }
    }

    private func cancelEditing() {
        nicknameFocused = false
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
            photoSelection = nil
            draftAvatar = nil
            draftNickname = ""
            isEditing = false
            tabBarController.setTabBarHidden(false, for: .profile)
        }
    }

    private func saveEditing() {
        guard isEditing, photoSelection == nil, !trimmedDraftNickname.isEmpty else { return }
        do {
            if let draftAvatar {
                try ProfileAvatarStore.save(draftAvatar.data)
                savedAvatar = draftAvatar.image
            }
            nickname = trimmedDraftNickname
            cancelEditing()
        } catch {
            errorMessage = "Couldn't save the profile photo. Please try again."
        }
    }

    private func loadPhoto(_ selection: PhotosPickerItem) async {
        defer {
            if !Task.isCancelled, photoSelection == selection {
                photoSelection = nil
            }
        }
        do {
            guard let data = try await selection.loadTransferable(type: Data.self) else {
                throw ProfileAvatarStore.AvatarError.invalidImage
            }
            try Task.checkCancellation()
            guard isEditing, photoSelection == selection else { return }
            let prepared = try ProfileAvatarStore.prepare(data)
            try Task.checkCancellation()
            guard isEditing, photoSelection == selection else { return }
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                draftAvatar = prepared
            }
        } catch is CancellationError {
            // The selection or edit session was cancelled.
        } catch {
            guard !Task.isCancelled, isEditing, photoSelection == selection else { return }
            errorMessage = "Couldn't load the selected photo. Please try again."
        }
    }
}

#Preview {
    GeometryReader { geometry in
        ProfileView(topInset: geometry.safeAreaInsets.top)
            .ignoresSafeArea(.container, edges: .top)
    }
    .environment(TabBarController())
}
