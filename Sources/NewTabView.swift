import AppKit

/// The start page: big calm canvas and one search pill. No network requests, no
/// web view — it renders with the window. Search engine lives in Settings.
final class NewTabView: NSView, NSTextFieldDelegate {

    var onSearch: ((String, Bool) -> Void)?
    /// A row from the autofill list: (url, openInNewTab).
    var onOpen: ((URL, Bool) -> Void)?

    let searchField = FlatTextField()

    private let suggestions = SuggestionPanel()
    /// True once the user has stepped through the list, so Enter honours the
    /// highlighted row instead of the raw text.
    private var didMoveSelection = false

    private let wallpaper = WallpaperView()
    private let glow = GlowView()
    private let mark = MarkView(size: 52)
    private let titleLabel = NSTextField(labelWithString: "Sophos")
    private let tagline = NSTextField(labelWithString: "Nothing between you and the page")
    private let card = CardView(radius: 27)
    private let magnifier = NSImageView()
    private var cardWidth: NSLayoutConstraint?

    private var appearanceObserver: NSObjectProtocol?

    init() {
        super.init(frame: .zero)
        build()
        setEngine(SearchEngineStore.shared.selected)
        appearanceObserver = NotificationCenter.default.addObserver(
            forName: AppearanceSettings.didChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.wallpaper.apply()
        }
    }

    deinit {
        if let appearanceObserver { NotificationCenter.default.removeObserver(appearanceObserver) }
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        guard let cardWidth else { return }
        let target = min(560, max(240, bounds.width - 64))
        if abs(cardWidth.constant - target) > 0.5 { cardWidth.constant = target }
    }

    // MARK: - Build

    private func build() {
        // Behind everything: the canvas, a gradient, or the user's photo.
        wallpaper.pin(to: self)

        glow.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glow)
        NSLayoutConstraint.activate([
            glow.leadingAnchor.constraint(equalTo: leadingAnchor),
            glow.trailingAnchor.constraint(equalTo: trailingAnchor),
            glow.topAnchor.constraint(equalTo: topAnchor),
            glow.heightAnchor.constraint(equalToConstant: 380),
        ])

        titleLabel.font = Theme.rounded(34, .semibold)
        titleLabel.textColor = Theme.text
        tagline.font = Theme.font(13, .regular)
        tagline.textColor = Theme.subtext

        let content = NSStackView()
        content.orientation = .vertical
        content.alignment = .centerX
        content.spacing = 0
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)

        NSLayoutConstraint.activate([
            content.centerXAnchor.constraint(equalTo: centerXAnchor),
            content.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -18),
            content.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 28),
            content.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -28),
        ])

        content.addArrangedSubview(mark)
        content.setCustomSpacing(16, after: mark)
        content.addArrangedSubview(titleLabel)
        content.setCustomSpacing(6, after: titleLabel)
        content.addArrangedSubview(tagline)
        content.setCustomSpacing(26, after: tagline)

        buildCard()
        content.addArrangedSubview(card)

        // Autofill: history matches plus the search itself, hanging under the pill.
        suggestions.translatesAutoresizingMaskIntoConstraints = false
        addSubview(suggestions)
        NSLayoutConstraint.activate([
            suggestions.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            suggestions.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            suggestions.topAnchor.constraint(equalTo: card.bottomAnchor, constant: 8),
        ])
        suggestions.onPick = { [weak self] item in
            guard let self, let url = item.url else { return }
            self.clearSuggestions()
            self.searchField.stringValue = ""
            self.onOpen?(url, false)
        }
    }

    private func buildCard() {
        card.wantsLayer = true
        let shadow = NSShadow()
        shadow.shadowColor = Theme.shadow
        shadow.shadowBlurRadius = 16
        shadow.shadowOffset = NSSize(width: 0, height: -3)
        card.shadow = shadow

        card.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            card.heightAnchor.constraint(equalToConstant: 54),
        ])
        // Width is driven from layout() so no constraint ever references a
        // zero-width ancestor while the view is still being built.
        let wide = card.widthAnchor.constraint(equalToConstant: 560)
        wide.priority = .defaultHigh
        wide.isActive = true
        cardWidth = wide

        magnifier.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 16, weight: .medium))
        magnifier.contentTintColor = Theme.placeholder
        magnifier.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(magnifier)

        searchField.isBordered = false
        searchField.drawsBackground = false
        searchField.focusRingType = .none
        searchField.font = Theme.font(16, .regular)
        searchField.textColor = Theme.text
        searchField.usesSingleLineMode = true
        searchField.cell?.isScrollable = true
        searchField.lineBreakMode = .byTruncatingTail
        searchField.delegate = self
        searchField.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(searchField)

        NSLayoutConstraint.activate([
            magnifier.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 22),
            magnifier.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            magnifier.widthAnchor.constraint(equalToConstant: 18),
            magnifier.heightAnchor.constraint(equalToConstant: 18),
            searchField.leadingAnchor.constraint(equalTo: magnifier.trailingAnchor, constant: 12),
            searchField.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -22),
            searchField.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            searchField.heightAnchor.constraint(equalToConstant: 24),
        ])
    }

    // MARK: - Engine

    func setEngine(_ engine: SearchEngine) {
        searchField.placeholderAttributedString = NSAttributedString(
            string: "Search with \(engine.name)",
            attributes: [.foregroundColor: Theme.placeholder,
                         .font: Theme.font(16, .regular)])
        clearSuggestions()
    }

    private func clearSuggestions() {
        didMoveSelection = false
        if !suggestions.items.isEmpty { suggestions.setItems([]) }
    }

    override func viewDidHide() {
        super.viewDidHide()
        clearSuggestions()
    }

    func focus() {
        window?.makeFirstResponder(searchField)
    }

    // MARK: - Delegate

    func controlTextDidChange(_ obj: Notification) {
        guard (obj.object as? NSTextField) === searchField else { return }
        didMoveSelection = false
        let text = searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            clearSuggestions()
            return
        }
        suggestions.setItems(HistoryStore.shared.suggestions(for: text,
                                                            engine: SearchEngineStore.shared.selected))
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard (obj.object as? NSTextField) === searchField else { return }
        clearSuggestions()
    }

    func control(_ control: NSControl,
                 textView: NSTextView,
                 doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == NSSelectorFromString("insertNewline:") {
            let wantsNewTab = NSEvent.modifierFlags.contains(.command)
                || NSEvent.modifierFlags.contains(.shift)
            if didMoveSelection, let url = suggestions.currentItem?.url {
                clearSuggestions()
                searchField.stringValue = ""
                onOpen?(url, wantsNewTab)
                return true
            }
            submit(openInNewTab: wantsNewTab)
            return true
        }
        if commandSelector == NSSelectorFromString("moveDown:") {
            guard !suggestions.items.isEmpty else { return false }
            suggestions.moveSelection(by: 1)
            didMoveSelection = true
            return true
        }
        if commandSelector == NSSelectorFromString("moveUp:") {
            guard !suggestions.items.isEmpty else { return false }
            suggestions.moveSelection(by: -1)
            didMoveSelection = true
            return true
        }
        if commandSelector == NSSelectorFromString("cancelOperation:") {
            guard !suggestions.items.isEmpty else { return false }
            clearSuggestions()
            return true
        }
        return false
    }

    private func submit(openInNewTab: Bool) {
        let text = searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        clearSuggestions()
        onSearch?(text, openInNewTab)
    }
}
