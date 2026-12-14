import UIKit

extension TabBarNativeView {
    // MARK: - Tab Items

    func configureStack(
        _ stack: UIStackView,
        selected: Bool
    ) {
        stack.axis = .horizontal
        stack.distribution = .fillEqually
        stack.spacing = 0
        stack.isUserInteractionEnabled = false

        for tab in tabs {
            let icon = UIImageView(
                image: UIImage(systemName: tab.icon)?
                    .withRenderingMode(.alwaysTemplate)
            )

            icon.preferredSymbolConfiguration =
                UIImage.SymbolConfiguration(
                    pointSize: 24,
                    weight: .regular
                )

            icon.contentMode = .scaleAspectFit

            icon.tintColor = selected
                ? .systemBlue
                : .label

            let title = UILabel()

            title.text = tab.title
            title.textAlignment = .center

            title.font = .systemFont(
                ofSize: 10,
                weight: selected ? .semibold : .medium
            )

            title.textColor = selected
                ? .systemBlue
                : .label

            let item = UIStackView(
                arrangedSubviews: [icon, title]
            )

            item.axis = .vertical
            item.alignment = .center
            item.spacing = 4

            icon.widthAnchor.constraint(
                equalToConstant: 28
            ).isActive = true

            icon.heightAnchor.constraint(
                equalToConstant: 28
            ).isActive = true

            title.heightAnchor.constraint(
                equalToConstant: 12
            ).isActive = true

            let container = UIView()

            container.addSubview(item)

            item.translatesAutoresizingMaskIntoConstraints = false

            NSLayoutConstraint.activate([
                item.centerXAnchor.constraint(
                    equalTo: container.centerXAnchor
                ),
                item.centerYAnchor.constraint(
                    equalTo: container.centerYAnchor
                )
            ])

            stack.addArrangedSubview(container)
        }
    }

}
