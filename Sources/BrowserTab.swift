import AppKit
import WebKit

/// One browsing context. The web view is created on first use and then never
/// torn down while the tab exists, so switching tabs is a visibility flip rather
/// than a page reload.
final class BrowserTab: NSObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {

    let id = UUID()

    var onChange: (() -> Void)?
    var onProgress: ((Double) -> Void)?
    var onNewWindow: ((URL) -> Void)?
    var onFailure: ((String) -> Void)?

    private(set) var pageURL: URL?
    private(set) var pageTitle: String = ""
    private(set) var hasLoaded = false
    private var deferredURL: URL?
    private var observations: [NSKeyValueObservation] = []
    private var downloadDestinations: [ObjectIdentifier: URL] = [:]

    /// WebKit is expensive to stand up, so a tab only builds its web view when it
    /// has something to render. Launching to the start page — or opening a new
    /// tab — never touches the engine at all.
    private let configurationProvider: () -> WKWebViewConfiguration
    private var liveWebView: WKWebView?

    var existingWebView: WKWebView? { liveWebView }
    var hasWebView: Bool { liveWebView != nil }

    var webView: WKWebView {
        if let liveWebView { return liveWebView }
        let view = WKWebView(frame: .zero, configuration: configurationProvider())
        prepare(view)
        liveWebView = view
        return view
    }

    var isBlank: Bool { pageURL == nil }

    var title: String {
        if !pageTitle.isEmpty { return pageTitle }
        if let host = pageURL?.host { return host }
        return "New Tab"
    }

    var displayURL: String {
        pageURL?.absoluteString ?? ""
    }

    var canGoBack: Bool { liveWebView?.canGoBack ?? false }
    var canGoForward: Bool { liveWebView?.canGoForward ?? false }
    var isLoading: Bool { liveWebView?.isLoading ?? false }
    var progress: Double { liveWebView?.estimatedProgress ?? 0 }

    // MARK: - Init

    init(configurationProvider: @escaping () -> WKWebViewConfiguration) {
        self.configurationProvider = configurationProvider
        super.init()
    }

    private func prepare(_ view: WKWebView) {
        view.navigationDelegate = self
        view.uiDelegate = self
        view.allowsBackForwardNavigationGestures = true
        view.allowsMagnification = true
        view.allowsLinkPreview = true
        view.translatesAutoresizingMaskIntoConstraints = false
        view.underPageBackgroundColor = Theme.canvas
        view.pageZoom = PageZoom.value

        let metadata: NSKeyValueObservingOptions = [.new]
        observations.append(view.observe(\.title, options: metadata) { [weak self] view, _ in
            guard let self else { return }
            self.pageTitle = view.title ?? ""
            self.onChange?()
        })
        observations.append(view.observe(\.url, options: metadata) { [weak self] view, _ in
            guard let self else { return }
            // Keep the last real URL: a failed load reports nil and we still want
            // to be able to retry it (and keep the tab from looking blank).
            if let url = view.url {
                self.pageURL = url
                self.hasLoaded = true
            }
            self.onChange?()
        })
        observations.append(view.observe(\.isLoading, options: metadata) { [weak self] _, _ in
            self?.onChange?()
        })
        observations.append(view.observe(\.canGoBack, options: metadata) { [weak self] _, _ in
            self?.onChange?()
        })
        observations.append(view.observe(\.canGoForward, options: metadata) { [weak self] _, _ in
            self?.onChange?()
        })
        observations.append(view.observe(\.estimatedProgress, options: metadata) { [weak self] view, _ in
            self?.onProgress?(view.estimatedProgress)
        })
    }

    static func makeConfiguration() -> WKWebViewConfiguration {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.preferences.isElementFullscreenEnabled = true
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        // Warm media playback start, no click-to-play dance.
        config.mediaTypesRequiringUserActionForPlayback = []
        // WebKit's stock user agent has no "Version/… Safari/…" token, and sites
        // sniff for it: ABCmouse serves an empty body and YouTube Kids answers
        // with "please get a parent to update your browser". Appending the Safari
        // tokens fixes those while keeping the same engine underneath. The value
        // is appended to WebKit's default desktop string, giving a normal Safari UA.
        config.applicationNameForUserAgent = "Version/17.4 Safari/605.1.15"
        return config
    }

    // MARK: - Navigation

    func prepare(url: URL?) {
        guard let url else { return }
        deferredURL = url
        pageURL = url
    }

