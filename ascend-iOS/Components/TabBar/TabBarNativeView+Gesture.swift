import UIKit
import QuartzCore

extension TabBarNativeView {
    // MARK: - Gesture

    func configureGesture() {
        let gesture = UILongPressGestureRecognizer(
            target: self,
            action: #selector(handleSelection(_:))
        )

        gesture.minimumPressDuration = 0
        gesture.allowableMovement = .greatestFiniteMagnitude

        gesture.numberOfTouchesRequired = 1

        gesture.cancelsTouchesInView = false
        gesture.delaysTouchesBegan = false
        gesture.delaysTouchesEnded = false

        addGestureRecognizer(gesture)
    }

    @objc private func handleSelection(
        _ gesture: UILongPressGestureRecognizer
    ) {
        let x = gesture.location(in: self).x

        switch gesture.state {

        case .began:
            gestureGeneration += 1

            isTracking = true

            initialTouchX = x
            lastTouchX = x

            let index = indexForPosition(x)

            initialLensCenter = centerForIndex(index)

            liftTimestamp = CACurrentMediaTime()

            setLifted(true)

            moveLens(
                to: initialLensCenter,
                duration: movementDuration,
                flexEnabled: true
            )

        case .changed:
            lastTouchX = x

            let translation =
                x - initialTouchX

            let target =
                initialLensCenter + translation

            moveLens(
                to: target,
                duration: 0.08,
                flexEnabled: true
            )

        case .ended:
            selectedIndex = indexForPosition(lastTouchX)

            finishGesture()

            onSelection?(tabs[selectedIndex])

        case .cancelled, .failed:
            finishGesture()

        default:
            break
        }
    }

    private func finishGesture() {
        guard isTracking else {
            return
        }

        isTracking = false

        let generation = gestureGeneration

        let target = centerForIndex(selectedIndex)

        moveLens(
            to: target,
            duration: movementDuration,
            flexEnabled: true
        )

        if reduceMotion {
            setLifted(false)
            return
        }

        let elapsed =
            CACurrentMediaTime() - liftTimestamp

        let remaining = max(
            0,
            minimumLiftDuration - elapsed
        )

        DispatchQueue.main.asyncAfter(
            deadline: .now() + remaining
        ) { [weak self] in
            guard
                let self,
                self.gestureGeneration == generation,
                !self.isTracking
            else {
                return
            }

            self.setLifted(false)
        }
    }

}
