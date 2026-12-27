import Foundation

/// Which app the feedback is about, and where it goes. All that differs between apps.
public struct FeedbackApp: Sendable {
    /// The name the feedback service knows the app by.
    public let id: String
    /// The service answers only requests that name this origin.
    public let origin: String
    public let endpoint: URL

    /// `endpoint` is only for tests, which must never reach the real service: that makes a public issue.
    public init(id: String, origin: String, endpoint: URL? = nil) {
        self.id = id
        self.origin = origin
        self.endpoint = endpoint ?? URL(string: origin + "/api/feedback")!
    }
}

/// One message, as the service wants it.
public struct FeedbackReport: Codable, Equatable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case bug, idea, love, confusing, slow
    }

    /// Something small about the app at that moment: a count or a short text.
    public enum Fact: Codable, Equatable, Sendable {
        case count(Int)
        case text(String)

        public init(from decoder: Decoder) throws {
            let value = try decoder.singleValueContainer()
            if let count = try? value.decode(Int.self) {
                self = .count(count)
            } else {
                self = .text(try value.decode(String.self))
            }
        }

        public func encode(to encoder: Encoder) throws {
            var value = encoder.singleValueContainer()
            switch self {
            case .count(let count): try value.encode(count)
            case .text(let text): try value.encode(text)
            }
        }
    }

    public static let maxText = 4000
    public static let maxPicture = 780 * 1024

    public let app: String
    /// Stays the same when a report is sent again, so that the service keeps it only once.
    public let id: String
    public let text: String
    public let chip: String
    public let title: String
    public let version: String
    public let viewport: String
    public let userAgent: String
    public let time: String
    public let state: [String: Fact]
    /// A JPEG as a data URL. Left out of the request when nil.
    public internal(set) var image: String?

    /// Nil when there is nothing to say: no words and no kind.
    public init?(
        app: FeedbackApp, text: String, kind: Kind?, title: String, version: String, viewport: String,
        system: String, state: [String: Fact], picture: Data?, time: Date = Date()
    ) {
        let text = FeedbackReport.clipped(text.trimmingCharacters(in: .whitespacesAndNewlines))
        if text.isEmpty && kind == nil { return nil }
        self.app = app.id
        let random = String(UInt64.random(in: .min ... .max), radix: 16)
        id = String(repeating: "0", count: 16 - random.count) + random
        self.text = text
        chip = kind?.rawValue ?? ""
        self.title = title
        self.version = version
        self.viewport = viewport
        userAgent = system
        self.time = time.formatted(.iso8601)
        self.state = state
        if let picture, picture.count <= FeedbackReport.maxPicture, picture.starts(with: [0xFF, 0xD8, 0xFF]) {
            image = "data:image/jpeg;base64," + picture.base64EncodedString()
        }
    }

    /// The longest start of `text` that the service keeps whole. It counts Unicode code points.
    public static func clipped(_ text: String) -> String {
        if text.unicodeScalars.count <= maxText { return text }
        var end = text.startIndex
        var count = 0
        while end < text.endIndex {
            count += text[end].unicodeScalars.count
            if count > maxText { break }
            end = text.index(after: end)
        }
        return String(text[..<end])
    }

    /// The best JPEG that is small enough. `encode` gets a quality from 0 to 1.
    public static func smallEnough(_ encode: (Double) -> Data?) -> Data? {
        for quality in [0.85, 0.65, 0.45, 0.25] {
            if let picture = encode(quality), picture.count <= maxPicture { return picture }
        }
        return nil
    }

    /// An error message without names of files or of things in the document: whatever is in quotes, and paths.
    public static func withoutNames(_ message: String) -> String {
        var text = message
        // A file name may hold quotes itself, so everything from the first to the last curly one goes.
        if let open = text.firstIndex(of: "“"), let close = text.lastIndex(of: "”"), open < close {
            text.replaceSubrange(open...close, with: "\"…\"")
        }
        let parts = text.split(separator: "\"", omittingEmptySubsequences: false)
        text = parts.enumerated().map { $0.offset % 2 == 1 ? "…" : String($0.element) }.joined(separator: "\"")
        if let slash = text.firstIndex(of: "/") {
            // A path may hold spaces, so there is no telling where it ends.
            text = text[..<slash] + "…"
        }
        return text
    }

    func body() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}
