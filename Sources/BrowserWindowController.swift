import AppKit
import WebKit

// MARK: - Tab row

protocol TabRowDelegate: AnyObject {
    func tabRowClicked(_ row: TabRowView)
    func tabRowCloseClicked(_ row: TabRowView)
}

/// A single vertical tab in the sidebar. Frame-laid-out on purpose: dozens of
/// these must lay out in well under a millisecond.
final class TabRowView: NSView {

    let tabID: UUID
    weak var delegate: TabRowDelegate?

    private let titleLabel = NSTextField(labelWithString: "")
    private let iconView = NSImageView()
    private let closeButton: NSButton = {
        let button = NSButton(frame: .zero)
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
        button.contentTintColor = Theme.subtext
        button.setButtonType(.momentaryChange)
        button.focusRingType = .none
        return button
    }()

    private var isSelected: Bool
    private var isHovered = false
    private var tracking: NSTrackingArea?
    private var currentURL: URL?

    /// Icon-rail mode: the title steps aside and only the favicon shows.
    var isCompact = false {
        didSet {
            guard isCompact != oldValue else { return }
            titleLabel.isHidden = isCompact
            refreshCloseButton()
            needsLayout = true
        }
    }

    init(tabID: UUID, isSelected: Bool) {
        self.tabID = tabID
        self.isSelected = isSelected
        super.init(frame: .zero)
        build()
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    private func build() {
        iconView.imageScaling = .scaleProportionallyDown
        iconView.image = Self.globe()
        iconView.contentTintColor = Theme.subtext
        addSubview(iconView)

        titleLabel.font = Theme.font(12, .medium)
        titleLabel.textColor = isSelected ? Theme.text : Theme.subtext
        titleLabel.maximumNumberOfLines = 1
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.cell?.truncatesLastVisibleLine = true
        titleLabel.isBordered = false
        titleLabel.drawsBackground = false
        addSubview(titleLabel)

        closeButton.target = self
        closeButton.action = #selector(closeTapped)
        closeButton.alphaValue = isSelected ? 1 : 0
        addSubview(closeButton)
    }

    private func refreshCloseButton() {
        // In the rail there is no room for a permanent close button, so it only
        // appears while the pointer is over the row.
        closeButton.alphaValue = (isHovered || (isSelected && !isCompact)) ? 1 : 0
    }

    private static func globe() -> NSImage? {
        NSImage(systemSymbolName: "globe", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .regular))
    }

    override func layout() {
        super.layout()
        let height = bounds.height
        if isCompact {
            iconView.frame = NSRect(x: (bounds.width - 20) / 2, y: (height - 20) / 2, width: 20, height: 20)
            closeButton.frame = NSRect(x: bounds.width - 21, y: (height - 20) / 2, width: 20, height: 20)
            return
        }
        iconView.frame = NSRect(x: 10, y: (height - 20) / 2, width: 20, height: 20)
        closeButton.frame = NSRect(x: bounds.width - 27, y: (height - 22) / 2, width: 22, height: 22)
        let textX: CGFloat = 37
        let textWidth = max(0, bounds.width - textX - 32)
        let textHeight = ceil(titleLabel.intrinsicContentSize.height)
        titleLabel.frame = NSRect(x: textX, y: (height - textHeight) / 2, width: textWidth, height: textHeight)
    }

    func update(title: String, url: URL?) {
        // Called for every row on each tab change, so it must not dirty the
        // layout when nothing actually moved.
        if titleLabel.stringValue != title {
            titleLabel.stringValue = title
            // Doubles as the hover name for the icon rail, where no title shows.
            toolTip = title.isEmpty ? nil : title
            needsLayout = true
        }
        if currentURL != url {
            currentURL = url
            iconView.image = Self.globe()
            iconView.contentTintColor = Theme.subtext
            FaviconLoader.shared.load(url: url) { [weak self] image in
                guard let self, let image else { return }
                self.iconView.image = image
                self.iconView.contentTintColor = nil
            }
        }
    }

    func setSelected(_ selected: Bool) {
        guard selected != isSelected else { return }
        isSelected = selected
        titleLabel.textColor = selected ? Theme.text : Theme.subtext
        refreshCloseButton()
        needsDisplay = true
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
        isHovered = true
        refreshCloseButton()
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        refreshCloseButton()
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        delegate?.tabRowClicked(self)
    }

    @objc private func closeTapped() {
        delegate?.tabRowCloseClicked(self)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0, dy: 1)
        let path = NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8)
        if isSelected {
            Theme.tabSelected.setFill()
            path.fill()
            Theme.separator.setStroke()
            path.lineWidth = 1
            path.stroke()
        } else if isHovered {
            Theme.tabHover.setFill()
            path.fill()
        }
    }
}

// MARK: - Helpers

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class TabsScrollView: NSScrollView {
    var onResize: (() -> Void)?
    override func layout() {
        super.layout()
        onResize?()
    }
}

// MARK: - Window controller

final class BrowserWindowController: NSWindowController, NSTextFieldDelegate, NSWindowDelegate {

    // MARK: State
    private(set) var tabs: [BrowserTab] = []
    private var selectedIndex = 0
    /// Built on the first page load, not at launch, so the start page appears
    /// without waiting for WebKit to initialise.
    private lazy var baseConfiguration = BrowserTab.makeConfiguration()

