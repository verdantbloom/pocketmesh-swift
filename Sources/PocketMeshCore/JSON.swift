/// A JSON value that keeps what Foundation's reader loses: member order and the exact text of numbers.
public enum JSON: Equatable, Sendable {
    case null
    case bool(Bool)
    /// The number as written. It always follows the JSON grammar.
    case number(String)
    case string(String)
    case array([JSON])
    case object(JSONObject)

    public init(_ value: Double) { self = .number(JSON.text(of: value)) }

    init(_ value: Int) { self = .number(String(value)) }

    init(_ value: Vec3) { self = .array([JSON(value.x), JSON(value.y), JSON(value.z)]) }

    /// Nil unless this is a number. Overflow gives an infinity.
    public var double: Double? {
        guard case .number(let text) = self else { return nil }
        return Double(text)
    }

    /// Nil unless this is a whole number. "2.0" and "2e0" are whole too.
    public var whole: Int? {
        guard case .number(let text) = self else { return nil }
        return Int(text) ?? Double(text).flatMap { Int(exactly: $0) }
    }

    public var bool: Bool? {
        guard case .bool(let b) = self else { return nil }
        return b
    }

    public var array: [JSON]? {
        guard case .array(let items) = self else { return nil }
        return items
    }

    public var object: JSONObject? {
        guard case .object(let object) = self else { return nil }
        return object
    }

    public var string: String? {
        guard case .string(let s) = self else { return nil }
        return s
    }

    /// The shortest text that reads back to the same double. `value` must be finite.
    static func text(of value: Double) -> String {
        precondition(value.isFinite, "JSON has no text for \(value)")
        if value == 0 { return value.sign == .minus ? "-0" : "0" }
        if abs(value) < 1e15, let whole = Int64(exactly: value) { return String(whole) }
        return "\(value)"
    }
}

public struct JSONObject: Equatable, Sendable {
    public struct Member: Equatable, Sendable {
        public var key: String
        public var value: JSON
    }

    public private(set) var members: [Member] = []

    public init() {}

    public subscript(key: String) -> JSON? {
        members.first { $0.key == key }?.value
    }

    public mutating func append(_ key: String, _ value: JSON) {
        members.append(Member(key: key, value: value))
    }

    fileprivate mutating func replace(at index: Int, with value: JSON) {
        members[index].value = value
    }

    /// Changes the member in its place, or adds it at the end. Nil removes it.
    mutating func set(_ key: String, _ value: JSON?) {
        let place = members.firstIndex { $0.key == key }
        switch (place, value) {
        case (let place?, let value?): replace(at: place, with: value)
        case (let place?, nil): members.remove(at: place)
        case (nil, let value?): append(key, value)
        case (nil, nil): break
        }
    }
}

extension JSON {
    /// Do both hold the same data? The order of members and the way numbers are written do not count.
    public func hasSameValue(as other: JSON) -> Bool {
        switch (self, other) {
        case (.number(let a), .number(let b)): return a == b || Double(a) == Double(b)
        case (.array(let a), .array(let b)):
            return a.count == b.count && zip(a, b).allSatisfy { $0.hasSameValue(as: $1) }
        case (.object(let a), .object(let b)):
            return a.members.count == b.members.count
                && a.members.allSatisfy { member in
                    b[member.key].map { member.value.hasSameValue(as: $0) } ?? false
                }
        default: return self == other
        }
    }
}

// MARK: - Reading

public struct JSONSyntaxError: Error, Equatable, Sendable {
    public let line: Int
    public let reason: String
}

extension JSON {
    public init(parsing bytes: [UInt8]) throws(JSONSyntaxError) {
        // Decoding repairs bad UTF-8, so the text only matches the bytes when they were valid.
        guard String(decoding: bytes, as: UTF8.self).utf8.elementsEqual(bytes) else {
            throw JSONSyntaxError(line: 1, reason: "it is not UTF-8 text")
        }
        var parser = Parser(bytes: bytes)
        self = try parser.document()
    }
}

private struct Parser {
    /// Keeps hostile files from overflowing the small stacks of background threads.
    static let maxDepth = 128

    let bytes: [UInt8]
    var at = 0

    init(bytes: [UInt8]) { self.bytes = bytes }

