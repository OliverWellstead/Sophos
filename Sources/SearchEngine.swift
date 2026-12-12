import AppKit

// MARK: - Model

struct SearchEngine: Codable, Equatable {
    var id: String
    var name: String
    /// URL template containing `%s` where the encoded query goes.
    var template: String
    var host: String
    var brandColor: String

    func searchURL(for query: String) -> URL? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=?#+")
        let encoded = query.addingPercentEncoding(withAllowedCharacters: allowed) ?? query
        return URL(string: template.replacingOccurrences(of: "%s", with: encoded))
    }

    var url: URL? {
        URL(string: template.replacingOccurrences(of: "%s", with: "test"))
    }

    var color: NSColor { Theme.hex(brandColor) }
}

// MARK: - Store

final class SearchEngineStore {

    static let shared = SearchEngineStore()
    static let didChange = Notification.Name("SearchEngineStoreDidChange")

    static let builtins: [SearchEngine] = [
        SearchEngine(id: "google",
                     name: "Google",
                     template: "https://www.google.com/search?q=%s",
                     host: "www.google.com",
                     brandColor: "1A73E8"),
        SearchEngine(id: "duckduckgo",
                     name: "DuckDuckGo",
                     template: "https://duckduckgo.com/?q=%s",
                     host: "duckduckgo.com",
                     brandColor: "DE5833"),
        SearchEngine(id: "brave",
                     name: "Brave",
                     template: "https://search.brave.com/search?q=%s",
                     host: "search.brave.com",
                     brandColor: "FB542B"),
        SearchEngine(id: "startpage",
                     name: "Startpage",
                     template: "https://www.startpage.com/sp/search?query=%s",
                     host: "www.startpage.com",
                     brandColor: "6573FF"),
        SearchEngine(id: "kagi",
                     name: "Kagi",
                     template: "https://kagi.com/search?q=%s",
                     host: "kagi.com",
                     brandColor: "FFB319"),
        SearchEngine(id: "ecosia",
                     name: "Ecosia",
                     template: "https://www.ecosia.org/search?q=%s",
                     host: "www.ecosia.org",
                     brandColor: "0F8A5F"),
        SearchEngine(id: "bing",
                     name: "Bing",
                     template: "https://www.bing.com/search?q=%s",
                     host: "www.bing.com",
                     brandColor: "0F8C9E"),
    ]

    private let selectedKey = "searchEngine.selected"
    private let customKey = "searchEngine.custom"

    private(set) var custom: [SearchEngine] = []
    private(set) var selectedID: String

    private init() {
        let defaults = UserDefaults.standard
        selectedID = defaults.string(forKey: selectedKey) ?? Self.builtins[0].id
        if let data = defaults.data(forKey: customKey),
           let decoded = try? JSONDecoder().decode([SearchEngine].self, from: data) {
            custom = decoded
        }
        // Fall back to Google if the saved engine vanished.
        if !all.contains(where: { $0.id == selectedID }) {
            selectedID = Self.builtins[0].id
        }
    }

    var all: [SearchEngine] { Self.builtins + custom }

    var selected: SearchEngine {
        all.first(where: { $0.id == selectedID }) ?? Self.builtins[0]
    }

    func select(_ engine: SearchEngine) {
        guard engine.id != selectedID else { return }
        selectedID = engine.id
        UserDefaults.standard.set(selectedID, forKey: selectedKey)
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    func addCustom(_ engine: SearchEngine) {
        custom.append(engine)
        persistCustom()
    }

    func removeCustom(id: String) {
        custom.removeAll { $0.id == id }
        if selectedID == id { selectedID = Self.builtins[0].id }
        persistCustom()
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    private func persistCustom() {
        if let data = try? JSONEncoder().encode(custom) {
            UserDefaults.standard.set(data, forKey: customKey)
        }
    }
}

// MARK: - Address bar resolution

enum AddressResolver {

    /// Classifies free text as a URL or a search query.
    static func directURL(_ raw: String) -> URL? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        // Fully qualified URL, including about:/file:/data:.
        if let url = URL(string: text),
           let scheme = url.scheme?.lowercased(),
           ["http", "https", "file", "about", "data", "view-source"].contains(scheme) {
            return url
        }

        guard !text.contains(" ") else { return nil }

        let looksLikeHost = text.contains(".") || text.lowercased().hasPrefix("localhost")
        guard looksLikeHost else { return nil }

        let host = text.split(separator: "/").first.map(String.init) ?? text
        let isLocal = host.hasPrefix("localhost") || host.hasPrefix("127.") || host.hasPrefix("0.0.0.0")
        let candidate = (isLocal ? "http://" : "https://") + text
        guard let url = URL(string: candidate), let parsedHost = url.host, !parsedHost.isEmpty else {
            return nil
        }
        return url
    }

    static func resolve(_ raw: String, engine: SearchEngine) -> URL? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if let url = directURL(text) { return url }
        return engine.searchURL(for: text)
    }
}

// MARK: - Session persistence

enum SessionStore {

    struct Snapshot: Codable {
        var url: String
        var title: String
    }

    private static let key = "session.tabs"
    private static let restoreKey = "session.restore"

    /// Whether a launch should reopen the previous session's tabs.
    static var restoreEnabled: Bool {
        get { UserDefaults.standard.object(forKey: restoreKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: restoreKey) }
    }

    static func save(_ tabs: [Snapshot]) {
        guard let data = try? JSONEncoder().encode(tabs) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    static func load() -> [Snapshot] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let snapshots = try? JSONDecoder().decode([Snapshot].self, from: data) else {
            return []
        }
        return snapshots
    }
}