    var onClose: (() -> Void)?

    // Sidebar
    private let sidebar = NSView()
    private let tabScroll = TabsScrollView()
    private let tabHost = FlippedView()
    private var rowViews: [TabRowView] = []
    /// Rows survive tab changes. Building one costs ~0.4 ms, and every insert
    /// used to throw all of them away and build the whole list again.
    private var rowsByID: [UUID: TabRowView] = [:]
    private let brandMark = MarkView(size: 24)
    private let brandLabel = NSTextField(labelWithString: "Sophos")
    private let addTabButton = ToolbarButton.make(symbol: "plus", size: 13)
    private let sidebarResizer = SidebarResizer()
    private var sidebarWidth: CGFloat = SidebarResizer.storedWidth
    private var compactApplied = false
    private var addButtonExpanded: NSLayoutConstraint!
    private var addButtonCompact: NSLayoutConstraint!
    private var addButtonCenterY: NSLayoutConstraint!
    private var addButtonTop: NSLayoutConstraint!
    private var markExpandedLeading: NSLayoutConstraint!
    private var markCompactCenterX: NSLayoutConstraint!
    private var tabScrollLeading: NSLayoutConstraint!
    private var tabScrollTrailing: NSLayoutConstraint!
    private var tabScrollTopExpanded: NSLayoutConstraint!
    private var tabScrollTopCompact: NSLayoutConstraint!
    private var glassLayers: [NSView] = []

    // Toolbar
    private let topBar = FillView()
    private let topBarHairline = FillView()
    private let addressCard = ClickableCard(radius: 10)
    private let addressField = FlatTextField()
    private let backButton = ToolbarButton.make(symbol: "chevron.backward")
    private let forwardButton = ToolbarButton.make(symbol: "chevron.forward")
    private let reloadButton = ToolbarButton.make(symbol: "arrow.clockwise")
    private let sidebarToggle = ToolbarButton.make(symbol: "sidebar.left")
    private let settingsButton = ToolbarButton.make(symbol: "gearshape")
    private let progressBar = ProgressBar()

    // Content
    private let root = NSView()
    private let contentContainer = NSView()
    private let newTabView = NewTabView()
    private let suggestions = SuggestionPanel()
    private let errorOverlay = ErrorOverlayView()
    private var closedTabs: [SessionStore.Snapshot] = []

    // Constraints
    private var sidebarWidthConstraint: NSLayoutConstraint!
    private var topBarLeadingConstraint: NSLayoutConstraint!
    private var contentLeadingConstraint: NSLayoutConstraint!
    private var toolbarLeadingConstraint: NSLayoutConstraint!
    private var isSidebarVisible = true
    private var isEditingAddress = false
    static let sidebarVisibilityChanged = Notification.Name("SophosSidebarVisibilityChanged")
    static let sidebarWidthChanged = Notification.Name("SophosSidebarWidthChanged")

    private var saveWork: DispatchWorkItem?
    private var storeObserver: NSObjectProtocol?
    private var sidebarObserver: NSObjectProtocol?
    private var widthObserver: NSObjectProtocol?
    private var appearanceObserver: NSObjectProtocol?

    var activeTab: BrowserTab? {
        tabs.indices.contains(selectedIndex) ? tabs[selectedIndex] : nil
    }

    // MARK: - Init