    mutating func document() throws(JSONSyntaxError) -> JSON {
        let result = try value(depth: 0)
        skipSpace()
        if at < bytes.count { throw error("there is extra text after the end") }
        return result
    }

    private var next: UInt8? { at < bytes.count ? bytes[at] : nil }

    private func error(_ reason: String) -> JSONSyntaxError {
        let line = 1 + bytes[..<min(at, bytes.count)].reduce(0) { $1 == UInt8(ascii: "\n") ? $0 + 1 : $0 }
        return JSONSyntaxError(line: line, reason: reason)
    }

    private mutating func skipSpace() {
        while let c = next, c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09 { at += 1 }
    }

    private mutating func take(_ c: Unicode.Scalar) -> Bool {
        guard next == UInt8(ascii: c) else { return false }
        at += 1
        return true
    }

    private mutating func value(depth: Int) throws(JSONSyntaxError) -> JSON {
        if depth > Parser.maxDepth { throw error("it is nested too deeply") }
        skipSpace()
        guard let c = next else { throw error("it ends too early") }
        switch c {
        case UInt8(ascii: "{"): return .object(try object(depth: depth))
        case UInt8(ascii: "["): return .array(try array(depth: depth))
        case UInt8(ascii: "\""): return .string(try string())
        case UInt8(ascii: "t"): return try word("true", .bool(true))
        case UInt8(ascii: "f"): return try word("false", .bool(false))
        case UInt8(ascii: "n"): return try word("null", .null)
        default: return .number(try number())
        }
    }

    private mutating func word(_ word: String, _ value: JSON) throws(JSONSyntaxError) -> JSON {
        guard bytes[at...].starts(with: word.utf8) else { throw error("a value is not valid") }
        at += word.utf8.count
        return value
    }

    private mutating func object(depth: Int) throws(JSONSyntaxError) -> JSONObject {
        at += 1
        var result = JSONObject()
        var places: [String: Int] = [:]
        skipSpace()
        if take("}") { return result }
        while true {
            skipSpace()
            guard next == UInt8(ascii: "\"") else { throw error("a name in quotes is missing") }
            let key = try string()
            skipSpace()
            guard take(":") else { throw error("a colon is missing") }
            let item = try value(depth: depth + 1)
            // A repeated name: the last one wins, as in the other pocketmesh apps.
            if let place = places[key] {
                result.replace(at: place, with: item)
            } else {
                places[key] = result.members.count
                result.append(key, item)
            }
            skipSpace()
            if take("}") { return result }
            guard take(",") else { throw error("a comma or closing brace is missing") }
        }
    }

    private mutating func array(depth: Int) throws(JSONSyntaxError) -> [JSON] {
        at += 1
        var result: [JSON] = []
        skipSpace()
        if take("]") { return result }
        while true {
            result.append(try value(depth: depth + 1))
            skipSpace()
            if take("]") { return result }
            guard take(",") else { throw error("a comma or closing bracket is missing") }
        }
    }

    private func isDigit(_ c: UInt8) -> Bool { c >= UInt8(ascii: "0") && c <= UInt8(ascii: "9") }

    private mutating func digits() throws(JSONSyntaxError) {
        let start = at
        while let c = next, isDigit(c) { at += 1 }
        if at == start { throw error("a value is not valid") }
    }

    private mutating func number() throws(JSONSyntaxError) -> String {
        let start = at
        _ = take("-")
        if take("0") {
            if let c = next, isDigit(c) { throw error("a number starts with an extra zero") }
        } else {
            try digits()
        }
        if take(".") { try digits() }
        if take("e") || take("E") {
            if !take("+") { _ = take("-") }
            try digits()
        }
        return String(decoding: bytes[start..<at], as: UTF8.self)
    }

    private mutating func string() throws(JSONSyntaxError) -> String {
        at += 1
        var out: [UInt8] = []
        while let c = next {
            at += 1
            switch c {
            case UInt8(ascii: "\""): return String(decoding: out, as: UTF8.self)
            case UInt8(ascii: "\\"): out.append(contentsOf: String(try escape()).utf8)
            case ..<0x20: throw error("a text contains a control character")
            default: out.append(c)
            }
        }
        throw error("a text has no closing quote")
    }

