import AppKit

/// One row in the address bar dropdown.
final class SuggestionRowView: NSView {

    let item: Suggestion
    var onPick: (() -> Void)?
    var isHighlighted = false { didSet { needsDisplay = true } }

    private var hovering = false
    private var tracking: NSTrackingArea?

    init(item: Suggestion) {
        self.item = item
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero,
                                  options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        hovering = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        hovering = false
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        onPick?()
    }

    override func draw(_ dirtyRect: NSRect) {
        if isHighlighted || hovering {
            (isHighlighted ? Theme.accentSoft : Theme.tabHover).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 4, dy: 1), xRadius: 7, yRadius: 7).fill()
        }

        let symbol: String
        switch item.kind {
        case .search: symbol = "magnifyingglass"
        case .url: symbol = "globe"
        case .history: symbol = "clock.arrow.circlepath"
        }
        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .medium)) {
            let tinted = image.tinted(Theme.subtext)
            tinted.draw(in: NSRect(x: 13,
                                   y: (bounds.height - tinted.size.height) / 2,
                                   width: tinted.size.width,
                                   height: tinted.size.height))
        }

        let titleAttributes: [NSAttributedString.Key: Any] = [
            .font: Theme.font(12.5, .medium),
            .foregroundColor: Theme.text,
        ]
        let titleWidth = min((item.title as NSString).size(withAttributes: titleAttributes).width,
                             bounds.width - 150)
        (item.title as NSString).draw(in: NSRect(x: 36, y: (bounds.height - 16) / 2,
                                                width: max(0, titleWidth), height: 16),
                                     withAttributes: titleAttributes)

        let subtitleAttributes: [NSAttributedString.Key: Any] = [
            .font: Theme.font(11.5, .regular),
            .foregroundColor: Theme.placeholder,
        ]
        let subtitleX = 36 + max(0, titleWidth) + 10
        let subtitleWidth = bounds.width - subtitleX - 12
        if subtitleWidth > 40 {
            (item.subtitle as NSString).draw(in: NSRect(x: subtitleX,
                                                       y: (bounds.height - 15) / 2,
                                                       width: subtitleWidth,
                                                       height: 15),
                                            withAttributes: subtitleAttributes)
        }
    }
}

/// Dropdown under the address bar. Purely native, no table view, so it appears
/// in the same frame the keystroke lands.
final class SuggestionPanel: CardView {

    var onPick: ((Suggestion) -> Void)?

    private let stack = NSStackView()
    private var rows: [SuggestionRowView] = []
    private var heightConstraint: NSLayoutConstraint!
    private(set) var items: [Suggestion] = []
    private var selectedIndex = 0

    init() {
        super.init(radius: 12, fill: Theme.field, border: Theme.fieldBorder)
        wantsLayer = true
        let shadow = NSShadow()
        shadow.shadowColor = Theme.shadow
        shadow.shadowBlurRadius = 14
        shadow.shadowOffset = NSSize(width: 0, height: -4)
        self.shadow = shadow

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
        ])

        heightConstraint = heightAnchor.constraint(equalToConstant: 0)
        heightConstraint.isActive = true
        isHidden = true
    }

    required init?(coder: NSCoder) { nil }

    var currentItem: Suggestion? {
        items.indices.contains(selectedIndex) ? items[selectedIndex] : nil
    }

    func setItems(_ newItems: [Suggestion]) {
        items = newItems
        selectedIndex = 0
        rebuild()
    }

    func moveSelection(by delta: Int) {
        guard !items.isEmpty else { return }
        selectedIndex = (selectedIndex + delta + items.count) % items.count
        for (index, row) in rows.enumerated() {
            row.isHighlighted = index == selectedIndex
        }
    }

    private func rebuild() {
        rows.forEach { $0.removeFromSuperview() }
        rows.removeAll()

        for item in items {
            let row = SuggestionRowView(item: item)
            row.translatesAutoresizingMaskIntoConstraints = false
            row.onPick = { [weak self, weak row] in
                guard let self, let row else { return }
                self.onPick?(row.item)
            }
            stack.addArrangedSubview(row)
            NSLayoutConstraint.activate([
                row.heightAnchor.constraint(equalToConstant: 34),
                row.widthAnchor.constraint(equalTo: stack.widthAnchor),
            ])
            rows.append(row)
        }

        heightConstraint.constant = CGFloat(items.count) * 34 + 8
        isHidden = items.isEmpty
        if let first = rows.first { first.isHighlighted = true }
    }
}
