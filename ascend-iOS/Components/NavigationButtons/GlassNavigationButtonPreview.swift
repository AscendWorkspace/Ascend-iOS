import SwiftUI

#if DEBUG
private struct GlassNavigationButtonPreview: View {
    @State private var lastAction = "None"
    @State private var buttonsEnabled = true
    @State private var capsuleSpacing: CGFloat = 12
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Navigation Buttons")
                    .font(.largeTitle.bold())

                VStack(alignment: .leading, spacing: 16) {
                    Text("Separate capsules")
                        .font(.headline)
                    HStack(spacing: 12) {
                        GlassNavigationButton(systemImage: "chevron.left", accessibilityLabel: "Back") {
                            lastAction = "Back"
                        }
                        GlassNavigationButton(systemImage: "xmark", accessibilityLabel: "Close") {
                            lastAction = "Close"
                        }
                        GlassNavigationButton(systemImage: "plus", accessibilityLabel: "Add") {
                            lastAction = "Add"
                        }
                        GlassNavigationButton(systemImage: "ellipsis", accessibilityLabel: "More") {
                            lastAction = "More"
                        }
                    }

                    Text("Merging capsules")
                        .font(.headline)
                    GlassNavigationButtonCapsules(capsules: [
                        .init(id: "add", items: [
                            .init(id: "add", systemImage: "plus", accessibilityLabel: "Add") {
                                lastAction = "Merge: Add"
                            }
                        ]),
                        .init(id: "actions", items: [
                            .init(id: "search", systemImage: "magnifyingglass", accessibilityLabel: "Search") {
                                lastAction = "Merge: Search"
                            },
                            .init(id: "more", systemImage: "ellipsis", accessibilityLabel: "More") {
                                lastAction = "Merge: More"
                            }
                        ])
                    ], spacing: capsuleSpacing)
                    Slider(value: $capsuleSpacing, in: 0...28)
                        .accessibilityLabel("Capsule spacing")
                    Button(capsuleSpacing < 6 ? "Separate capsules" : "Merge capsules") {
                        withAnimation(reduceMotion ? nil : .spring(duration: 0.4, bounce: 0)) {
                            capsuleSpacing = capsuleSpacing < 6 ? 12 : 0
                        }
                    }

                    Text("Shared capsule")
                        .font(.headline)
                    GlassNavigationButtonGroup(items: [
                        .init(id: "search", systemImage: "magnifyingglass", accessibilityLabel: "Search") {
                            lastAction = "Search"
                        },
                        .init(id: "add", systemImage: "plus", accessibilityLabel: "Add") {
                            lastAction = "Add in group"
                        },
                        .init(id: "more", systemImage: "ellipsis", accessibilityLabel: "More", isEnabled: false) {
                            lastAction = "More in group"
                        }
                    ])

                    Text("Text and accent")
                        .font(.headline)
                    HStack(spacing: 12) {
                        GlassNavigationButton("Edit") { lastAction = "Edit" }
                        GlassNavigationButton("Done", bold: true, tint: .accent) { lastAction = "Done" }
                        GlassNavigationButton(systemImage: "checkmark", accessibilityLabel: "Confirm", tint: .accent) {
                            lastAction = "Confirm"
                        }
                    }

                    Text("Clear material")
                        .font(.headline)
                    HStack(spacing: 12) {
                        GlassNavigationButton(systemImage: "chevron.left", accessibilityLabel: "Back", clear: true) {
                            lastAction = "Clear back"
                        }
                        GlassNavigationButton("Close", clear: true) { lastAction = "Clear close" }
                    }
                }
                .disabled(!buttonsEnabled)

                Toggle("Buttons enabled", isOn: $buttonsEnabled)
                Text("Last action: \(lastAction)")
                    .font(.footnote.monospaced())
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background {
            LinearGradient(colors: [.blue.opacity(0.35), .orange.opacity(0.25), .purple.opacity(0.3)], startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
        }
    }
}

#Preview("Light") {
    GlassNavigationButtonPreview()
        .preferredColorScheme(.light)
}

#Preview("Dark") {
    GlassNavigationButtonPreview()
        .preferredColorScheme(.dark)
}
#endif
