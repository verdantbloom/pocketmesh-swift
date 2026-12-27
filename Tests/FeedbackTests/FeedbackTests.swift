import Foundation
import Testing

@testable import Feedback

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Nothing here may reach the real service, so this origin does not exist.
private let app = FeedbackApp(id: "test-app", origin: "https://feedback.invalid")

private func jpeg(_ size: Int) -> Data { Data([0xFF, 0xD8, 0xFF]) + Data(count: size - 3) }

private func makeReport(_ text: String = "It works", kind: FeedbackReport.Kind? = .bug, picture: Data? = nil)
    -> FeedbackReport?
{
    FeedbackReport(
        app: app, text: text, kind: kind, title: "test", version: "0.1 (1)", viewport: "402x874 @3",
        system: "iOS 26.0, iPhone18,3", state: ["triangles": .count(12), "error": .text("Oh")], picture: picture,
        time: Date(timeIntervalSince1970: 0))
}

/// A folder of its own that is removed afterwards.
private func withFolder(_ test: (URL) async throws -> Void) async throws {
    let parent = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: parent) }
    try await test(parent.appendingPathComponent("Feedback"))
}

/// Answers with one status, or with none like a phone without a network, and remembers what it got.
private actor Service {
    private var status: Int?
    private(set) var reports: [FeedbackReport] = []

    init(_ status: Int?) { self.status = status }

    func set(_ status: Int?) { self.status = status }

    func post(_ request: URLRequest) throws -> Int {
        guard let status else { throw URLError(.notConnectedToInternet) }
        reports.append(try JSONDecoder().decode(FeedbackReport.self, from: request.httpBody ?? Data()))
        return status
    }
}

private func sender(_ service: Service, _ folder: URL) -> FeedbackSender {
    FeedbackSender(app: app, folder: folder) { try await service.post($0) }
}

@Suite struct ReportTests {
    @Test func theRequestIsWhatTheServiceWants() throws {
        let report = try #require(makeReport("  Zoé 🙂\nline two  ", picture: jpeg(9)))
        let request = try FeedbackSender.request(for: report, to: app)
        #expect(request.url?.absoluteString == "https://feedback.invalid/api/feedback")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(request.value(forHTTPHeaderField: "Origin") == "https://feedback.invalid")

        let body = try #require(request.httpBody)
        let json = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        let fields = "app id text chip title version viewport userAgent time state image"
        #expect(Set(json.keys) == Set(fields.split(separator: " ").map(String.init)))
        #expect(json["app"] as? String == "test-app")
        #expect(json["text"] as? String == "Zoé 🙂\nline two")
        #expect(json["chip"] as? String == "bug")
        #expect(json["time"] as? String == "1970-01-01T00:00:00Z")
        #expect(json["image"] as? String == "data:image/jpeg;base64,/9j/AAAAAAAA")
        let state = try #require(json["state"] as? [String: Any])
        #expect(state["triangles"] as? Int == 12)
        #expect(state["error"] as? String == "Oh")
    }

    @Test func idsAreSixteenHexDigitsAndDiffer() {
        let ids = (0..<500).compactMap { _ in makeReport()?.id }
        #expect(Set(ids).count == 500)
        #expect(ids.allSatisfy { $0.utf8.count == 16 && $0.allSatisfy { "0123456789abcdef".contains($0) } })
    }

    @Test func withoutAPictureThereIsNoImage() throws {
        let body = try #require(try makeReport()?.body())
        #expect(!String(decoding: body, as: UTF8.self).contains("image"))
    }

    @Test func onlyJPEGsThatFitAreTaken() {
        #expect(makeReport(picture: Data("png".utf8))?.image == nil)
        #expect(makeReport(picture: jpeg(FeedbackReport.maxPicture + 1))?.image == nil)
        #expect(makeReport(picture: jpeg(FeedbackReport.maxPicture))?.image != nil)
    }

    @Test func theLargestReportFitsTheService() throws {
        let text = String(repeating: "\u{1}", count: 5000)
        let body = try #require(try makeReport(text, picture: jpeg(FeedbackReport.maxPicture))?.body())
        #expect(body.count < 2 << 20)
    }

    @Test func needsWordsOrAKind() {
        #expect(makeReport(" \n ", kind: nil) == nil)
        #expect(makeReport(" \n ", kind: .love)?.text == "")
        #expect(makeReport("Hi", kind: nil)?.chip == "")
    }

