import Foundation
import PocketMeshCore

/// Runs conformance fixtures: every `<name>.pmesh` against its `<name>.expected.json`, in the folder and in its
/// `invalid` folder.
public struct Conformance: Sendable {
    public struct Result: Sendable {
        public let name: String
        /// Nil when the fixture passed.
        public let failure: String?
        /// What the core made of the file.
        public let detail: String
    }

    public let results: [Result]

    public var failures: [Result] { results.filter { $0.failure != nil } }
    /// An empty folder is a mistake, not a pass.
    public var passed: Bool { !results.isEmpty && failures.isEmpty }

    public init(directory: URL) throws {
        var names: Set<String> = []
        for folder in ["", "invalid/"] {
            let url = directory.appendingPathComponent(folder)
            if !folder.isEmpty && !FileManager.default.fileExists(atPath: url.path) { continue }
            for file in try FileManager.default.contentsOfDirectory(atPath: url.path) {
                // Either half counts, so a fixture with a missing half fails instead of vanishing.
                for ending in [".pmesh", ".expected.json"] where file.hasSuffix(ending) {
                    names.insert(folder + file.dropLast(ending.count))
                }
            }
        }
        results = names.sorted().map { name in
            do {
                let (failure, detail) = try Conformance.check(name, in: directory)
                return Result(name: name, failure: failure, detail: detail)
            } catch {
                return Result(name: name, failure: "\(error)", detail: "")
            }
        }
    }

    private static let known = [
        "level", "vertices", "edges", "faces", "closed", "volume", "area", "bbox", "error",
    ]

    private static func check(_ name: String, in directory: URL) throws -> (failure: String?, detail: String) {
        func bytes(_ ending: String) throws -> [UInt8] {
            Array(try Data(contentsOf: directory.appendingPathComponent(name + ending)))
        }
        guard let expected = try JSON(parsing: try bytes(".expected.json")).object else {
            return ("the expected file is not an object", "")
        }
        let strange = expected.members.map(\.key).filter { !known.contains($0) }
        if !strange.isEmpty { return ("this runner cannot check \(strange.joined(separator: ", "))", "") }

        let file = try bytes(".pmesh")
        let document: Document
        do {
            document = try Document(parsing: file)
        } catch {
            let wanted = expected["error"]?.string
            return (wanted == InvalidDocument.code ? nil : "expected \(wanted ?? "a mesh")", "\(error)")
        }
        if let wanted = expected["error"]?.string { return ("expected \(wanted)", "accepted") }

        // Load, save, load.
        let saved = Array(document.text().utf8)
        guard try JSON(parsing: saved).hasSameValue(as: try JSON(parsing: file)) else {
            return ("saving changed the document", "")
        }
        guard try Document(parsing: saved).text() == document.text() else {
            return ("saving twice gives two results", "")
        }

        let (mesh, issues) = document.flattened()
        let got = Measures(mesh)
        var wrong: [String] = []
        for (key, count) in [("vertices", got.vertices), ("edges", got.edges), ("faces", got.faces)] {
            if let wanted = expected[key], wanted.whole != count { wrong.append("\(count) \(key)") }
        }
        if let wanted = expected["closed"], wanted.bool != got.isClosed { wrong.append("closed is \(got.isClosed)") }
        for (key, value) in [("volume", got.volume), ("area", got.area)] {
            guard let wanted = expected[key] else { continue }
            guard let wanted = wanted.double, abs(value - wanted) <= 1e-3 * abs(wanted) else {
                wrong.append("\(key) \(value)")
                continue
            }
        }
        if let box = expected["bbox"] {
            let corners = (box.array ?? []).compactMap(vector)
            if corners.count == 2, let bounds = got.bounds {
                let tolerance = 1e-3 * (corners[1] - corners[0]).length
                let gap = max(abs(bounds.min - corners[0]).max(), abs(bounds.max - corners[1]).max())
                if !(gap <= tolerance) { wrong.append("bounding box \(bounds.min) to \(bounds.max)") }
            } else {
                wrong.append("no bounding box to compare")
            }
        }
        var detail = "\(got.vertices) vertices, \(got.edges) edges, \(got.faces) faces, "
        detail += got.isClosed ? "closed, volume \(got.volume)" : "open"
        detail += ", area \(got.area)"
        return (wrong.isEmpty ? nil : wrong.joined(separator: ", "), ([detail] + issues).joined(separator: "; "))
    }

    private static func abs(_ v: Vec3) -> Vec3 { Vec3(Swift.abs(v.x), Swift.abs(v.y), Swift.abs(v.z)) }
    private static func abs(_ v: Double) -> Double { Swift.abs(v) }

    private static func vector(_ value: JSON) -> Vec3? {
        guard let c = value.array?.compactMap(\.double), c.count == 3 else { return nil }
        return Vec3(c[0], c[1], c[2])
    }

    /// `POCKETCAD_MESH_FIXTURES` if it is set, else the fixtures of the pocketcad repository around `package`.
    public static func sharedFixtures(package: URL) -> URL {
        if let path = ProcessInfo.processInfo.environment["POCKETCAD_MESH_FIXTURES"], !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        return package.deletingLastPathComponent().appendingPathComponent("fixtures/mesh")
    }
}
