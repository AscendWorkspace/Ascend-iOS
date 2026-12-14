import SwiftUI

struct ProfileNicknameEditor: View {
    @Binding var nickname: String
    @FocusState.Binding var isFocused: Bool
    let isEditing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                TextField("Nickname", text: $nickname)
                    .font(.system(size: 17))
                    .textContentType(.nickname)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .focused($isFocused)
                    .onSubmit { isFocused = false }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)

                Button {
                    nickname = ""
                    isFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 17, weight: .regular))
                        .foregroundStyle(Color(uiColor: .tertiaryLabel))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear nickname")
                .opacity(isFocused && !nickname.isEmpty ? 1 : 0)
                .allowsHitTesting(isFocused && !nickname.isEmpty)
                .accessibilityHidden(!isFocused || nickname.isEmpty)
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
                if isEditing { isFocused = true }
            })

            Text("Enter your name and add an optional profile photo")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
        }
    }
}
