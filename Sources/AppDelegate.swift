import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {

    static let launchTime = Date()

    private var browsers: [BrowserWindowController] = []
    private var settingsController: SettingsWindowController?

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        buildMenuBar()

        let browser = makeBrowser(restoringSession: SessionStore.restoreEnabled)
        browser.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)

        let elapsed = Date().timeIntervalSince(Self.launchTime) * 1000
        let line = String(format: "Sophos: window shown in %.1f ms\n", elapsed)
        FileHandle.standardError.write(Data(line.utf8))
    }

    func applicationWillTerminate(_ notification: Notification) {
        HistoryStore.shared.save()
        browsers.forEach { $0.saveSession() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag, let browser = browsers.last {
            browser.showWindow(nil)
        }
        return true
    }

    private func makeBrowser(restoringSession: Bool) -> BrowserWindowController {
        let browser = BrowserWindowController(restoringSession: restoringSession)
        browser.onClose = { [weak self, weak browser] in
            guard let self, let browser else { return }
            self.browsers.removeAll { $0 === browser }
        }
        browsers.append(browser)
        return browser
    }

    private var front: BrowserWindowController? {
        if let controller = NSApp.keyWindow?.windowController as? BrowserWindowController {
            return controller
        }
        if let controller = NSApp.mainWindow?.windowController as? BrowserWindowController {
            return controller
        }
        return browsers.first(where: { $0.window?.isVisible == true }) ?? browsers.first
    }

    // MARK: - Menu actions

    @objc private func menuNewTab() { front?.newTabAction(nil) }
    @objc private func menuNewWindow() {
        let browser = makeBrowser(restoringSession: false)
        browser.showWindow(nil)
    }
    @objc private func menuCloseTab() {
        // When a non-browser window (Settings) is focused, ⌘W closes that window.
        if let key = NSApp.keyWindow, !(key.windowController is BrowserWindowController) {
            key.performClose(nil)
            return
        }
        front?.closeTabAction(nil)
    }
    @objc private func menuCloseWindow() { NSApp.keyWindow?.performClose(nil) }
    @objc private func menuReload() { front?.reloadAction(nil) }
    @objc private func menuBack() { front?.goBackAction(nil) }
    @objc private func menuForward() { front?.goForwardAction(nil) }
    @objc private func menuFocusAddress() { front?.focusAddressAction(nil) }
    @objc private func menuNextTab() { front?.nextTabAction(nil) }
    @objc private func menuPreviousTab() { front?.previousTabAction(nil) }
    @objc private func menuToggleSidebar() { front?.toggleSidebarAction(nil) }
    @objc private func menuReopenTab() { front?.reopenClosedTab(nil) }
    @objc private func menuZoomIn() { front?.zoomInAction(nil) }
    @objc private func menuZoomOut() { front?.zoomOutAction(nil) }
    @objc private func menuActualSize() { front?.actualSizeAction(nil) }
    @objc private func menuSelectTab(_ sender: NSMenuItem) {
        front?.selectTabByNumber(sender.tag)
    }

    @objc func openSettings() {
        if settingsController == nil {
            settingsController = SettingsWindowController()
        }
        settingsController?.showWindow(nil)
        settingsController?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Menu bar

    private func buildMenuBar() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu(title: "Sophos")
        appMenu.addItem(withTitle: "About Sophos Browser",
                        action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
                        keyEquivalent: "")
        addItem(to: appMenu, title: "Settings…", action: #selector(openSettings), key: ",")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Sophos",
                        action: #selector(NSApplication.hide(_:)),
                        keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "Hide Others",
                                         action: #selector(NSApplication.hideOtherApplications(_:)),
                                         keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Show All",
                        action: #selector(NSApplication.unhideAllApplications(_:)),
                        keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Sophos",
                        action: #selector(NSApplication.terminate(_:)),
                        keyEquivalent: "q")
        appItem.submenu = appMenu

        let fileItem = NSMenuItem()
        mainMenu.addItem(fileItem)
        let fileMenu = NSMenu(title: "File")
        addItem(to: fileMenu, title: "New Tab", action: #selector(menuNewTab), key: "t")
        addItem(to: fileMenu, title: "New Window", action: #selector(menuNewWindow), key: "n")
        fileMenu.addItem(.separator())
        addItem(to: fileMenu, title: "Close Tab", action: #selector(menuCloseTab), key: "w")
        addItem(to: fileMenu, title: "Close Window", action: #selector(menuCloseWindow), key: "W")
        fileMenu.addItem(.separator())
        let reopen = fileMenu.addItem(withTitle: "Reopen Closed Tab",
                                      action: #selector(menuReopenTab),
                                      keyEquivalent: "t")
        reopen.keyEquivalentModifierMask = [.command, .shift]
        reopen.target = self
        fileItem.submenu = fileMenu

        let editItem = NSMenuItem()
        mainMenu.addItem(editItem)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu

        let viewItem = NSMenuItem()
        mainMenu.addItem(viewItem)
        let viewMenu = NSMenu(title: "View")
        // No ⌘L: the address bar is reached by clicking it.
        addItem(to: viewMenu, title: "Focus Address Bar", action: #selector(menuFocusAddress), key: "")
        addItem(to: viewMenu, title: "Reload Page", action: #selector(menuReload), key: "r")
        viewMenu.addItem(.separator())
        addItem(to: viewMenu, title: "Back", action: #selector(menuBack), key: "[")
        addItem(to: viewMenu, title: "Forward", action: #selector(menuForward), key: "]")
        viewMenu.addItem(.separator())
        addItem(to: viewMenu, title: "Next Tab", action: #selector(menuNextTab), key: "]", modifiers: [.command, .shift])
        addItem(to: viewMenu, title: "Previous Tab", action: #selector(menuPreviousTab), key: "[", modifiers: [.command, .shift])
        viewMenu.addItem(.separator())
        addItem(to: viewMenu, title: "Zoom In", action: #selector(menuZoomIn), key: "+")
        addItem(to: viewMenu, title: "Zoom Out", action: #selector(menuZoomOut), key: "-")
        addItem(to: viewMenu, title: "Actual Size", action: #selector(menuActualSize), key: "0")
        viewMenu.addItem(.separator())

        let tabHolder = NSMenuItem(title: "Tab", action: nil, keyEquivalent: "")
        let tabMenu = NSMenu(title: "Tab")
        for number in 1...8 {
            let item = NSMenuItem(title: "Tab \(number)",
                                  action: #selector(menuSelectTab(_:)),
                                  keyEquivalent: "\(number)")
            item.target = self
            item.tag = number
            tabMenu.addItem(item)
        }
        let lastTab = NSMenuItem(title: "Last Tab",
                                 action: #selector(menuSelectTab(_:)),
                                 keyEquivalent: "9")
        lastTab.target = self
        lastTab.tag = 9
        tabMenu.addItem(lastTab)
        tabHolder.submenu = tabMenu
        viewMenu.addItem(tabHolder)

        viewMenu.addItem(.separator())
        addItem(to: viewMenu, title: "Toggle Sidebar", action: #selector(menuToggleSidebar), key: "S")
        let fullScreen = viewMenu.addItem(withTitle: "Enter Full Screen",
                                          action: #selector(NSWindow.toggleFullScreen(_:)),
                                          keyEquivalent: "f")
        fullScreen.keyEquivalentModifierMask = [.command, .control]
        viewItem.submenu = viewMenu

        let windowItem = NSMenuItem()
        mainMenu.addItem(windowItem)
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize",
                           action: #selector(NSWindow.performMiniaturize(_:)),
                           keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom",
                           action: #selector(NSWindow.performZoom(_:)),
                           keyEquivalent: "")
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: "Bring All to Front",
                           action: #selector(NSApplication.arrangeInFront(_:)),
                           keyEquivalent: "")
        windowItem.submenu = windowMenu

        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
    }

    private func addItem(to menu: NSMenu,
                         title: String,
                         action: Selector,
                         key: String,
                         modifiers: NSEvent.ModifierFlags = [.command]) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        item.keyEquivalentModifierMask = modifiers
        menu.addItem(item)
    }
}
