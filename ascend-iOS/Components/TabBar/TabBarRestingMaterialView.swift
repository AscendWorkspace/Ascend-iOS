import UIKit
import QuartzCore

// MARK: - Resting Selection Material

final class TabBarRestingMaterialView: UIVisualEffectView {

    private var appliedDarkMode: Bool?
    private weak var appliedBackdrop: CALayer?

    private let backdropGroupName =
        "TabBarRestingMaterial-\(UUID().uuidString)"

    static let fallbackColor = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor.black.withAlphaComponent(0.20)
            : UIColor.black.withAlphaComponent(0.12)
    }

    init() {
        super.init(effect: UIBlurEffect(style: .light))

        clipsToBounds = true
        isUserInteractionEnabled = false

        hideSystemTint()

        registerForTraitChanges(
            [UITraitUserInterfaceStyle.self]
        ) { (view: TabBarRestingMaterialView, _: UITraitCollection) in
            view.appliedDarkMode = nil
            view.setNeedsLayout()
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()

        appliedDarkMode = nil
        appliedBackdrop = nil

        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        updateMaterial()
    }

    // MARK: - Color Matrix

    private static func colorMatrix(
        isDark: Bool
    ) -> [Float32] {
        if isDark {
            return [
                 1.1298, -0.2361, -0.0237, 0, -0.07,
                -0.0701,  0.9640, -0.0238, 0, -0.07,
                -0.0702, -0.2360,  1.1762, 0, -0.07,
                 0,       0,       0,      1,  0
            ]
        } else {
            return [
                 1.1851, -0.0502, -0.0050, 0, -0.20,
                -0.0149,  1.1499, -0.0051, 0, -0.20,
                -0.0149, -0.0500,  1.1949, 0, -0.20,
                 0,       0,       0,      1,  0
            ]
        }
    }

    // MARK: - Backdrop

    private func hideSystemTint() {
        for subview in subviews {
            guard subview !== contentView else {
                continue
            }

            let className = NSStringFromClass(
                type(of: subview)
            )

            if className.contains("VisualEffectSubview") {
                subview.isHidden = true
            }
        }
    }

    private func updateMaterial() {
        let isDark =
            traitCollection.userInterfaceStyle == .dark

        hideSystemTint()

        guard
            let backdrop = layer.sublayers?.first,
            backdrop.filters != nil
        else {
            contentView.backgroundColor =
                Self.fallbackColor

            return
        }

        if appliedDarkMode == isDark,
           appliedBackdrop === backdrop {
            return
        }

        guard
            let blurFilter = makeFilter("gaussianBlur"),
            let colorFilter = makeFilter("colorMatrix")
        else {
            contentView.backgroundColor =
                Self.fallbackColor

            return
        }

        let matrix = Self.colorMatrix(isDark: isDark)

        let matrixValue = matrix.withUnsafeBytes { bytes in
            NSValue(
                bytes: bytes.baseAddress!,
                objCType: "{CAColorMatrix=ffffffffffffffffffff}"
            )
        }

        blurFilter.setValue(
            NSNumber(value: 2.0),
            forKey: "inputRadius"
        )

        blurFilter.setValue(
            NSNumber(value: true),
            forKey: "inputNormalizeEdges"
        )

        colorFilter.setValue(
            matrixValue,
            forKey: "inputColorMatrix"
        )

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        backdrop.backgroundColor = nil
        backdrop.isOpaque = false

        backdrop.filters = [
            blurFilter,
            colorFilter
        ]

        if backdrop.responds(
            to: NSSelectorFromString("setScale:")
        ) {
            backdrop.setValue(
                NSNumber(value: 0.25),
                forKey: "scale"
            )
        }

        if backdrop.responds(
            to: NSSelectorFromString("setGroupName:")
        ) {
            backdrop.setValue(
                backdropGroupName,
                forKey: "groupName"
            )
        }

        contentView.backgroundColor = nil

        CATransaction.commit()

        appliedDarkMode = isDark
        appliedBackdrop = backdrop
    }

    private func makeFilter(
        _ name: String
    ) -> NSObject? {
        guard let filterClass = NSClassFromString("CAFilter")
                as AnyObject as? NSObjectProtocol
        else {
            return nil
        }

        let selector = NSSelectorFromString(
            "filterWithType:"
        )

        guard filterClass.responds(to: selector) else {
            return nil
        }

        return filterClass.perform(
            selector,
            with: name
        )?.takeUnretainedValue() as? NSObject
    }
}
