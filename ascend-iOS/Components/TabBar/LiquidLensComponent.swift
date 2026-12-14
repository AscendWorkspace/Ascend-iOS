import UIKit

final class LiquidLensComponent {

    let nativeView: UIView?

    private(set) var isLifted = false

    init() {
        nativeView = Self.createNativeLens()

        guard let nativeView else { return }

        nativeView.isUserInteractionEnabled = false
        nativeView.layer.zPosition = 10

        setInteger("setStyle:", value: 1)
        setInteger("setLiftedContentMode:", value: 1)
        setBoolean("setWarpsContentBelow:", value: true)

        disableNativeFlex()
    }

    // MARK: - Native Lens

    private static func createNativeLens() -> UIView? {
        guard
            let type = NSClassFromString("_UILiquidLensView")
                as AnyObject as? NSObjectProtocol,
            let allocated = type.perform(
                NSSelectorFromString("alloc")
            )?.takeUnretainedValue() as? NSObject,
            let view = allocated.perform(
                NSSelectorFromString("initWithRestingBackground:"),
                with: UIView()
            )?.takeRetainedValue() as? UIView
        else {
            return nil
        }

        return view
    }

    // MARK: - Configuration

    func configure(
        container: UIView,
        content: UIView,
        punchoutTarget: UIView
    ) {
        setObject(
            "setLiftedContainerView:",
            value: container
        )

        setObject(
            "setLiftedContentView:",
            value: content
        )

        setObject(
            "setOverridePunchoutView:",
            value: punchoutTarget
        )
    }

    private func disableNativeFlex() {
        guard
            let nativeView,
            nativeView.responds(
                to: NSSelectorFromString("flexInteraction")
            ),
            let interaction = nativeView.value(
                forKey: "flexInteraction"
            ) as? NSObject,
            interaction.responds(
                to: NSSelectorFromString("setPreferredFlexSources:")
            )
        else {
            return
        }

        interaction.setValue(
            NSNumber(value: 0),
            forKey: "preferredFlexSources"
        )
    }

    // MARK: - Material

    func setLifted(
        _ lifted: Bool,
        animated: Bool = true,
        completion: (() -> Void)? = nil
    ) {
        guard isLifted != lifted else {
            completion?()
            return
        }

        isLifted = lifted

        let selector = NSSelectorFromString(
            "setLifted:animated:alongsideAnimations:completion:"
        )

        guard
            let nativeView,
            nativeView.responds(to: selector),
            let method = nativeView.method(for: selector)
        else {
            completion?()
            return
        }

        typealias Callback = @convention(block) () -> Void

        typealias Function = @convention(c) (
            AnyObject,
            Selector,
            Bool,
            Bool,
            Callback?,
            Callback?
        ) -> Void

        let function = unsafeBitCast(
            method,
            to: Function.self
        )

        let callback: Callback = {
            completion?()
        }

        function(
            nativeView,
            selector,
            lifted,
            animated,
            nil,
            callback
        )
    }

    // MARK: - Runtime

    private func setObject(
        _ name: String,
        value: UIView
    ) {
        let selector = NSSelectorFromString(name)

        guard
            let nativeView,
            nativeView.responds(to: selector)
        else {
            return
        }

        _ = nativeView.perform(
            selector,
            with: value
        )
    }

    private func setInteger(
        _ name: String,
        value: Int32
    ) {
        let selector = NSSelectorFromString(name)

        guard
            let nativeView,
            nativeView.responds(to: selector),
            let method = nativeView.method(for: selector)
        else {
            return
        }

        typealias Function = @convention(c) (
            AnyObject,
            Selector,
            Int32
        ) -> Void

        unsafeBitCast(method, to: Function.self)(
            nativeView,
            selector,
            value
        )
    }

    private func setBoolean(
        _ name: String,
        value: Bool
    ) {
        let selector = NSSelectorFromString(name)

        guard
            let nativeView,
            nativeView.responds(to: selector),
            let method = nativeView.method(for: selector)
        else {
            return
        }

        typealias Function = @convention(c) (
            AnyObject,
            Selector,
            Bool
        ) -> Void

        unsafeBitCast(method, to: Function.self)(
            nativeView,
            selector,
            value
        )
    }
}
