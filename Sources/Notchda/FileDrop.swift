import AppKit

private nonisolated extension NSItemProvider {
    /// The file URL this provider carries, if any.
    func loadFileURL() async -> URL? {
        await withCheckedContinuation { continuation in
            _ = loadObject(ofClass: URL.self) { url, _ in
                continuation.resume(returning: url)
            }
        }
    }
}

extension Array where Element == NSItemProvider {
    /// Every file URL the providers carry, in drop order.
    func loadFileURLs() async -> [URL] {
        var urls: [URL] = []
        for provider in self {
            if let url = await provider.loadFileURL() { urls.append(url) }
        }
        return urls
    }
}
