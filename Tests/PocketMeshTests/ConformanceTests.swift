import Foundation
import PocketMeshConformance
import Testing

@testable import PocketMeshCore

let packageFolder = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
let sharedFixtures = Conformance.sharedFixtures(package: packageFolder)

func parse(_ text: String) throws -> Document { try Document(parsing: Array(text.utf8)) }

func problems(_ text: String) -> [String] {
    do {
        _ = try parse(text)
        return []
    } catch {
        return (error as? InvalidDocument)?.problems ?? ["another error"]
    }
}

func isClose(_ a: Double, _ b: Double, relative: Double = 1e-9) -> Bool {
    abs(a - b) <= relative * max(1, abs(a), abs(b))
}

func isClose(_ a: Vec3, _ b: Vec3, within: Double = 1e-9) -> Bool { (a - b).length <= within }

extension Measures {
    var counts: [Int] { [vertices, edges, faces] }
}

/// What no mesh may ever break, whatever was done to it.
func faults(_ mesh: Mesh) -> [String] {
    var out: [String] = []
    if mesh.faceSizes.reduce(0, +) != mesh.corners.count { out.append("corners and sizes differ") }
    if mesh.faceSizes.contains(where: { $0 < 3 }) { out.append("a face has fewer than 3 corners") }
    if !mesh.corners.allSatisfy(mesh.positions.indices.contains) { out.append("a corner is out of range") }
    if !mesh.positions.allSatisfy(\.isFinite) { out.append("a position is not finite") }
    if !(mesh.looseEdges ?? []).allSatisfy(mesh.positions.indices.contains) { out.append("a loose edge is out of range") }
    if let count = mesh.faceMaterial?.count, count != mesh.faceSizes.count { out.append("faceMaterial") }
    if let count = mesh.faceSmooth?.count, count != mesh.faceSizes.count { out.append("faceSmooth") }
    if let count = mesh.uv0?.count, count != mesh.corners.count { out.append("uv0") }
    if let count = mesh.color0?.count, count != mesh.corners.count { out.append("color0") }
    if let a = mesh.edgeAttributes {
        let n = a.edges.count / 2
        if [a.crease?.count, a.sharp?.count, a.seam?.count].contains(where: { $0 != nil && $0 != n }) { out.append("edgeAttrs") }
        if !a.edges.allSatisfy(mesh.positions.indices.contains) { out.append("edgeAttrs is out of range") }
        let edges = (0..<n).map { Edge(a.edges[2 * $0], a.edges[2 * $0 + 1]) }
        if zip(edges, edges.dropFirst()).contains(where: { $0 >= $1 }) { out.append("edgeAttrs is not sorted") }
    }
    if out.isEmpty {
        let t = Topology(mesh)
        for f in mesh.faceSizes.indices where Set(mesh.corners[t.corners(of: f)]).count != mesh.faceSizes[f] {
            out.append("face \(f) repeats a vertex")
        }
    }
    return out
}

/// A cube with every attribute the format knows, all values different.
func decoratedCube() -> Mesh {
    var m = Mesh.cube(size: 2)
    m.faceMaterial = [0, 1, 2, 0, 1, 2]
    m.faceSmooth = [true, false, true, true, false, true]
    m.edgeAttributes = Mesh.EdgeAttributes()
    m.edgeAttributes!.edges = [0, 1, 4, 5, 5, 6]
    m.edgeAttributes!.crease = [0.25, 0.5, 1]
    m.edgeAttributes!.sharp = [true, false, true]
    m.edgeAttributes!.seam = [false, true, false]
    m.uv0 = m.corners.indices.map { Vec2(Double($0) / 24, 1 - Double($0) / 24) }
    m.color0 = m.corners.indices.map { Vec4(Double($0) / 24, 0, 0.5, 1) }
    return m
}

/// A straight solid with the outline as its floor and its roof.
func prism(_ outline: [Vec2], height: Double) -> Mesh {
    let n = outline.count
    let walls = (0..<n).map { [$0, ($0 + 1) % n, ($0 + 1) % n + n, $0 + n] }
    return Mesh(
        positions: outline.map { Vec3($0.x, $0.y, 0) } + outline.map { Vec3($0.x, $0.y, height) },
        faces: [Array((0..<n).reversed()), Array(n..<(2 * n))] + walls)
}

@Suite struct ConformanceTests {
    @Test func sharedFixturesPass() throws {
        let run = try Conformance(directory: sharedFixtures)
        for failure in run.failures { Issue.record("\(failure.name): \(failure.failure!)") }
        // Fails if the folder is only partly there.
        #expect(run.results.count >= 17)
        #expect(run.results.filter { $0.name.hasPrefix("invalid/") }.count >= 6)
        print("shared fixtures: \(run.results.count - run.failures.count) of \(run.results.count) passed")
    }

    /// The runner itself must be able to fail.
    @Test func wrongExpectationsFail() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("pocketmesh-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(try !Conformance(directory: folder).passed)
        let wrong = [
            "vertices": #"{"vertices":9}"#, "edges": #"{"edges":11}"#, "faces": #"{"faces":0}"#,
            "closed": #"{"closed":false}"#, "volume": #"{"volume":8.01}"#, "area": #"{"area":23.9}"#,
            "bbox": #"{"bbox":[[-1,-1,0],[1,1,2.01]]}"#, "error": #"{"error":"E_INVALID"}"#, "strange": #"{"genus":0}"#,
        ]
        let cube = Data(Document.cube(size: 2).text().utf8)
        for (name, expected) in wrong {
            try cube.write(to: folder.appendingPathComponent("\(name).pmesh"))
            try Data(expected.utf8).write(to: folder.appendingPathComponent("\(name).expected.json"))
        }
        try cube.write(to: folder.appendingPathComponent("half.pmesh"))
        let run = try Conformance(directory: folder)
        #expect(run.failures.map(\.name) == (wrong.keys + ["half"]).sorted())
    }
}

@Suite struct BoundaryTests {
    /// The core must stay free of Apple's frameworks and of Foundation.
    @Test func theCoreImportsNothing() throws {
        let folder = packageFolder.appendingPathComponent("Sources/PocketMeshCore")
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        #expect(files.count > 5)
        for file in files {
            for line in try String(contentsOf: file, encoding: .utf8).split(separator: "\n") {
                guard line.hasPrefix("import ") || line.contains(" import ") && line.hasPrefix("@") else { continue }
                #expect(["import Darwin", "import Glibc", "import Musl"].contains(String(line)), "\(file.lastPathComponent)")
            }
        }
    }
}