    @Test func longTextIsCutBetweenCharacters() {
        #expect(FeedbackReport.clipped(String(repeating: "a", count: 4000)).count == 4000)
        #expect(FeedbackReport.clipped(String(repeating: "a", count: 4001)).count == 4000)
        // Seven code points each, so 571 fit.
        let family = "👨‍👩‍👧‍👦"
        #expect(FeedbackReport.clipped(String(repeating: family, count: 600)) == String(repeating: family, count: 571))
    }

    @Test func picturesGetSmallerUntilTheyFit() {
        var tried: [Double] = []
        let picture = FeedbackReport.smallEnough { quality in
            tried.append(quality)
            return jpeg(quality > 0.5 ? 1_000_000 : 500_000)
        }
        #expect(picture?.count == 500_000)
        #expect(tried == [0.85, 0.65, 0.45])
        #expect(FeedbackReport.smallEnough { _ in jpeg(1_000_000) } == nil)
        #expect(FeedbackReport.smallEnough { _ in nil } == nil)
    }

    @Test(arguments: [
        ("The file “my “secret” part.pcad” couldn’t be opened.", "The file \"…\" couldn’t be opened."),
        ("Feature \"lid\" needs \"x\" to be greater than 0.", "Feature \"…\" needs \"…\" to be greater than 0."),
        ("Cannot read /private/my part.pcad now", "Cannot read …"),
        ("An odd \"quote", "An odd \"…"),
        ("This file is larger than 16 MB.", "This file is larger than 16 MB."),
    ])
    func errorsLoseTheirNames(message: String, expected: String) {
        #expect(FeedbackReport.withoutNames(message) == expected)
    }
}

private struct Case: Sendable {
    let status: Int?
    let outcome: FeedbackSender.Outcome
    let left: Int
}