    /// Loads the deferred URL if the tab has never been loaded (session restore).
    func activate() {
        guard !hasLoaded, let deferredURL else { return }
        hasLoaded = true
        load(deferredURL)
    }

    func load(_ url: URL) {
        deferredURL = nil
        pageURL = url
        hasLoaded = true
        webView.load(URLRequest(url: url,
                                cachePolicy: .useProtocolCachePolicy,
                                timeoutInterval: 30))
    }

    func goBack() {
        guard let liveWebView, liveWebView.canGoBack else { return }
        liveWebView.goBack()
    }

    func goForward() {
        guard let liveWebView, liveWebView.canGoForward else { return }
        liveWebView.goForward()
    }

    func reload() {
        if let liveWebView, liveWebView.url != nil {
            liveWebView.reload()
        } else if let pageURL {
            load(pageURL)
        }
    }

    func stop() {
        liveWebView?.stopLoading()
    }

    var zoom: CGFloat { liveWebView?.pageZoom ?? PageZoom.value }

    func setZoom(_ value: CGFloat) {
        liveWebView?.pageZoom = value
    }

    func shutdown() {
        observations.forEach { $0.invalidate() }
        observations.removeAll()
        liveWebView?.stopLoading()
        liveWebView?.navigationDelegate = nil
        liveWebView?.uiDelegate = nil
        liveWebView?.removeFromSuperview()
        liveWebView = nil
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if navigationAction.shouldPerformDownload {
            decisionHandler(.download)
            return
        }
        if let url = navigationAction.request.url,
           let scheme = url.scheme?.lowercased(),
           ["mailto", "tel", "facetime", "sms"].contains(scheme) {
            NSWorkspace.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        decisionHandler(navigationResponse.canShowMIMEType ? .allow : .download)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        onChange?()
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        onChange?()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        pageURL = webView.url
        pageTitle = webView.title ?? ""
        HistoryStore.shared.record(url: webView.url, title: pageTitle)
        onChange?()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        let nsError = error as NSError
        guard nsError.code != NSURLErrorCancelled else { return }
        onFailure?(error.localizedDescription)
        onChange?()
    }

    func webView(_ webView: WKWebView,
                 didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        let nsError = error as NSError
        // -999: navigation cancelled because another started. Not a failure.
        guard nsError.code != NSURLErrorCancelled else { return }
        onFailure?(error.localizedDescription)
        onChange?()
    }

    // MARK: - WKUIDelegate

    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url {
            onNewWindow?(url)
        }
        return nil
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "OK")
        if let window = webView.window {
            alert.beginSheetModal(for: window) { _ in completionHandler() }
        } else {
            alert.runModal()
            completionHandler()
        }
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (Bool) -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        if let window = webView.window {
            alert.beginSheetModal(for: window) { response in
                completionHandler(response == .alertFirstButtonReturn)
            }
        } else {
            completionHandler(alert.runModal() == .alertFirstButtonReturn)
        }
    }

    // MARK: - Downloads

    func download(_ download: WKDownload,
                  decideDestinationUsing response: URLResponse,
                  suggestedFilename: String,
                  completionHandler: @escaping (URL?) -> Void) {
        let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let name = suggestedFilename.isEmpty ? "download" : suggestedFilename
        var destination = folder.appendingPathComponent(name)
        var counter = 2
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        while FileManager.default.fileExists(atPath: destination.path) {
            let candidate = ext.isEmpty ? "\(base) \(counter)" : "\(base) \(counter).\(ext)"
            destination = folder.appendingPathComponent(candidate)
            counter += 1
        }
        downloadDestinations[ObjectIdentifier(download)] = destination
        completionHandler(destination)
    }

    func downloadDidFinish(_ download: WKDownload) {
        if let destination = downloadDestinations.removeValue(forKey: ObjectIdentifier(download)) {
            NSWorkspace.shared.activateFileViewerSelecting([destination])
        }
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        downloadDestinations.removeValue(forKey: ObjectIdentifier(download))
    }
}

// MARK: - Zoom

/// Browser-wide page zoom, applied to every web view as it is created.
enum PageZoom {
    private static let key = "page.zoom"

    static var value: CGFloat {
        get {
            let stored = UserDefaults.standard.double(forKey: key)
            return stored == 0 ? 1 : CGFloat(stored)
        }
        set { UserDefaults.standard.set(Double(newValue), forKey: key) }
    }
}
