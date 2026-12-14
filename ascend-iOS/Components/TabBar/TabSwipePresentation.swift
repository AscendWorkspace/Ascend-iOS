import Foundation
import SwiftUI

// Stores only the last interpolated value, not SwiftUI state. An obsolete
// animation cannot overwrite the sample of a newer settling generation.
nonisolated final class TabSwipePresentation: @unchecked Sendable {
    private let lock = NSLock()
    private var generation: Int?
    private var position: CGFloat = 0

    func begin(generation: Int, position: CGFloat) {
        lock.withLock {
            self.generation = generation
            self.position = position
        }
    }

    func record(generation: Int, position: CGFloat) {
        lock.withLock {
            guard self.generation == generation else { return }
            self.position = position
        }
    }

    func sample(generation: Int) -> CGFloat? {
        lock.withLock {
            self.generation == generation ? position : nil
        }
    }

    func invalidate() {
        lock.withLock {
            generation = nil
        }
    }
}

// Animate the entire page strip in one coordinate system. Recording the
// interpolated value here avoids publishing state from a layout pass.
nonisolated struct TabSwipeOffset: ViewModifier, Animatable {
    var x: CGFloat
    let generation: Int
    let presentation: TabSwipePresentation

    var animatableData: CGFloat {
        get { x }
        set {
            x = newValue
            presentation.record(generation: generation, position: newValue)
        }
    }

    @MainActor
    func body(content: Content) -> some View {
        content.offset(x: x)
    }
}
