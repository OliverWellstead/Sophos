import AppKit
import UniformTypeIdentifiers
import WebKit

/// Every preference lives here: ⌘, or Sophos → Settings…
final class SettingsWindowController: NSWindowController {

    private var sectionsStack: NSStackView!
    private var scrollView: NSScrollView?
    private var sidebarSwitch: NSSwitch?
    private var historySubtitle: NSTextField?
    private var dataSubtitle: NSTextField?

    // MARK: - Init

    init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 640),
                              styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        super.init(window: window)

        window.title = "Settings"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = Theme.canvas
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.center()

        build()
        rebuildSections()

        NotificationCenter.default.addObserver(self,
                                               selector: #selector(enginesChanged(_:)),
                                               name: SearchEngineStore.didChange,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(sidebarChanged(_:)),
                                               name: BrowserWindowController.sidebarVisibilityChanged,
                                               object: nil)
    }

    required init?(coder: NSCoder) { nil }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - Chrome

    private func build() {
        guard let content = window?.contentView else { return }

        let canvas = FillView()
        canvas.fill = Theme.canvas
        canvas.radius = 0
        canvas.borderWidth = 0
        canvas.pin(to: content)

        let header = NSTextField(labelWithString: "Settings")
        header.font = Theme.rounded(21, .semibold)
        header.textColor = Theme.text
        header.translatesAutoresizingMaskIntoConstraints = false
        canvas.addSubview(header)

        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.translatesAutoresizingMaskIntoConstraints = false
        canvas.addSubview(scroll)
        scrollView = scroll

        let document = FlippedView()
        document.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = document

        sectionsStack = NSStackView()
        sectionsStack.orientation = .vertical
        sectionsStack.alignment = .leading
        sectionsStack.spacing = 24
        sectionsStack.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(sectionsStack)

        NSLayoutConstraint.activate([
            header.leadingAnchor.constraint(equalTo: canvas.leadingAnchor, constant: 24),
            header.topAnchor.constraint(equalTo: canvas.topAnchor, constant: 42),

            scroll.leadingAnchor.constraint(equalTo: canvas.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: canvas.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 18),
            scroll.bottomAnchor.constraint(equalTo: canvas.bottomAnchor),

            document.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            document.trailingAnchor.constraint(equalTo: scroll.contentView.trailingAnchor),
            document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),

            sectionsStack.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: 24),
            sectionsStack.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -24),
            sectionsStack.topAnchor.constraint(equalTo: document.topAnchor),
            sectionsStack.bottomAnchor.constraint(equalTo: document.bottomAnchor, constant: -24),
        ])
    }

    // MARK: - Sections

    private func rebuildSections() {
        sectionsStack.arrangedSubviews.forEach {
            sectionsStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        sidebarSwitch = nil
        historySubtitle = nil
        dataSubtitle = nil

        addSection("APPEARANCE", rows: appearanceRows())
        addSection("SEARCH", rows: searchRows())
        addSection("GENERAL", rows: generalRows())
        addSection("PRIVACY", rows: privacyRows())

        // Always open at the top of the list.
        DispatchQueue.main.async { [weak self] in
            guard let scroll = self?.scrollView else { return }
            scroll.contentView.scroll(to: .zero)
            scroll.reflectScrolledClipView(scroll.contentView)
        }
    }

    private func addSection(_ title: String, rows: [NSView]) {
        let section = NSStackView()
        section.orientation = .vertical
        section.alignment = .leading
        section.spacing = 8
        section.translatesAutoresizingMaskIntoConstraints = false

        let caption = NSTextField(labelWithAttributedString: NSAttributedString(
            string: title,
            attributes: [.font: Theme.font(9.5, .semibold),
                         .foregroundColor: Theme.placeholder,
                         .kern: 0.9]))
        section.addArrangedSubview(caption)

        let card = FillView()
        card.fill = Theme.field
        card.border = Theme.fieldBorder
        card.radius = 12
        card.borderWidth = 1
        card.translatesAutoresizingMaskIntoConstraints = false
        section.addArrangedSubview(card)
        card.widthAnchor.constraint(equalTo: section.widthAnchor).isActive = true

        let column = NSStackView()
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 0
        column.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(column)

        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            column.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            column.topAnchor.constraint(equalTo: card.topAnchor, constant: 2),
            column.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -2),
        ])

        for (index, row) in rows.enumerated() {
            if index > 0 {
                let separator = makeSeparator()
                column.addArrangedSubview(separator)
                NSLayoutConstraint.activate([
                    separator.heightAnchor.constraint(equalToConstant: 1),
                    separator.widthAnchor.constraint(equalTo: column.widthAnchor),
                ])
            }
            row.translatesAutoresizingMaskIntoConstraints = false
            column.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        }

        sectionsStack.addArrangedSubview(section)
        section.widthAnchor.constraint(equalTo: sectionsStack.widthAnchor).isActive = true
    }

    private func makeSeparator() -> NSView {
        let holder = NSView()
        holder.translatesAutoresizingMaskIntoConstraints = false

        let line = FillView()
        line.fill = Theme.separator
        line.radius = 0
        line.borderWidth = 0
        line.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(line)

        NSLayoutConstraint.activate([
            line.leadingAnchor.constraint(equalTo: holder.leadingAnchor, constant: 14),
            line.trailingAnchor.constraint(equalTo: holder.trailingAnchor, constant: -14),
            line.centerYAnchor.constraint(equalTo: holder.centerYAnchor),
            line.heightAnchor.constraint(equalToConstant: 1),
        ])
        return holder
    }

    // MARK: - Rows

    private func appearanceRows() -> [NSView] {
        let popup = NSPopUpButton(frame: .zero, pullsDown: false)
        popup.addItems(withTitles: ["Automatic", "Aurora", "Deep", "Photo…", "Remove Photo"])
        popup.controlSize = .small
        popup.font = Theme.font(11.5, .medium)
        popup.target = self
        popup.action = #selector(wallpaperPicked(_:))
        switch AppearanceSettings.wallpaper {
        case .automatic: popup.selectItem(at: 0)
        case .aurora: popup.selectItem(at: 1)
        case .deep: popup.selectItem(at: 2)
        case .photo: popup.selectItem(at: 3)
        }
        popup.item(at: 4)?.isEnabled = AppearanceSettings.hasPhoto

        let wallpaperRow = makeRow(title: "Wallpaper",
                                   subtitle: AppearanceSettings.wallpaperSummary,
                                   control: popup)

        let glass = makeSwitch(isOn: AppearanceSettings.glassEnabled, action: #selector(glassToggled(_:)))
        glass.isEnabled = Glass.isSupported
        let glassRow = makeRow(title: "Liquid glass",
                               subtitle: Glass.isSupported
                                   ? "Frosted chrome for the sidebar, toolbar and address bar."
                                   : "Needs macOS 26 or later.",
                               control: glass)

        let compact = makeSwitch(isOn: SidebarResizer.storedWidth < SidebarResizer.compactThreshold,
                                 action: #selector(compactToggled(_:)))
        let compactRow = makeRow(title: "Compact sidebar",
                                 subtitle: "Icon-only rail. Drag the divider in to collapse it.",
                                 control: compact)

        return [wallpaperRow, glassRow, compactRow]
    }

    private func searchRows() -> [NSView] {
        let store = SearchEngineStore.shared
        var rows: [NSView] = []

        for engine in store.all {
            let removable = store.custom.contains { $0.id == engine.id }
            let row = EngineRowView(engine: engine,
                                    isSelected: engine.id == store.selectedID,
                                    removable: removable)
            row.onSelect = {
                SearchEngineStore.shared.select(engine)
            }
            row.onRemove = {
                SearchEngineStore.shared.removeCustom(id: engine.id)
            }
            rows.append(row)
        }

        rows.append(LinkRowView(title: "Add Search Engine…", symbol: "plus") { [weak self] in
            self?.addSearchEngine()
        })
        return rows
    }

    private func generalRows() -> [NSView] {
        let restore = makeSwitch(isOn: SessionStore.restoreEnabled, action: #selector(restoreToggled(_:)))
        let restoreRow = makeRow(title: "Restore tabs on launch",
                                 subtitle: "Reopen the tabs from your last session.",
                                 control: restore)

        let sidebar = makeSwitch(isOn: Self.sidebarVisible, action: #selector(sidebarToggled(_:)))
        sidebarSwitch = sidebar
        let sidebarRow = makeRow(title: "Show sidebar",
                                 subtitle: "Vertical tabs along the left edge.",
                                 control: sidebar)

        return [restoreRow, sidebarRow]
    }

    private func privacyRows() -> [NSView] {
        let historyLabel = NSTextField(labelWithString: "")
        historySubtitle = historyLabel
        updateHistorySubtitle()
        let historyRow = makeRow(title: "Browsing history",
                                 subtitle: nil,
                                 subtitleLabel: historyLabel,
                                 control: makeActionButton(title: "Clear", action: #selector(clearHistoryAction)))

        let dataLabel = NSTextField(labelWithString: "Cookies, caches and local storage.")
        dataSubtitle = dataLabel
        let dataRow = makeRow(title: "Website data",
                              subtitle: nil,
                              subtitleLabel: dataLabel,
                              control: makeActionButton(title: "Clear", action: #selector(clearDataAction)))

        return [historyRow, dataRow]
    }

    private func makeRow(title: String,
                         subtitle: String?,
                         subtitleLabel: NSTextField? = nil,
                         control: NSView) -> NSView {
        let row = NSView()

        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = Theme.font(12.5, .medium)
        titleLabel.textColor = Theme.text
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let sub = subtitleLabel ?? NSTextField(labelWithString: subtitle ?? "")
        sub.font = Theme.font(11, .regular)
        sub.textColor = Theme.subtext
        sub.lineBreakMode = .byTruncatingTail
        sub.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let labels = NSStackView(views: [titleLabel, sub])
        labels.orientation = .vertical
        labels.alignment = .leading
        labels.spacing = 2
        labels.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(labels)

        control.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(control)

        NSLayoutConstraint.activate([
            labels.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 14),
            labels.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            labels.trailingAnchor.constraint(lessThanOrEqualTo: control.leadingAnchor, constant: -12),
            control.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -14),
            control.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            row.heightAnchor.constraint(equalToConstant: 58),
        ])
        return row
    }

    private func makeSwitch(isOn: Bool, action: Selector) -> NSSwitch {
        let control = NSSwitch()
        control.controlSize = .small
        control.state = isOn ? .on : .off
        control.target = self
        control.action = action
        return control
    }

    private func makeActionButton(title: String, action: Selector) -> PillButton {
        let button = PillButton(label: title, radius: 8)
        button.fontSize = 11.5
        button.height = 26
        button.horizontalPadding = 12
        button.fill = Theme.chipFill
        button.hoverFill = Theme.tabHover
        button.border = Theme.chipBorder
        button.textColor = Theme.text
        button.target = self
        button.action = action
        return button
    }

    // MARK: - State

    private static var sidebarVisible: Bool {
        UserDefaults.standard.object(forKey: "sidebar.visible") as? Bool ?? true
    }

    private func updateHistorySubtitle() {
        let count = HistoryStore.shared.entries.count
        historySubtitle?.stringValue = count == 1
            ? "1 page feeds address bar suggestions."
            : "\(count) pages feed address bar suggestions."
    }

    @objc private func enginesChanged(_ note: Notification) {
        rebuildSections()
    }

    @objc private func sidebarChanged(_ note: Notification) {
        sidebarSwitch?.state = Self.sidebarVisible ? .on : .off
    }

    @objc private func restoreToggled(_ sender: NSSwitch) {
        SessionStore.restoreEnabled = sender.state == .on
    }

    @objc private func sidebarToggled(_ sender: NSSwitch) {
        UserDefaults.standard.set(sender.state == .on, forKey: "sidebar.visible")
        NotificationCenter.default.post(name: BrowserWindowController.sidebarVisibilityChanged, object: nil)
    }

    // MARK: - Appearance actions

    @objc private func wallpaperPicked(_ sender: NSPopUpButton) {
        switch sender.indexOfSelectedItem {
        case 0: AppearanceSettings.wallpaper = .automatic
        case 1: AppearanceSettings.wallpaper = .aurora
        case 2: AppearanceSettings.wallpaper = .deep
        case 3: chooseWallpaperPhoto()
        case 4: AppearanceSettings.removeWallpaperPhoto()
        default: break
        }
        rebuildSections()
    }

    private func chooseWallpaperPhoto() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.prompt = "Use Photo"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        AppearanceSettings.setWallpaperPhoto(from: url)
    }

    @objc private func glassToggled(_ sender: NSSwitch) {
        AppearanceSettings.glassEnabled = sender.state == .on
    }

    @objc private func compactToggled(_ sender: NSSwitch) {
        SidebarResizer.store(sender.state == .on ? SidebarResizer.compactWidth : SidebarResizer.defaultWidth)
        NotificationCenter.default.post(name: BrowserWindowController.sidebarWidthChanged, object: nil)
    }

    @objc private func clearHistoryAction() {
        HistoryStore.shared.clear()
        updateHistorySubtitle()
    }

    @objc private func clearDataAction() {
        dataSubtitle?.stringValue = "Clearing…"
        let store = WKWebsiteDataStore.default()
        store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
                         modifiedSince: .distantPast) { [weak self] in
            DispatchQueue.main.async {
                self?.dataSubtitle?.stringValue = "Cleared. New page loads start fresh."
            }
        }
    }

    @objc private func addSearchEngine() {
        let alert = NSAlert()
        alert.messageText = "Add Search Engine"
        alert.informativeText = "Use %s where the search terms should go."
        alert.addButton(withTitle: "Add")
        alert.addButton(withTitle: "Cancel")

        let accessory = NSView(frame: NSRect(x: 0, y: 0, width: 330, height: 58))
        let nameField = NSTextField(frame: NSRect(x: 0, y: 32, width: 330, height: 24))
        nameField.placeholderString = "Name — e.g. Mojeek"
        let urlField = NSTextField(frame: NSRect(x: 0, y: 0, width: 330, height: 24))
        urlField.placeholderString = "https://www.mojeek.com/search?q=%s"
        accessory.addSubview(nameField)
        accessory.addSubview(urlField)
        alert.accessoryView = accessory

        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = nameField.stringValue.trimmingCharacters(in: .whitespaces)
        let template = urlField.stringValue.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty,
              template.contains("%s"),
              let url = URL(string: template.replacingOccurrences(of: "%s", with: "test")),
              let host = url.host else { return }

        let engine = SearchEngine(id: "custom-\(UUID().uuidString)",
                                  name: name,
                                  template: template,
                                  host: host,
                                  brandColor: "5F6368")
        SearchEngineStore.shared.addCustom(engine)
        SearchEngineStore.shared.select(engine)
    }
}

// MARK: - Engine row

final class EngineRowView: NSView {

    var onSelect: (() -> Void)?
    var onRemove: (() -> Void)?

    private let engine: SearchEngine
    private let removable: Bool
    private let selected: Bool
    private let nameLabel = NSTextField(labelWithString: "")
    private let checkView = NSImageView()
    private let removeButton: NSButton?

    private var hovering = false
    private var tracking: NSTrackingArea?

    init(engine: SearchEngine, isSelected: Bool, removable: Bool) {
        self.engine = engine
        self.removable = removable
        self.selected = isSelected

        if removable {
            let button = NSButton(frame: .zero)
            button.isBordered = false
            button.imagePosition = .imageOnly
            button.image = NSImage(systemSymbolName: "minus.circle",
                                   accessibilityDescription: "Remove")?
                .withSymbolConfiguration(.init(pointSize: 11, weight: .regular))
            button.contentTintColor = Theme.placeholder
            button.setButtonType(.momentaryChange)
            button.focusRingType = .none
            removeButton = button
        } else {
            removeButton = nil
        }

        super.init(frame: .zero)

        nameLabel.stringValue = engine.name
        nameLabel.font = Theme.font(12.5, isSelected ? .semibold : .regular)
        nameLabel.textColor = isSelected ? Theme.accent : Theme.text
        nameLabel.lineBreakMode = .byTruncatingTail
        addSubview(nameLabel)

        checkView.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: "Selected")?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
        checkView.contentTintColor = Theme.accent
        checkView.isHidden = !isSelected
        addSubview(checkView)

        if let removeButton {
            removeButton.target = self
            removeButton.action = #selector(removeTapped)
            addSubview(removeButton)
        }

        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 40).isActive = true
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        let height = bounds.height
        let rightInset: CGFloat = removable ? 52 : 30
        nameLabel.frame = NSRect(x: 32,
                                 y: (height - 16) / 2,
                                 width: max(0, bounds.width - 32 - rightInset),
                                 height: 16)
        checkView.frame = NSRect(x: bounds.width - 26, y: (height - 12) / 2, width: 12, height: 12)
        removeButton?.frame = NSRect(x: bounds.width - 50, y: (height - 18) / 2, width: 18, height: 18)
    }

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
        onSelect?()
    }

    @objc private func removeTapped() {
        onRemove?()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        if selected || hovering {
            (selected ? Theme.accentSoft : Theme.tabHover).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 6, dy: 3), xRadius: 8, yRadius: 8).fill()
        }
        engine.color.setFill()
        NSBezierPath(ovalIn: NSRect(x: 16,
                                    y: (bounds.height - 8) / 2,
                                    width: 8, height: 8)).fill()
    }
}

// MARK: - Action row

final class LinkRowView: NSView {

    private let title: String
    private let symbol: String
    private let onTap: () -> Void

    private var hovering = false
    private var tracking: NSTrackingArea?

    init(title: String, symbol: String, onTap: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.onTap = onTap
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 40).isActive = true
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
        onTap()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        if hovering {
            Theme.tabHover.setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 6, dy: 3), xRadius: 8, yRadius: 8).fill()
        }
        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold)) {
            let tinted = image.tinted(Theme.accent)
            tinted.draw(in: NSRect(x: 16,
                                   y: (bounds.height - tinted.size.height) / 2,
                                   width: tinted.size.width,
                                   height: tinted.size.height))
        }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: Theme.font(12.5, .medium),
            .foregroundColor: Theme.accent,
        ]
        (title as NSString).draw(in: NSRect(x: 32, y: (bounds.height - 16) / 2, width: bounds.width - 44, height: 16),
                                 withAttributes: attributes)
    }
}