    private mutating func escape() throws(JSONSyntaxError) -> Unicode.Scalar {
        guard let c = next else { throw error("it ends too early") }
        at += 1
        switch c {
        case UInt8(ascii: "\""), UInt8(ascii: "\\"), UInt8(ascii: "/"): return Unicode.Scalar(c)
        case UInt8(ascii: "b"): return "\u{8}"
        case UInt8(ascii: "f"): return "\u{C}"
        case UInt8(ascii: "n"): return "\n"
        case UInt8(ascii: "r"): return "\r"
        case UInt8(ascii: "t"): return "\t"
        case UInt8(ascii: "u"): break
        default: throw error("a text contains an unknown escape")
        }
        let first = try hex4()
        guard first >= 0xD800, first < 0xDC00 else { return Unicode.Scalar(first) ?? "\u{FFFD}" }
        // The first half of a surrogate pair. A half on its own has no meaning and becomes U+FFFD.
        let mark = at
        if take("\\"), take("u") {
            let second = try hex4()
            if second >= 0xDC00, second < 0xE000 {
                return Unicode.Scalar(0x10000 + ((first - 0xD800) << 10) + (second - 0xDC00)) ?? "\u{FFFD}"
            }
        }
        at = mark
        return "\u{FFFD}"
    }

    private mutating func hex4() throws(JSONSyntaxError) -> UInt32 {
        var value: UInt32 = 0
        for _ in 0..<4 {
            guard let c = next, let digit = Character(Unicode.Scalar(c)).hexDigitValue else {
                throw error("a text contains a broken \\u escape")
            }
            value = value * 16 + UInt32(digit)
            at += 1
        }
        return value
    }
}

// MARK: - Writing

extension JSON {
    /// Two-space indentation. Lists that hold no objects and no nested lists stay on one line.
    public func formatted() -> String {
        var out = ""
        write(to: &out, indent: 0)
        return out
    }

    /// Everything on one line, without spaces.
    func compact() -> String {
        var out = ""
        writeCompact(to: &out)
        return out
    }

    private func writeCompact(to out: inout String) {
        switch self {
        case .array(let items):
            out += "["
            for (i, item) in items.enumerated() {
                if i > 0 { out += "," }
                item.writeCompact(to: &out)
            }
            out += "]"
        case .object(let object):
            out += "{"
            for (i, member) in object.members.enumerated() {
                if i > 0 { out += "," }
                JSON.quote(member.key, to: &out)
                out += ":"
                member.value.writeCompact(to: &out)
            }
            out += "}"
        default: write(to: &out, indent: 0)
        }
    }

    private var isScalar: Bool {
        switch self {
        case .array, .object: false
        default: true
        }
    }

    private func write(to out: inout String, indent: Int) {
        switch self {
        case .null: out += "null"
        case .bool(let b): out += b ? "true" : "false"
        case .number(let text): out += text
        case .string(let s): JSON.quote(s, to: &out)
        case .array(let items) where items.allSatisfy(\.isScalar):
            out += "["
            for (i, item) in items.enumerated() {
                if i > 0 { out += ", " }
                item.write(to: &out, indent: indent)
            }
            out += "]"
        case .array(let items):
            out += "["
            for (i, item) in items.enumerated() {
                JSON.newLine(first: i == 0, indent + 1, to: &out)
                item.write(to: &out, indent: indent + 1)
            }
            out += "\n" + String(repeating: "  ", count: indent) + "]"
        case .object(let object) where object.members.isEmpty: out += "{}"
        case .object(let object):
            out += "{"
            for (i, member) in object.members.enumerated() {
                JSON.newLine(first: i == 0, indent + 1, to: &out)
                JSON.quote(member.key, to: &out)
                out += ": "
                member.value.write(to: &out, indent: indent + 1)
            }
            out += "\n" + String(repeating: "  ", count: indent) + "}"
        }
    }

    private static func newLine(first: Bool, _ indent: Int, to out: inout String) {
        out += first ? "\n" : ",\n"
        out += String(repeating: "  ", count: indent)
    }

    private static func quote(_ s: String, to out: inout String) {
        out += "\""
        for c in s.unicodeScalars {
            switch c {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case _ where c.value < 0x20:
                let hex = String(c.value, radix: 16)
                out += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
            default: out.unicodeScalars.append(c)
            }
        }
        out += "\""
    }
}
