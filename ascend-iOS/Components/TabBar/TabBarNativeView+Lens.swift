import UIKit
import QuartzCore

extension TabBarNativeView {
    // MARK: - Lift

    func setLifted(_ lifted: Bool) {
        guard !lifted || !reduceMotion else { return }
        guard isLifted != lifted else {
            return
        }

        isLifted = lifted

        lensController.setLifted(
            lifted,
            animated: !reduceMotion
        )

        setLensSize(
            lifted: lifted,
            animated: !reduceMotion
        )

        let contentScale: CGFloat = lifted ? 1.15 : 1

        let updates = {
            self.restingBackground.alpha = lifted ? 0 : 1

            for container in self.selectedContent.arrangedSubviews {
                container.subviews.first?.transform = CGAffineTransform(
                    scaleX: contentScale,
                    y: contentScale
                )
            }
        }

        if reduceMotion {
            UIView.performWithoutAnimation(updates)
        } else {
            UIView.animate(
                withDuration: movementDuration,
                delay: 0,
                options: [
                    .allowUserInteraction,
                    .beginFromCurrentState,
                    .curveEaseInOut
                ],
                animations: updates
            )
        }
    }

    func setLensSize(
        lifted: Bool,
        animated: Bool
    ) {
        let size = lifted ? liftedSize : restingSize

        guard size.width > 0,
              size.height > 0
        else {
            return
        }

        let newBounds = CGRect(
            origin: .zero,
            size: size
        )

        let updates = {
            self.lens?.bounds = newBounds

            self.punchoutView.bounds = newBounds

            self.punchoutView.layer.cornerRadius =
                min(size.width, size.height) / 2

            self.lens?.layoutIfNeeded()

            self.fallbackSelection.bounds = newBounds

            self.fallbackSelection.layer.cornerRadius =
                min(size.width, size.height) / 2
        }

        if animated {
            UIView.animate(
                springDuration: liftDuration,
                bounce: 0,
                initialSpringVelocity: 0,
                delay: 0,
                options: [
                    .allowUserInteraction,
                    .beginFromCurrentState
                ],
                animations: updates
            )
        } else {
            UIView.performWithoutAnimation(updates)
        }
    }

    // MARK: - Lens Movement

    func moveLens(
        to x: CGFloat,
        duration: TimeInterval,
        flexEnabled: Bool
    ) {
        guard itemWidth > 0 else {
            return
        }

        let duration = reduceMotion ? 0 : duration
        let target = clampPosition(x)

        guard let lens else {
            moveFallback(
                to: target,
                duration: duration
            )
            return
        }

        let center = CGPoint(
            x: target,
            y: contentContainer.bounds.midY
        )

        motionController.move(
            lensLayer: lens.layer,
            punchoutLayer: punchoutView.layer,
            to: center,
            duration: duration,
            flexEnabled: flexEnabled,
            liftedWidth: liftedSize.width
        )
    }

    // MARK: - Fallback

    private func moveFallback(
        to x: CGFloat,
        duration: TimeInterval
    ) {
        let updates = {
            self.fallbackSelection.center = CGPoint(
                x: x,
                y: self.contentContainer.bounds.midY
            )

            self.updateFallbackColors()
        }

        if duration > 0 {
            UIView.animate(
                withDuration: duration,
                delay: 0,
                options: [
                    .beginFromCurrentState,
                    .allowUserInteraction,
                    .curveEaseInOut
                ],
                animations: updates
            )
        } else {
            UIView.performWithoutAnimation(updates)
        }
    }

    private func updateFallbackColors() {
        for (index, container) in normalContent
            .arrangedSubviews.enumerated() {

            let selected = index == selectedIndex

            guard let stack =
                container.subviews.first as? UIStackView
            else {
                continue
            }

            for view in stack.arrangedSubviews {
                if let icon = view as? UIImageView {
                    icon.tintColor =
                        selected ? .systemBlue : .label
                }

                if let title = view as? UILabel {
                    title.textColor =
                        selected ? .systemBlue : .label
                }
            }
        }
    }
}
