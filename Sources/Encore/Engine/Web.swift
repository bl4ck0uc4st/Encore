import CryptoKit
import Foundation

/// Plain web requests: pages, small JSON answers and large files with progress.
enum Web {
    static let browser = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.6 Safari/605.1.15"

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 25
        configuration.httpAdditionalHeaders = ["User-Agent": browser, "Accept-Language": "en-US,en;q=0.9"]
        configuration.httpMaximumConnectionsPerHost = 6
        return URLSession(configuration: configuration)
    }()

    static func data(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw Problem(.noAnswer) }
        return (data, http)
    }

    static func get(_ url: URL) async throws -> Data {
        let (data, response) = try await data(URLRequest(url: url))
        guard (200..<300).contains(response.statusCode) else {
            throw Problem(.unknown, details: "\(url.host() ?? "The site") answered \(response.statusCode).")
        }
        return data
    }

    /// Follows a short link to where it leads.
    static func resolve(_ url: URL) async throws -> (URL, String) {
        let (data, response) = try await data(URLRequest(url: url))
        return (response.url ?? url, String(decoding: data, as: UTF8.self))
    }

    /// The newest release tag of a GitHub project, read from the address its "latest" page points to.
    static func latestTag(_ repository: String) async throws -> String {
        var request = URLRequest(url: URL(string: "https://github.com/\(repository)/releases/latest")!)
        request.httpMethod = "HEAD"
        let (_, response) = try await session.data(for: request, delegate: StayPut())
        guard let place = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Location"),
              let tag = place.components(separatedBy: "/releases/tag/").last, tag != place, !tag.isEmpty else {
            throw Problem(.noAnswer, details: "Couldn't check GitHub for \(repository).")
        }
        return tag
    }

    private final class StayPut: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hash.update(data: chunk) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// Downloads one large file to disk and reports how far it has come.
final class FileDownload: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destination: URL
    private let progress: @Sendable (Int64) -> Void
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?
    private var task: URLSessionDownloadTask?
    private var moveError: Error?

    private init(destination: URL, progress: @escaping @Sendable (Int64) -> Void) {
        self.destination = destination
        self.progress = progress
    }

    static func fetch(_ url: URL, to destination: URL, attempts: Int = 3, progress: @escaping @Sendable (Int64) -> Void) async throws {
        var last: Error = Problem(.noAnswer)
        for attempt in 1...max(1, attempts) {
            do {
                try await FileDownload(destination: destination, progress: progress).start(url)
                return
            } catch {
                try Task.checkCancellation()
                last = error
                if attempt < attempts { try await Task.sleep(for: .seconds(Double(attempt) * 1.5)) }
            }
        }
        throw last
    }

    private func start(_ url: URL) async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 45
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (waiting: CheckedContinuation<Void, Error>) in
                let download = session.downloadTask(with: url)
                lock.lock()
                continuation = waiting
                task = download
                lock.unlock()
                download.resume()
                if Task.isCancelled { download.cancel() }
            }
        } onCancel: {
            lock.lock()
            let running = task
            lock.unlock()
            running?.cancel()
        }
    }

    private func finish(_ result: Result<Void, Error>) {
        lock.lock()
        let waiting = continuation
        continuation = nil
        lock.unlock()
        waiting?.resume(with: result)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        progress(totalBytesWritten)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            moveError = Problem(.noAnswer, details: "The server answered \(status) for \(downloadTask.originalRequest?.url?.lastPathComponent ?? "a file").")
            return
        }
        do {
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: location, to: destination)
        } catch {
            moveError = error
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error = error ?? moveError { finish(.failure(error)) } else { finish(.success(())) }
    }
}