@Suite struct SenderTests {
    @Test(arguments: [
        Case(status: 200, outcome: .sent, left: 0),
        Case(status: 400, outcome: .refused, left: 0),
        Case(status: 413, outcome: .refused, left: 0),
        Case(status: 429, outcome: .saved, left: 1),
        Case(status: 503, outcome: .saved, left: 1),
        Case(status: 302, outcome: .saved, left: 1),
        Case(status: 404, outcome: .saved, left: 1),
        Case(status: nil, outcome: .saved, left: 1),
    ])
    private func answers(_ expected: Case) async throws {
        try await withFolder { folder in
            let outcome = await sender(Service(expected.status), folder).send(try #require(makeReport()))
            #expect(outcome == expected.outcome)
            #expect(FeedbackQueue(folder: folder).files().count == expected.left)
        }
    }

    @Test func waitingReportsGoLaterWithTheSameID() async throws {
        try await withFolder { folder in
            let service = Service(nil)
            let first = try #require(makeReport("one", picture: jpeg(100)))
            let second = try #require(makeReport("two"))
            #expect(await sender(service, folder).send(first) == .saved)
            try await Task.sleep(for: .milliseconds(5))
            #expect(await sender(service, folder).send(second) == .saved)

            // A new sender each time, as when the app is opened again. First still without a network, then
            // with a busy service, then all is well.
            await sender(service, folder).sendWaiting()
            await service.set(503)
            await sender(service, folder).sendWaiting()
            #expect(await service.reports == [first])
            await service.set(200)
            await sender(service, folder).sendWaiting()
            #expect(await service.reports == [first, first, second])
            await sender(service, folder).sendWaiting()
            #expect(await service.reports.count == 3)
        }
    }

    @Test func refusedAndDamagedReportsDoNotBlockTheRest() async throws {
        try await withFolder { folder in
            let queue = FeedbackQueue(folder: folder)
            _ = try queue.add(try #require(makeReport()), at: Date(timeIntervalSince1970: 1))
            try Data("{".utf8).write(to: folder.appendingPathComponent("000-broken.json"))
            _ = try queue.add(try #require(makeReport()), at: Date(timeIntervalSince1970: 2))
            let service = Service(400)
            await sender(service, folder).sendWaiting()
            #expect(await service.reports.count == 2)
            #expect(queue.files().isEmpty)
        }
    }

    @Test func aReportThatIsUnderwayIsNotSentTwice() async throws {
        try await withFolder { folder in
            let service = Service(200)
            let (arrived, arrive) = AsyncStream<Void>.makeStream()
            let (released, release) = AsyncStream<Void>.makeStream()
            let sender = FeedbackSender(app: app, folder: folder) { request in
                arrive.yield()
                for await _ in released { break }
                return try await service.post(request)
            }
            let report = try #require(makeReport())
            async let outcome = sender.send(report)
            for await _ in arrived { break }
            await sender.sendWaiting()
            release.yield()
            #expect(await outcome == .sent)
            #expect(await service.reports.count == 1)
        }
    }

    @Test func saysSoWhenNothingCanBeSaved() async throws {
        try await withFolder { folder in
            // A file where the folder should be.
            let parent = folder.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            try Data().write(to: folder)
            let message = try #require(makeReport())
            #expect(await sender(Service(nil), folder).send(message) == .lost)
            #expect(await sender(Service(200), folder).send(message) == .sent)
        }
    }

    @Test func aClosedPortMeansLater() async throws {
        try await withFolder { folder in
            let closed = FeedbackApp(
                id: app.id, origin: app.origin, endpoint: URL(string: "http://127.0.0.1:1/api/feedback"))
            let message = try #require(makeReport())
            #expect(await FeedbackSender(app: closed, folder: folder).send(message) == .saved)
        }
    }

    static let local = ProcessInfo.processInfo.environment["FEEDBACK_TEST_ENDPOINT"].flatMap { URL(string: $0) }

    /// For a real feedback-intake on this machine that has no token: set FEEDBACK_TEST_ENDPOINT to
    /// http://127.0.0.1:<port>/api/feedback. It must know the app "test-app" with origin https://feedback.invalid.
    @Test(.enabled(if: local?.host == "127.0.0.1")) func aLocalServiceTakesIt() async throws {
        try await withFolder { folder in
            let local = FeedbackApp(id: app.id, origin: app.origin, endpoint: SenderTests.local)
            let sender = FeedbackSender(app: local, folder: folder)
            for picture in [jpeg(FeedbackReport.maxPicture), nil] {
                let report = try #require(makeReport("local “test” 🙂", kind: FeedbackReport.Kind.slow, picture: picture))
                #expect(await sender.send(report) == .sent)
                #expect(await sender.send(report) == .sent)
            }
        }
    }
}

@Suite struct QueueTests {
    @Test func keepsTheNewestReports() async throws {
        try await withFolder { folder in
            let queue = FeedbackQueue(folder: folder)
            for i in 1...15 {
                _ = try queue.add(try #require(makeReport("\(i)")), at: Date(timeIntervalSince1970: Double(i)))
            }
            #expect(queue.files().compactMap { queue.read($0)?.text } == (6...15).map(String.init))
            // The newest is kept even when the clock was turned back.
            _ = try queue.add(try #require(makeReport("late")), at: Date(timeIntervalSince1970: 0))
            #expect(queue.files().compactMap { queue.read($0)?.text } == ["late"] + (7...15).map(String.init))
        }
    }

    @Test func dropsTheOldestPicturesWhenFull() async throws {
        try await withFolder { folder in
            let queue = FeedbackQueue(folder: folder)
            let picture = jpeg(FeedbackReport.maxPicture)
            for i in 1...6 {
                let report = try #require(makeReport("\(i)", picture: picture))
                _ = try queue.add(report, at: Date(timeIntervalSince1970: Double(i)))
            }
            let reports = queue.files().compactMap(queue.read)
            #expect(reports.map(\.text) == (1...6).map(String.init))
            #expect(reports.map { $0.image != nil } == [false, false, false, true, true, true])
            let bytes = try queue.files().map { try Data(contentsOf: $0).count }.reduce(0, +)
            #expect(bytes <= FeedbackQueue.maxBytes)
        }
    }

    #if canImport(Darwin)
        @Test func isNotBackedUp() async throws {
            try await withFolder { folder in
                _ = try FeedbackQueue(folder: folder).add(try #require(makeReport()))
                let values = try URL(fileURLWithPath: folder.path).resourceValues(forKeys: [.isExcludedFromBackupKey])
                #expect(values.isExcludedFromBackup == true)
            }
        }
    #endif
}
