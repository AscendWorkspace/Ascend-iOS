import SwiftUI
import Observation

/// Owns interactive page transitions independently of the tab bar rendering.
@MainActor
@Observable
final class TabSwipeController {

    private var swipeOrigin: TabItem?
    // Retain the last participating neighbor during the settle (even on cancel).
    private var swipeNeighbor: TabItem?
    private var swipeOffset: CGFloat = 0
    private(set) var isSettling = false
    private(set) var swipeGeneration = 0
    private var swipeStartOffset: CGFloat = 0
    let swipePresentation = TabSwipePresentation()

    // MARK: - Interactive tab swipe

    private func index(of tab: TabItem) -> Int {
        TabItem.allCases.firstIndex(of: tab) ?? 0
    }

    /// Keep a page's native navigation chrome alive only while it can be seen.
    /// A cancelled settle still draws the neighbor until resetSwipe completes.
    func isPageParticipating(_ tab: TabItem, selectedTab: TabItem) -> Bool {
        tab == selectedTab || tab == swipeOrigin || tab == swipeNeighbor
    }

    func pageBaseOffset(_ tab: TabItem, width: CGFloat) -> CGFloat {
        CGFloat(index(of: tab)) * width
    }

    func pageTranslation(width: CGFloat, selectedTab: TabItem) -> CGFloat {
        let origin = swipeOrigin ?? selectedTab
        return -CGFloat(index(of: origin)) * width + swipeOffset
    }

    func canBeginSwipe(
        _ direction: CGFloat,
        horizontalSizeClass: UserInterfaceSizeClass?,
        controller: TabBarController
    ) -> Bool {
        guard horizontalSizeClass == .compact,
              controller.isTabSwipeEnabled,
              swipeOrigin == nil || isSettling else { return false }

        let current = index(of: controller.selectedTab)
        return direction > 0
            ? current > 0
            : direction < 0 && current < TabItem.allCases.count - 1
    }

    func handleSwipe(
        _ event: TabSwipeGesture.Event,
        width: CGFloat,
        controller: TabBarController,
        reduceMotion: Bool
    ) {
        guard width > 0 else { return }

        switch event {
        case let .began(translation):
            guard controller.isTabSwipeEnabled,
                  swipeOrigin == nil || isSettling else { return }

            // Rebase an interrupted settle onto the committed tab, using
            // the last interpolated page position instead of the model target.
            let currentTranslation = isSettling
                ? swipePresentation.sample(generation: swipeGeneration)
                    ?? pageTranslation(width: width, selectedTab: controller.selectedTab)
                : pageTranslation(width: width, selectedTab: controller.selectedTab)
            let origin = controller.selectedTab
            let startOffset = currentTranslation + CGFloat(index(of: origin)) * width

            swipePresentation.invalidate()
            swipeGeneration &+= 1
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                swipeOrigin = origin
                swipeStartOffset = startOffset
                isSettling = false
                updateSwipe(translation, width: width)
            }

        case let .changed(translation):
            updateSwipe(translation, width: width)

        case let .ended(translation, velocity):
            updateSwipe(translation, width: width)
            finishSwipe(
                velocity: velocity,
                cancelled: false,
                width: width,
                controller: controller,
                reduceMotion: reduceMotion
            )

        case .cancelled:
            finishSwipe(
                velocity: 0,
                cancelled: true,
                width: width,
                controller: controller,
                reduceMotion: reduceMotion
            )
        }
    }

    private func updateSwipe(_ translation: CGFloat, width: CGFloat) {
        guard let origin = swipeOrigin, !isSettling else { return }

        let current = index(of: origin)
        let lower = current < TabItem.allCases.count - 1 ? -width : 0
        let upper = current > 0 ? width : 0
        swipeOffset = min(upper, max(lower, swipeStartOffset + translation))
        let neighborIndex = current + (swipeOffset > 0 ? -1 : 1)
        let tabs = TabItem.allCases
        swipeNeighbor = swipeOffset != 0 && tabs.indices.contains(neighborIndex)
            ? tabs[neighborIndex] : nil
    }

    private func finishSwipe(
        velocity: CGFloat,
        cancelled: Bool,
        width: CGFloat,
        controller: TabBarController,
        reduceMotion: Bool
    ) {
        guard let origin = swipeOrigin, !isSettling else { return }

        let offset = swipeOffset
        let direction = offset > 0 ? -1 : 1
        let destinationIndex = index(of: origin) + direction
        let tabs = TabItem.allCases

        // Match Telegram's release rule: use velocity when moving,
        // otherwise settle to the nearest page.
        let commits = !cancelled && abs(offset) > 0.5
            && tabs.indices.contains(destinationIndex)
            && (abs(velocity) > 10
                ? (velocity > 0) == (offset > 0)
                : abs(offset) > width / 2)

        let target = commits ? -CGFloat(direction) * width : 0
        let generation = swipeGeneration
        isSettling = true

        if commits {
            controller.select(tabs[destinationIndex])
        }

        if reduceMotion || abs(target - offset) < 0.5 {
            resetSwipe()
            return
        }

        swipePresentation.begin(
            generation: generation,
            position: pageTranslation(width: width, selectedTab: controller.selectedTab)
        )
        withAnimation(.spring(duration: 0.4, bounce: 0), completionCriteria: .removed) {
            self.swipeOffset = target
        } completion: {
            guard self.swipeGeneration == generation else { return }
            self.resetSwipe()
        }
    }

    func resetSwipe() {
        guard swipeOrigin != nil || isSettling else { return }

        swipePresentation.invalidate()
        swipeGeneration &+= 1
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            swipeOrigin = nil
            swipeNeighbor = nil
            swipeOffset = 0
            swipeStartOffset = 0
            isSettling = false
        }
    }
}
