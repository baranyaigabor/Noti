import Foundation

/// Downloads a card's image for the banner thumbnail (docs/CONTRACT-RICH.md, sections 1 and 8).
///
/// Limits, all enforced: `https` only (also on redirects), an ephemeral session with no cookies and no credentials,
/// image content types only (JPEG, PNG, GIF), at most 5 MB, and 8 s in total. Every failure gives nil.
/// The caller then delivers the notification without an image.
enum CardImageLoader {
    static let maxBytes = 5 * 1024 * 1024
    static let totalTimeout: Duration = .seconds(8)

    private static let fileExtensions = ["image/jpeg": "jpg", "image/png": "png", "image/gif": "gif"]

    /// A file in the temporary directory with the image, or nil. Never throws, never runs longer than `totalTimeout`.
    static func file(for url: URL) async -> URL? {
        guard url.scheme?.lowercased() == "https" else { return nil }
        return await withTaskGroup(of: URL?.self) { group in
            group.addTask { await download(url) }
            group.addTask {
                try? await Task.sleep(for: totalTimeout)
                return nil
            }
            // The first answer wins. A timeout cancels the download, and a finished download cancels the timer.
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    private static func download(_ url: URL) async -> URL? {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 8
        let session = URLSession(configuration: configuration, delegate: HTTPSOnlyRedirects(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        do {
            var request = URLRequest(url: url)
            request.httpShouldHandleCookies = false
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let fileExtension = fileExtension(for: http.value(forHTTPHeaderField: "Content-Type")),
                  http.expectedContentLength <= Int64(maxBytes)
            else { return nil }

            var data = Data()
            for try await byte in bytes {
                data.append(byte)
                if data.count > maxBytes { return nil }
            }
            guard !data.isEmpty else { return nil }

            let target = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(fileExtension)
            try data.write(to: target, options: .atomic)
            return target
        } catch {
            return nil
        }
    }

    /// `image/png; charset=...` gives `png`. Anything that is not one of the three image types gives nil.
    static func fileExtension(for contentType: String?) -> String? {
        guard let contentType else { return nil }
        let mediaType = contentType.split(separator: ";", maxSplits: 1).first
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        return mediaType.flatMap { fileExtensions[$0] }
    }
}

/// Follows a redirect only when it stays on https. Anything else ends the download.
private final class HTTPSOnlyRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        let isHTTPS = request.url?.scheme?.lowercased() == "https"
        completionHandler(isHTTPS ? request : nil)
    }
}
