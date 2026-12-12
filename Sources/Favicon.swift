import AppKit

/// Fetches `host/favicon.ico` off the main thread, caches by host, and fails
/// silently so tab rows always fall back to a globe glyph.
final class FaviconLoader {

    static let shared = FaviconLoader()

    private var cache: [String: NSImage] = [:]
    private var failed: Set<String> = []
    private var waiting: [String: [(NSImage?) -> Void]] = [:]

    private let session: URLSession = {
        // Uses the app's own cache directory under ~/Library/Caches.
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 8 * 1024 * 1024,
                                   diskCapacity: 64 * 1024 * 1024)
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.timeoutIntervalForRequest = 4
        config.httpMaximumConnectionsPerHost = 2
        return URLSession(configuration: config)
    }()

    func load(url: URL?, completion: @escaping (NSImage?) -> Void) {
        guard let url, let host = url.host, !host.isEmpty else { return }
        if let cached = cache[host] {
            completion(cached)
            return
        }
        if failed.contains(host) { return }

        if waiting[host] != nil {
            waiting[host]?.append(completion)
            return
        }
        waiting[host] = [completion]

        let scheme = url.scheme == "http" ? "http" : "https"
        guard let iconURL = URL(string: "\(scheme)://\(host)/favicon.ico") else { return }

        var request = URLRequest(url: iconURL, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 4)
        request.setValue("image/*", forHTTPHeaderField: "Accept")

        session.dataTask(with: request) { [weak self] data, _, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                let callbacks = self.waiting.removeValue(forKey: host) ?? []
                if let data, let image = NSImage(data: data), image.isValid, image.size.width > 0 {
                    self.cache[host] = image
                    callbacks.forEach { $0(image) }
                } else {
                    self.failed.insert(host)
                    callbacks.forEach { $0(nil) }
                }
            }
        }.resume()
    }
}
