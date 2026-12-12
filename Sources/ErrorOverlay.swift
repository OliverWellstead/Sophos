import AppKit

/// Shown over the content area when a navigation fails, instead of leaving the
/// user with an empty page.
final class ErrorOverlayView: NSView {

    var onRetry: (() -> Void)?

    private let icon = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "Can't open this page")
    private let detailLabel = NSTextField(labelWithString: "")
    private let retry = PillButton(label: "Try Again", radius: 13)

    init() {
        super.init(frame: .zero)
        build()
        isHidden = true
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    private func build() {
        translatesAutoresizingMaskIntoConstraints = false

        icon.image = NSImage(systemSymbolName: "exclamationmark.triangle",
                             accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 26, weight: .regular))
        icon.contentTintColor = Theme.placeholder
        icon.translatesAutoresizingMaskIntoConstraints = false

        titleLabel.font = Theme.font(15, .semibold)
        titleLabel.textColor = Theme.text

        detailLabel.font = Theme.font(11.5, .regular)
        detailLabel.textColor = Theme.subtext
        detailLabel.alignment = .center
        detailLabel.maximumNumberOfLines = 2
        detailLabel.lineBreakMode = .byWordWrapping

        retry.fontSize = 12
        retry.height = 30
        retry.horizontalPadding = 16
        retry.fill = Theme.chipFill
        retry.hoverFill = Theme.tabHover
        retry.border = Theme.chipBorder
        retry.textColor = Theme.text
        retry.centered = true
        retry.target = self
        retry.action = #selector(retryTapped)

        let stack = NSStackView(views: [icon, titleLabel, detailLabel, retry])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 8
        stack.setCustomSpacing(16, after: detailLabel)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -20),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 420),
            detailLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 400),
            retry.widthAnchor.constraint(greaterThanOrEqualToConstant: 110),
        ])
    }

    func show(message: String) {
        detailLabel.stringValue = message.isEmpty
            ? "Check your connection and try again."
            : message
        isHidden = false
    }

    func hide() {
        isHidden = true
    }

    @objc private func retryTapped() {
        onRetry?()
    }
}
