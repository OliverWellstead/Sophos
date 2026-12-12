import AppKit

/// Visited pages, kept in memory and written back on a debounce so typing never
/// touches the disk.
final class HistoryStore {

    struct Entry: Codable {
        var url: String
        var title: String
        var visits: Int
        var last: Date
    }

    static let shared = HistoryStore()

    private(set) var entries: [Entry] = []
    private let key = "history.v1"
    private let limit = 600
    private var saveWork: DispatchWorkItem?

    /// Lowercased UTF-8 copies of every entry's url, title and host. Matching
    /// runs on each keystroke, and both lowercasing and `String.contains` cost
    /// real time at 600 entries: built once per history change and scanned as
    /// bytes, the whole query is ~0.15 ms instead of ~2 ms.
    private struct Searchable {
        let url: [UInt8]
        let title: [UInt8]
        let host: [UInt8]
    }
    private var searchable: [Searchable]?

    private init() {
        load()
    }

    func record(url: URL?, title: String) {
        guard let url else { return }
        let absolute = url.absoluteString
        guard url.scheme == "http" || url.scheme == "https" || url.scheme == "file" else { return }

        searchable = nil

        if let index = entries.firstIndex(where: { $0.url == absolute }) {
            entries[index].visits += 1
            entries[index].last = Date()
            if !title.isEmpty { entries[index].title = title }
            let entry = entries.remove(at: index)
            entries.insert(entry, at: 0)
        } else {
            entries.insert(Entry(url: absolute, title: title, visits: 1, last: Date()), at: 0)
            if entries.count > limit { entries.removeLast(entries.count - limit) }
        }
        scheduleSave()
    }

    func matches(_ query: String, limit: Int = 5) -> [Entry] {
        let q = query.trimmingCharacters(in: .whitespaces)
            .lowercased()
            .precomposedStringWithCanonicalMapping
        guard !q.isEmpty else { return [] }

        let needle = Array(q.utf8)
        let httpsPrefix = Array("https://".utf8) + needle
        let httpPrefix = Array("http://".utf8) + needle
        let slashes = Array("//".utf8) + needle

        let index = searchableIndex()
        var scored: [(Entry, Int)] = []
        for (i, entry) in entries.enumerated() {
            let lowered = index[i]

            var score = 0
            if hasPrefixBytes(lowered.host, needle) { score = 120 }
            else if hasPrefixBytes(lowered.url, httpsPrefix) || hasPrefixBytes(lowered.url, httpPrefix) { score = 110 }
            else if containsBytes(lowered.url, slashes) { score = 95 }
            if hasPrefixBytes(lowered.title, needle) { score = max(score, 90) }
            else if containsBytes(lowered.title, needle) { score = max(score, 55) }
            if score == 0 && containsBytes(lowered.url, needle) { score = 35 }

            guard score > 0 else { continue }
            score += min(entry.visits, 15)
            scored.append((entry, score))
        }

        scored.sort { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
            return lhs.0.last > rhs.0.last
        }

        var seen = Set<String>()
        var result: [Entry] = []
        for (entry, _) in scored where !seen.contains(entry.url) {
            seen.insert(entry.url)
            result.append(entry)
            if result.count == limit { break }
        }
        return result
    }

    func suggestions(for text: String, engine: SearchEngine, limit: Int = 6) -> [Suggestion] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var items: [Suggestion] = []

        if let url = AddressResolver.directURL(trimmed) {
            items.append(Suggestion(kind: .url,
                                    title: trimmed,
                                    subtitle: "Open address",
                                    url: url,
                                    isSearch: false))
        }

        for entry in matches(trimmed, limit: 4) {
            let host = URL(string: entry.url)?.host ?? entry.url
            let title = entry.title.isEmpty ? host : entry.title
            items.append(Suggestion(kind: .history,
                                    title: title,
                                    subtitle: entry.url,
                                    url: URL(string: entry.url),
                                    isSearch: false))
        }

        if let url = engine.searchURL(for: trimmed) {
            items.append(Suggestion(kind: .search,
                                    title: trimmed,
                                    subtitle: "Search with \(engine.name)",
                                    url: url,
                                    isSearch: true))
        }

        return Array(items.prefix(limit))
    }

    private func searchableIndex() -> [Searchable] {
        if let searchable { return searchable }
        let built = entries.map { entry -> Searchable in
            Searchable(url: Array(entry.url.lowercased().utf8),
                       title: Array(entry.title.lowercased().utf8),
                       host: Array((URL(string: entry.url)?.host?.lowercased() ?? "").utf8))
        }
        searchable = built
        return built
    }

    func clear() {
        entries.removeAll()
        searchable = nil
        save()
    }

    private func scheduleSave() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.save() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }

    func save() {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([Entry].self, from: data) else { return }
        entries = decoded
        searchable = nil
    }
}

// MARK: - Byte matching

/// Substring search over UTF-8 bytes. Any valid UTF-8 needle can only match on
/// a code-point boundary, so this agrees with the string version for everything
/// a user can type, at a fraction of the cost.
@inline(__always)
private func hasPrefixBytes(_ haystack: [UInt8], _ needle: [UInt8]) -> Bool {
    guard needle.count <= haystack.count else { return false }
    return haystack.withUnsafeBufferPointer { hay in
        needle.withUnsafeBufferPointer { needle in
            for i in 0..<needle.count where hay[i] != needle[i] { return false }
            return true
        }
    }
}

@inline(__always)
private func containsBytes(_ haystack: [UInt8], _ needle: [UInt8]) -> Bool {
    let count = needle.count
    guard count > 0, haystack.count >= count else { return false }
    return haystack.withUnsafeBufferPointer { hay in
        needle.withUnsafeBufferPointer { needle in
            let first = needle[0]
            let last = hay.count - count
            var start = 0
            while start <= last {
                if hay[start] == first {
                    var offset = 1
                    while offset < count, hay[start + offset] == needle[offset] { offset += 1 }
                    if offset == count { return true }
                }
                start += 1
            }
            return false
        }
    }
}

// MARK: - Suggestions

struct Suggestion {
    enum Kind { case url, history, search }
    var kind: Kind
    var title: String
    var subtitle: String
    var url: URL?
    var isSearch: Bool
}
