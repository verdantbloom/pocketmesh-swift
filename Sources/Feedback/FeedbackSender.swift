import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Sends reports, and keeps those that could not be sent for later.
public actor FeedbackSender {
    public enum Outcome: Sendable {
        case sent
        /// Not sent now. `sendWaiting` will try again.
        case saved
        /// The service does not want this report, and never will.
        case refused
        /// Not sent, and it could not be saved either.
        case lost
    }

    private enum Answer {
        case accepted, refused, later

        init(status: Int) {
            switch status {
            case 200: self = .accepted
            case 400, 413: self = .refused
            default: self = .later
            }
        }
    }

    /// Does the request and returns the HTTP status.
    typealias Post = @Sendable (URLRequest) async throws -> Int

    private let app: FeedbackApp
    private let queue: FeedbackQueue
    private let post: Post
    private var underway: Set<String> = []
    private var isSendingWaiting = false

    /// `folder` is for the app's waiting reports only.
    public init(app: FeedbackApp, folder: URL) {
        self.init(app: app, folder: folder, post: FeedbackSender.overHTTP)
    }

    init(app: FeedbackApp, folder: URL, post: @escaping Post) {
        self.app = app
        queue = FeedbackQueue(folder: folder)
        self.post = post
    }

    public func send(_ report: FeedbackReport) async -> Outcome {
        underway.insert(report.id)
        defer { underway.remove(report.id) }
        // Saved first, so that nothing is lost if the app is closed while sending.
        let file = try? queue.add(report)
        let answer = await answer(to: report)
        if answer == .later { return file == nil ? .lost : .saved }
        if let file { queue.remove(file) }
        return answer == .accepted ? .sent : .refused
    }

    /// Sends what is waiting, oldest first, until something does not get through.
    public func sendWaiting() async {
        if isSendingWaiting { return }
        isSendingWaiting = true
        defer { isSendingWaiting = false }
        for file in queue.files() {
            guard let report = queue.read(file) else {
                queue.remove(file)
                continue
            }
            if underway.contains(report.id) { continue }
            if await answer(to: report) == .later { return }
            queue.remove(file)
        }
    }

    private func answer(to report: FeedbackReport) async -> Answer {
        guard let request = try? FeedbackSender.request(for: report, to: app) else { return .refused }
        guard let status = try? await post(request) else { return .later }
        return Answer(status: status)
    }

    static func request(for report: FeedbackReport, to app: FeedbackApp) throws -> URLRequest {
        var request = URLRequest(url: app.endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(app.origin, forHTTPHeaderField: "Origin")
        request.httpBody = try report.body()
        return request
    }

    // MARK: Network

    /// Keeps no cookies and no cache.
    private static let session: URLSession = {
        let settings = URLSessionConfiguration.ephemeral
        settings.timeoutIntervalForRequest = 20
        settings.timeoutIntervalForResource = 60
        return URLSession(configuration: settings, delegate: NoRedirects(), delegateQueue: nil)
    }()

    private static let overHTTP: Post = { request in
        let (_, response) = try await session.data(for: request)
        return (response as? HTTPURLResponse)?.statusCode ?? 0
    }

    /// The report goes to the service or nowhere. Following a redirect could also make a lost report look sent.
    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }
}