    init(restoringSession: Bool) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1240, height: 820),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        super.init(window: window)

        window.title = "Sophos Browser"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = Theme.canvas
        window.minSize = NSSize(width: 760, height: 480)
        window.tabbingMode = .disallowed
        window.delegate = self
        let frameName = restoringSession ? "SophosMainWindow" : "SophosAuxWindow"
        if !window.setFrameUsingName(frameName) {
            window.center()
        }
        window.setFrameAutosaveName(frameName)

        buildSidebar()
        buildToolbar()
        buildContent()
        wire()
        observeEngineChanges()
        observeSidebarChanges()
        observeAppearanceChanges()

        isSidebarVisible = UserDefaults.standard.object(forKey: "sidebar.visible") as? Bool ?? true
        applySidebarState(animated: false)
        applySidebarDensity()
        installGlass()
        refreshEngineUI()

        if restoringSession {
            restoreSession()
        } else {
            insertTab(at: 0, url: nil, select: true)
        }

        Self.scheduleEngineWarmUp()
    }

    /// The first page shown in a fresh process costs ~250 ms in WebKit alone
    /// (framework load + WebContent/Networking process spawn); a warm engine
    /// brings the same page up in ~60 ms. Pay it while the window is already on
    /// screen instead of on the first click.
    private static var warmWebView: WKWebView?

    private static func scheduleEngineWarmUp() {
        guard warmWebView == nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            guard warmWebView == nil else { return }
            let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 1, height: 1),
                                 configuration: BrowserTab.makeConfiguration())
            // A connection to a closed local port: refused instantly, no traffic
            // leaves the machine, but it starts the WebContent and Networking
            // processes a first http(s) page would otherwise have to spawn.
            view.load(URLRequest(url: URL(string: "http://127.0.0.1:1/")!))
            warmWebView = view
        }
    }

    required init?(coder: NSCoder) { nil }

    deinit {
        if let storeObserver { NotificationCenter.default.removeObserver(storeObserver) }
        if let sidebarObserver { NotificationCenter.default.removeObserver(sidebarObserver) }
        if let widthObserver { NotificationCenter.default.removeObserver(widthObserver) }
        if let appearanceObserver { NotificationCenter.default.removeObserver(appearanceObserver) }
    }

    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        window?.makeKeyAndOrderFront(sender)
    }

    // MARK: - Layout

    private func buildSidebar() {
        guard let contentView = window?.contentView else { return }
        contentView.addSubview(root)
        root.pin(to: contentView)

        sidebar.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(sidebar)

        let effect = NSVisualEffectView()
        effect.material = .sidebar
        effect.blendingMode = .behindWindow
        effect.state = .followsWindowActiveState
        effect.pin(to: sidebar)

        let tint = FillView()
        tint.fill = Theme.sidebarTint
        tint.radius = 0
        tint.borderWidth = 0
        tint.pin(to: sidebar)

        let edge = FillView()
        edge.fill = Theme.separator
        edge.radius = 0
        edge.borderWidth = 0
        edge.translatesAutoresizingMaskIntoConstraints = false
        sidebar.addSubview(edge)

        brandLabel.font = Theme.font(13.5, .semibold)
        brandLabel.textColor = Theme.text
        brandLabel.translatesAutoresizingMaskIntoConstraints = false
        sidebar.addSubview(brandMark)
        sidebar.addSubview(brandLabel)

        addTabButton.target = self
        addTabButton.action = #selector(newTabAction(_:))
        addTabButton.toolTip = "New tab"
        sidebar.addSubview(addTabButton)

        tabHost.autoresizingMask = [.width]
        tabScroll.drawsBackground = false
        tabScroll.hasVerticalScroller = true
        tabScroll.autohidesScrollers = true
        tabScroll.scrollerStyle = .overlay
        tabScroll.documentView = tabHost
        tabScroll.onResize = { [weak self] in self?.layoutTabRows() }
        tabScroll.translatesAutoresizingMaskIntoConstraints = false
        sidebar.addSubview(tabScroll)

        // Grab strip straddling the sidebar's trailing edge; added last so it
        // sits above the effect view, tint and hairline.
        sidebarResizer.currentWidth = sidebarWidth
        sidebarResizer.toolTip = "Drag to resize the sidebar"
        sidebarResizer.onResize = { [weak self] width in self?.resizeSidebar(to: width) }
        sidebarResizer.translatesAutoresizingMaskIntoConstraints = false
        sidebar.addSubview(sidebarResizer)

        sidebarWidthConstraint = sidebar.widthAnchor.constraint(equalToConstant: sidebarWidth)
        topBarLeadingConstraint = topBar.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: sidebarWidth)
        contentLeadingConstraint = contentContainer.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: sidebarWidth)

        // Header and list insets switch with the icon rail, so they are kept
        // apart from the fixed constraints below.
        addButtonExpanded = addTabButton.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -12)
        addButtonCompact = addTabButton.centerXAnchor.constraint(equalTo: sidebar.centerXAnchor)
        addButtonCenterY = addTabButton.centerYAnchor.constraint(equalTo: brandMark.centerYAnchor)
        addButtonTop = addTabButton.topAnchor.constraint(equalTo: brandMark.bottomAnchor, constant: 10)
        markExpandedLeading = brandMark.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 14)
        markCompactCenterX = brandMark.centerXAnchor.constraint(equalTo: sidebar.centerXAnchor)
        tabScrollTopExpanded = tabScroll.topAnchor.constraint(equalTo: brandMark.bottomAnchor, constant: 14)
        tabScrollTopCompact = tabScroll.topAnchor.constraint(equalTo: addTabButton.bottomAnchor, constant: 12)
        addButtonExpanded.isActive = true
        addButtonCenterY.isActive = true
        markExpandedLeading.isActive = true
        tabScrollTopExpanded.isActive = true
        tabScrollLeading = tabScroll.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 10)
        tabScrollTrailing = tabScroll.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -10)

        NSLayoutConstraint.activate([
            sidebar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            sidebar.topAnchor.constraint(equalTo: root.topAnchor),
            sidebar.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            sidebarWidthConstraint,

            edge.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            edge.topAnchor.constraint(equalTo: sidebar.topAnchor),
            edge.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor),
            edge.widthAnchor.constraint(equalToConstant: 1),

            brandMark.topAnchor.constraint(equalTo: sidebar.topAnchor, constant: 36),
            brandLabel.leadingAnchor.constraint(equalTo: brandMark.trailingAnchor, constant: 8),
            brandLabel.centerYAnchor.constraint(equalTo: brandMark.centerYAnchor),

            tabScrollLeading,
            tabScrollTrailing,
            tabScroll.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor, constant: -12),

            sidebarResizer.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            sidebarResizer.topAnchor.constraint(equalTo: sidebar.topAnchor),
            sidebarResizer.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor),
            sidebarResizer.widthAnchor.constraint(equalToConstant: 6),
        ])
    }

    private func buildToolbar() {
        topBar.fill = Theme.canvas
        topBar.radius = 0
        topBar.borderWidth = 0
        topBar.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(topBar)

        topBarHairline.fill = Theme.separator
        topBarHairline.radius = 0
        topBarHairline.borderWidth = 0
        topBarHairline.translatesAutoresizingMaskIntoConstraints = false
        topBar.addSubview(topBarHairline)

        backButton.target = self
        backButton.action = #selector(goBackAction(_:))
        backButton.toolTip = "Back"
        forwardButton.target = self
        forwardButton.action = #selector(goForwardAction(_:))
        forwardButton.toolTip = "Forward"
        reloadButton.target = self
        reloadButton.action = #selector(reloadAction(_:))
        reloadButton.toolTip = "Reload"

        let navGroup = NSStackView(views: [backButton, forwardButton, reloadButton])
        navGroup.orientation = .horizontal
        navGroup.spacing = 1
        navGroup.alignment = .centerY
        navGroup.translatesAutoresizingMaskIntoConstraints = false
        topBar.addSubview(navGroup)

        sidebarToggle.target = self
        sidebarToggle.action = #selector(toggleSidebarAction(_:))
        sidebarToggle.toolTip = "Toggle sidebar"
        topBar.addSubview(sidebarToggle)

        settingsButton.target = self
        settingsButton.action = #selector(openSettingsAction(_:))
        settingsButton.toolTip = "Settings"
        topBar.addSubview(settingsButton)

        // Address pill
        addressCard.translatesAutoresizingMaskIntoConstraints = false
        topBar.addSubview(addressCard)

        addressField.isBordered = false
        addressField.drawsBackground = false
        addressField.focusRingType = .none
        addressField.font = Theme.font(13, .medium)
        addressField.textColor = Theme.text
        addressField.usesSingleLineMode = true
        addressField.cell?.isScrollable = true
        addressField.lineBreakMode = .byTruncatingTail
        addressField.delegate = self
        addressField.selectAllOnFirstClick = true
        addressField.translatesAutoresizingMaskIntoConstraints = false
        addressCard.addSubview(addressField)

        addressCard.onClick = { [weak self] in
            guard let self else { return }
            if self.isEditingAddress {
                self.window?.makeFirstResponder(self.addressField)
            } else {
                self.focusAddressBar()
            }
        }

        progressBar.translatesAutoresizingMaskIntoConstraints = false
        topBar.addSubview(progressBar)

        let addressWidth = addressCard.widthAnchor.constraint(equalToConstant: 740)
        addressWidth.priority = .defaultHigh
        toolbarLeadingConstraint = navGroup.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 12)

        NSLayoutConstraint.activate([
            topBarLeadingConstraint,
            topBar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            topBar.topAnchor.constraint(equalTo: root.topAnchor),
            topBar.heightAnchor.constraint(equalToConstant: 54),

            topBarHairline.leadingAnchor.constraint(equalTo: topBar.leadingAnchor),
            topBarHairline.trailingAnchor.constraint(equalTo: topBar.trailingAnchor),
            topBarHairline.bottomAnchor.constraint(equalTo: topBar.bottomAnchor),
            topBarHairline.heightAnchor.constraint(equalToConstant: 1),

            toolbarLeadingConstraint,
            navGroup.centerYAnchor.constraint(equalTo: topBar.centerYAnchor, constant: 1),

            sidebarToggle.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -12),
            sidebarToggle.centerYAnchor.constraint(equalTo: topBar.centerYAnchor, constant: 1),

            settingsButton.trailingAnchor.constraint(equalTo: sidebarToggle.leadingAnchor, constant: -2),
            settingsButton.centerYAnchor.constraint(equalTo: sidebarToggle.centerYAnchor),

            addressCard.centerXAnchor.constraint(equalTo: topBar.centerXAnchor),
            addressCard.centerYAnchor.constraint(equalTo: topBar.centerYAnchor, constant: 1),
            addressCard.heightAnchor.constraint(equalToConstant: 34),
            addressCard.leadingAnchor.constraint(greaterThanOrEqualTo: navGroup.trailingAnchor, constant: 12),
            addressCard.trailingAnchor.constraint(lessThanOrEqualTo: settingsButton.leadingAnchor, constant: -12),
            addressCard.widthAnchor.constraint(greaterThanOrEqualToConstant: 220),
            addressWidth,

            addressField.leadingAnchor.constraint(equalTo: addressCard.leadingAnchor, constant: 14),
            addressField.trailingAnchor.constraint(equalTo: addressCard.trailingAnchor, constant: -11),
            addressField.centerYAnchor.constraint(equalTo: addressCard.centerYAnchor, constant: 0.5),
            addressField.heightAnchor.constraint(equalToConstant: 22),

            progressBar.leadingAnchor.constraint(equalTo: topBar.leadingAnchor),
            progressBar.trailingAnchor.constraint(equalTo: topBar.trailingAnchor),
            progressBar.bottomAnchor.constraint(equalTo: topBar.bottomAnchor, constant: -0.5),
            progressBar.heightAnchor.constraint(equalToConstant: 2),
        ])
    }

    private func buildContent() {
        contentContainer.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(contentContainer)

        NSLayoutConstraint.activate([
            contentLeadingConstraint,
            contentContainer.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            contentContainer.topAnchor.constraint(equalTo: topBar.bottomAnchor),
            contentContainer.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])

        newTabView.pin(to: contentContainer)

        errorOverlay.pin(to: contentContainer)
        errorOverlay.onRetry = { [weak self] in
            guard let self, let tab = self.activeTab else { return }
            self.errorOverlay.hide()
            tab.reload()
        }

        suggestions.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(suggestions)
        NSLayoutConstraint.activate([
            suggestions.topAnchor.constraint(equalTo: topBar.bottomAnchor, constant: 6),
            suggestions.leadingAnchor.constraint(equalTo: addressCard.leadingAnchor),
            suggestions.trailingAnchor.constraint(equalTo: addressCard.trailingAnchor),
        ])
    }

    private func wire() {
        newTabView.onSearch = { [weak self] text, newTab in
            guard let self else { return }
            guard let url = AddressResolver.resolve(text, engine: SearchEngineStore.shared.selected) else { return }
            self.open(url, newTab: newTab)
            self.newTabView.searchField.stringValue = ""
        }
        newTabView.onOpen = { [weak self] url, newTab in
            guard let self else { return }
            self.open(url, newTab: newTab)
        }
        suggestions.onPick = { [weak self] suggestion in
            guard let self, let url = suggestion.url else { return }
            self.finishAddressEditing()
            self.open(url, newTab: false)
        }
    }

    private func observeEngineChanges() {
        storeObserver = NotificationCenter.default.addObserver(
            forName: SearchEngineStore.didChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.refreshEngineUI()
            self.newTabView.setEngine(SearchEngineStore.shared.selected)
            if self.isEditingAddress {
                self.suggestions.setItems(HistoryStore.shared.suggestions(
                    for: self.addressField.stringValue,
                    engine: SearchEngineStore.shared.selected))
            }
        }
    }

    // MARK: - Tabs

    private func makeTab() -> BrowserTab {
        let tab = BrowserTab { [weak self] in
            guard let self else { return BrowserTab.makeConfiguration() }
            return self.baseConfiguration.copy() as! WKWebViewConfiguration
        }
        tab.onChange = { [weak self, weak tab] in
            guard let self, let tab else { return }
            self.tabChanged(tab)
        }
        tab.onProgress = { [weak self, weak tab] _ in
            guard let self, let tab, tab === self.activeTab else { return }
            self.updateProgress()
        }
        tab.onNewWindow = { [weak self] url in
            self?.open(url, newTab: true)
        }
        tab.onFailure = { [weak self, weak tab] message in
            guard let self, let tab, tab === self.activeTab else { return }
            self.errorOverlay.show(message: message)
        }
        return tab
    }

    private func attachWebViewIfNeeded(_ tab: BrowserTab) {
        let view = tab.webView
        if view.superview !== contentContainer {
            contentContainer.addSubview(view, positioned: .below, relativeTo: newTabView)
            view.pin(to: contentContainer)
            view.isHidden = true
        }
    }

    func insertTab(at index: Int, url: URL?, select: Bool) {
        let tab = makeTab()
        if let url { tab.prepare(url: url) }

        let insertion = max(0, min(index, tabs.count))
        tabs.insert(tab, at: insertion)
        if insertion <= selectedIndex { selectedIndex += 1 }

        if select {
            selectedIndex = insertion
            showActiveTab()
        }
        rebuildTabRows()
        scheduleSessionSave()
    }

    private func open(_ url: URL, newTab: Bool) {
        if newTab || activeTab == nil {
            insertTab(at: tabs.count, url: url, select: true)
        } else if let tab = activeTab {
            attachWebViewIfNeeded(tab)
            tab.webView.isHidden = false
            newTabView.isHidden = true
            tab.load(url)
            window?.makeFirstResponder(tab.webView)
            updateAddressText()
            updateToolbarState()
        }
    }

    private func selectTab(at index: Int) {
        guard tabs.indices.contains(index), index != selectedIndex else { return }
        selectedIndex = index
        showActiveTab()
        // Flip the selection in place; rebuilding every row made switching O(n).
        updateRowSelection()
        scheduleSessionSave()
    }

    private func updateRowSelection() {
        for (index, row) in rowViews.enumerated() {
            row.setSelected(index == selectedIndex)
        }
        revealSelectedRow()
    }

    private func closeTab(at index: Int) {
        guard tabs.indices.contains(index) else { return }

        let closing = tabs[index]
        if let url = closing.pageURL {
            closedTabs.append(SessionStore.Snapshot(url: url.absoluteString, title: closing.title))
            if closedTabs.count > 12 { closedTabs.removeFirst() }
        }

        let tab = tabs.remove(at: index)
        tab.shutdown()

        if tabs.isEmpty {
            selectedIndex = 0
            rebuildTabRows()
            insertTab(at: 0, url: nil, select: true)
            return
        }
        if index < selectedIndex {
            selectedIndex -= 1
        } else if index == selectedIndex {
            selectedIndex = min(index, tabs.count - 1)
        }
        showActiveTab()
        rebuildTabRows()
        scheduleSessionSave()
    }

    private func showActiveTab() {
        guard let tab = activeTab else { return }
        errorOverlay.hide()
        if !tab.isBlank {
            attachWebViewIfNeeded(tab)
            tab.activate()
        }
        for candidate in tabs {
            candidate.existingWebView?.isHidden = (candidate !== tab) || tab.isBlank
        }
        newTabView.isHidden = !tab.isBlank
        if tab.isBlank {
            newTabView.setEngine(SearchEngineStore.shared.selected)
        }

        updateAddressText()
        updateToolbarState()
        updateProgress()
        window?.title = tab.title

        if tab.isBlank {
            window?.makeFirstResponder(newTabView.searchField)
        } else if let view = tab.existingWebView {
            window?.makeFirstResponder(view)
        }
    }

    private func tabChanged(_ tab: BrowserTab) {
        if let row = rowViews.first(where: { $0.tabID == tab.id }) {
            row.update(title: tab.title, url: tab.pageURL)
        }
        guard tab === activeTab else { return }
        if tab.isBlank || tab.isLoading {
            errorOverlay.hide()
        }
        // A tab that just navigated away from the start page must reveal its web view.
        if !tab.isBlank {
            attachWebViewIfNeeded(tab)
            newTabView.isHidden = true
            tab.existingWebView?.isHidden = false
        }
        updateAddressText()
        updateToolbarState()
        updateProgress()
        window?.title = tab.title
    }

    // MARK: - Rows

    /// Brings the sidebar list in line with `tabs`, reusing the row views that
    /// are already there: a new tab, a close or a switch now only builds the
    /// rows it has to.
    private func rebuildTabRows() {
        var live: [TabRowView] = []
        live.reserveCapacity(tabs.count)

        for (index, tab) in tabs.enumerated() {
            let row: TabRowView
            if let existing = rowsByID[tab.id] {
                row = existing
                row.setSelected(index == selectedIndex)
                row.update(title: tab.title, url: tab.pageURL)
            } else {
                row = TabRowView(tabID: tab.id, isSelected: index == selectedIndex)
                row.delegate = self
                row.update(title: tab.title, url: tab.pageURL)
                tabHost.addSubview(row)
            }
            row.isCompact = compactApplied
            live.append(row)
        }

        let liveIDs = Set(live.map { $0.tabID })
        for (id, row) in rowsByID where !liveIDs.contains(id) {
            row.removeFromSuperview()
        }

        rowsByID = Dictionary(uniqueKeysWithValues: live.map { ($0.tabID, $0) })
        rowViews = live
        layoutTabRows()
        revealSelectedRow()
    }

    private func layoutTabRows() {
        // No wide floor: in the icon rail the rows are only ~72 pt across, and a
        // minimum width here pushed their favicons outside the visible area.
        let width = max(24, tabScroll.contentSize.width)
        var y: CGFloat = 2
        for row in rowViews {
            row.frame = NSRect(x: 0, y: y, width: width, height: 34)
            y += 36
        }
        let height = max(y + 4, tabScroll.contentSize.height)
        let target = NSRect(x: 0, y: 0, width: width, height: height)
        if abs(tabHost.frame.width - target.width) > 0.5 || abs(tabHost.frame.height - target.height) > 0.5 {
            tabHost.frame = target
        }
    }

    private func revealSelectedRow() {
        guard rowViews.indices.contains(selectedIndex) else { return }
        tabHost.scrollToVisible(rowViews[selectedIndex].frame)
    }

    // MARK: - Toolbar state

    private func refreshEngineUI() {
        newTabView.setEngine(SearchEngineStore.shared.selected)
    }

    private func observeSidebarChanges() {
        sidebarObserver = NotificationCenter.default.addObserver(
            forName: Self.sidebarVisibilityChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            let visible = UserDefaults.standard.object(forKey: "sidebar.visible") as? Bool ?? true
            guard visible != self.isSidebarVisible else { return }
            self.isSidebarVisible = visible
            self.applySidebarState(animated: true)
        }

        // Settings can move the divider too — to the icon rail or back.
        widthObserver = NotificationCenter.default.addObserver(
            forName: Self.sidebarWidthChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            let width = SidebarResizer.storedWidth
            guard abs(width - self.sidebarWidth) > 0.5 else { return }
            self.sidebarWidth = width
            self.applySidebarState(animated: false)
            self.applySidebarDensity()
        }
    }

    private func observeAppearanceChanges() {
        appearanceObserver = NotificationCenter.default.addObserver(
            forName: AppearanceSettings.didChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.installGlass()
        }
    }

    // MARK: - Glass

    /// Liquid Glass is layered over the existing chrome instead of replacing it:
    /// with the toggle off — or on a system without the API — the sidebar,
    /// toolbar and address pill look exactly as they did before.
    private func installGlass() {
        glassLayers.forEach { $0.removeFromSuperview() }
        glassLayers.removeAll()

        if let glass = Glass.make(radius: 0, tint: nil) {
            sidebar.addSubview(glass, positioned: .below, relativeTo: brandMark)
            glass.pin(to: sidebar)
            glassLayers.append(glass)
        }
        if let glass = Glass.make(radius: 0, tint: nil) {
            topBar.addSubview(glass, positioned: .below, relativeTo: topBarHairline)
            glass.pin(to: topBar)
            glassLayers.append(glass)
        }
        if let glass = Glass.make(radius: 10, tint: nil) {
            addressCard.addSubview(glass, positioned: .below, relativeTo: addressField)
            glass.pin(to: addressCard)
            glassLayers.append(glass)
        }
    }

    // MARK: - Sidebar density

    /// Dragged narrow, the sidebar becomes an icon rail: the wordmark and tab
    /// titles step aside, rows centre their favicon, and the new-tab button
    /// centers itself under the mark's old spot.
    private func applySidebarDensity() {
        let compact = sidebarWidth < SidebarResizer.compactThreshold
        guard compact != compactApplied else { return }
        compactApplied = compact

        // The wordmark goes; the mark stays, centered, with the new-tab button
        // tucked underneath it so the rail still has a header.
        brandLabel.isHidden = compact
        if compact {
            addButtonExpanded.isActive = false
            addButtonCenterY.isActive = false
            markExpandedLeading.isActive = false
            tabScrollTopExpanded.isActive = false
            addButtonCompact.isActive = true
            addButtonTop.isActive = true
            markCompactCenterX.isActive = true
            tabScrollTopCompact.isActive = true
        } else {
            addButtonCompact.isActive = false
            addButtonTop.isActive = false
            markCompactCenterX.isActive = false
            tabScrollTopCompact.isActive = false
            addButtonExpanded.isActive = true
            addButtonCenterY.isActive = true
            markExpandedLeading.isActive = true
            tabScrollTopExpanded.isActive = true
        }
        tabScrollLeading.constant = compact ? 6 : 10
        tabScrollTrailing.constant = compact ? -6 : -10
        for row in rowViews { row.isCompact = compact }
        sidebar.needsLayout = true
    }

    private func updateAddressText() {
        guard !isEditingAddress else { return }
        let text = prettyURL(activeTab?.pageURL)
        if addressField.stringValue != text {
            addressField.stringValue = text
        }
    }

    /// Google-style display: scheme and a lone trailing slash are dropped while
    /// the field is not being edited.
    private func prettyURL(_ url: URL?) -> String {
        guard let url else { return "" }
        var text = url.absoluteString
        if text.hasPrefix("https://") {
            text.removeFirst(8)
        } else if text.hasPrefix("http://") {
            text.removeFirst(7)
        }
        if text.hasSuffix("/"), !text.contains("?") {
            text.removeLast()
        }
        return text
    }

    /// Symbol lookups are surprisingly expensive, so build them once.
    private lazy var reloadIcon: NSImage? = NSImage(systemSymbolName: "arrow.clockwise",
                                                   accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: 12, weight: .medium))
    private lazy var stopIcon: NSImage? = NSImage(systemSymbolName: "xmark",
                                                 accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: 12, weight: .medium))

    private func updateToolbarState() {
        let tab = activeTab
        backButton.isEnabled = tab?.canGoBack ?? false
        forwardButton.isEnabled = tab?.canGoForward ?? false
        backButton.alphaValue = backButton.isEnabled ? 1 : 0.35
        forwardButton.alphaValue = forwardButton.isEnabled ? 1 : 0.35
        let icon = (tab?.isLoading ?? false) ? stopIcon : reloadIcon
        if reloadButton.image !== icon {
            reloadButton.image = icon
        }
    }

    private func updateProgress() {
        guard let tab = activeTab, !tab.isBlank, tab.isLoading || tab.progress < 1 else {
            progressBar.value = 0
            return
        }
        progressBar.value = CGFloat(tab.progress)
    }

    // MARK: - Sidebar

    @objc private func openSettingsAction(_ sender: Any?) {
        (NSApp.delegate as? AppDelegate)?.openSettings()
    }

    @objc func toggleSidebarAction(_ sender: Any?) {
        isSidebarVisible.toggle()
        UserDefaults.standard.set(isSidebarVisible, forKey: "sidebar.visible")
        applySidebarState(animated: true)
        NotificationCenter.default.post(name: Self.sidebarVisibilityChanged, object: nil)
    }

    /// Live update from the drag handle: the page and toolbar follow the pointer.
    private func resizeSidebar(to width: CGFloat) {
        guard isSidebarVisible else { return }
        sidebarWidth = width
        sidebarWidthConstraint.constant = width
        topBarLeadingConstraint.constant = width
        contentLeadingConstraint.constant = width
        applySidebarDensity()
        window?.contentView?.layoutSubtreeIfNeeded()
    }

    private func applySidebarState(animated: Bool) {
        let width: CGFloat = isSidebarVisible ? sidebarWidth : 0
        sidebarWidthConstraint.constant = width
        topBarLeadingConstraint.constant = width
        contentLeadingConstraint.constant = width
        toolbarLeadingConstraint.constant = isSidebarVisible ? 12 : SidebarResizer.trafficLightInset
        sidebar.isHidden = !isSidebarVisible

        guard animated else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            context.allowsImplicitAnimation = true
            self.window?.contentView?.layoutSubtreeIfNeeded()
        }
    }

    // MARK: - Menu actions

    @objc func newTabAction(_ sender: Any?) {
        insertTab(at: selectedIndex + 1, url: nil, select: true)
    }

    @objc func closeTabAction(_ sender: Any?) {
        closeTab(at: selectedIndex)
    }

    @objc func reloadAction(_ sender: Any?) {
        guard let tab = activeTab else { return }
        if tab.isLoading { tab.stop() } else { tab.reload() }
    }

    @objc func goBackAction(_ sender: Any?) { activeTab?.goBack() }
    @objc func goForwardAction(_ sender: Any?) { activeTab?.goForward() }

    @objc func nextTabAction(_ sender: Any?) {
        guard tabs.count > 1 else { return }
        selectTab(at: (selectedIndex + 1) % tabs.count)
    }

    @objc func previousTabAction(_ sender: Any?) {
        guard tabs.count > 1 else { return }
        selectTab(at: (selectedIndex - 1 + tabs.count) % tabs.count)
    }

    @objc func focusAddressAction(_ sender: Any?) {
        focusAddressBar()
    }

    @objc func reopenClosedTab(_ sender: Any?) {
        guard let snapshot = closedTabs.popLast(),
              let url = URL(string: snapshot.url) else { return }
        insertTab(at: selectedIndex + 1, url: url, select: true)
    }

    @objc func selectTabByNumber(_ number: Int) {
        selectTab(at: number >= 9 ? tabs.count - 1 : number - 1)
    }

    @objc func zoomInAction(_ sender: Any?) { changeZoom(by: 0.1) }
    @objc func zoomOutAction(_ sender: Any?) { changeZoom(by: -0.1) }
    @objc func actualSizeAction(_ sender: Any?) { applyZoom(1) }

    private func changeZoom(by delta: CGFloat) {
        let next = min(3, max(0.5, ((PageZoom.value + delta) * 10).rounded() / 10))
        applyZoom(next)
    }

    private func applyZoom(_ value: CGFloat) {
        PageZoom.value = value
        for tab in tabs { tab.setZoom(value) }
    }

    func focusAddressBar() {
        isEditingAddress = true
        addressField.stringValue = activeTab?.displayURL ?? ""
        addressCard.border = Theme.fieldFocus
        window?.makeFirstResponder(addressField)
        addressField.currentEditor()?.selectAll(nil)
    }

    private func finishAddressEditing() {
        isEditingAddress = false
        suggestions.setItems([])
        addressCard.border = Theme.fieldBorder
        addressField.stringValue = prettyURL(activeTab?.pageURL)
        if let tab = activeTab {
            window?.makeFirstResponder(tab.isBlank ? newTabView.searchField : tab.webView)
        }
    }

    private func commitAddress(openInNewTab: Bool) {
        let text = addressField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { finishAddressEditing(); return }

        let engine = SearchEngineStore.shared.selected
        var target: URL?
        if !suggestions.isHidden, let picked = suggestions.currentItem {
            target = picked.url
        }
        if target == nil {
            target = AddressResolver.resolve(text, engine: engine)
        }
        guard let url = target else { return }
        finishAddressEditing()
        open(url, newTab: openInNewTab)
    }

    // MARK: - NSTextFieldDelegate

    func controlTextDidBeginEditing(_ obj: Notification) {
        guard (obj.object as? NSTextField) === addressField else { return }
        isEditingAddress = true
        addressCard.border = Theme.fieldFocus
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard (obj.object as? NSTextField) === addressField else { return }
        isEditingAddress = false
        addressCard.border = Theme.fieldBorder
        suggestions.setItems([])
    }

    func controlTextDidChange(_ obj: Notification) {
        guard (obj.object as? NSTextField) === addressField, isEditingAddress else { return }
        let text = addressField.stringValue
        let items = HistoryStore.shared.suggestions(for: text, engine: SearchEngineStore.shared.selected)
        suggestions.setItems(items)
    }

    func control(_ control: NSControl,
                 textView: NSTextView,
                 doCommandBy commandSelector: Selector) -> Bool {
        guard control === addressField else { return false }

        let mods = NSEvent.modifierFlags
        let wantsNewTab = mods.contains(.command) || mods.contains(.shift) || mods.contains(.option)

        if commandSelector == NSSelectorFromString("insertNewline:") {
            commitAddress(openInNewTab: wantsNewTab)
            return true
        }
        if commandSelector == NSSelectorFromString("moveDown:") {
            suggestions.moveSelection(by: 1)
            return true
        }
        if commandSelector == NSSelectorFromString("moveUp:") {
            suggestions.moveSelection(by: -1)
            return true
        }
        if commandSelector == NSSelectorFromString("cancelOperation:") {
            finishAddressEditing()
            return true
        }
        if commandSelector == NSSelectorFromString("insertTab:") {
            commitAddress(openInNewTab: true)
            return true
        }
        return false
    }

    // MARK: - Session

    private func restoreSession() {
        let snapshots = SessionStore.load()
        guard !snapshots.isEmpty else {
            insertTab(at: 0, url: nil, select: true)
            return
        }

        for snapshot in snapshots.prefix(24) {
            guard let url = URL(string: snapshot.url) else { continue }
            let tab = makeTab()
            tab.prepare(url: url)
            tabs.append(tab)
        }

        if tabs.isEmpty {
            insertTab(at: 0, url: nil, select: true)
            return
        }
        selectedIndex = 0
        rebuildTabRows()
        showActiveTab()
    }

    private func scheduleSessionSave() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveSession() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    func saveSession() {
        let snapshots = tabs.compactMap { tab -> SessionStore.Snapshot? in
            guard let url = tab.pageURL else { return nil }
            return SessionStore.Snapshot(url: url.absoluteString, title: tab.title)
        }
        SessionStore.save(Array(snapshots.prefix(24)))
    }

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        saveSession()
        tabs.forEach { $0.shutdown() }
        onClose?()
    }
}

// MARK: - TabRowDelegate

extension BrowserWindowController: TabRowDelegate {
    func tabRowClicked(_ row: TabRowView) {
        guard let index = tabs.firstIndex(where: { $0.id == row.tabID }) else { return }
        selectTab(at: index)
    }

    func tabRowCloseClicked(_ row: TabRowView) {
        guard let index = tabs.firstIndex(where: { $0.id == row.tabID }) else { return }
        closeTab(at: index)
    }
}
