import Foundation
import PocketMeshConformance
import PocketMeshCore

/// Exit codes: 0 success, 1 the document or a fixture failed, 2 wrong use.
@main
enum Tool {
    static let usage = """
        usage: pmesh new cube --size <mm> <out.pmesh>
               pmesh info <file.pmesh>
               pmesh validate <file.pmesh>
               pmesh convert <file.pmesh> <out.glb | out.stl | out.pmesh>
               pmesh conformance [folder]

        """

    static func main() {
        do {
            let arguments = Array(CommandLine.arguments.dropFirst())
            switch (arguments.first, arguments.count) {
            case ("new", 5) where arguments[1] == "cube" && arguments[2] == "--size":
                guard let size = Double(arguments[3]), size > 0, size.isFinite else {
                    fail("The size must be a number greater than 0.\n", code: 2)
                }
                try write(Array(Document.cube(size: size).text().utf8), to: arguments[4])
            case ("info", 2): try info(arguments[1])
            case ("validate", 2):
                let document = try read(arguments[1])
                print("valid: \(document.objects.count) objects, \(document.meshes.count) meshes")
            case ("convert", 3): try convert(arguments[1], to: arguments[2])
            case ("conformance", 1), ("conformance", 2):
                try conformance(arguments.count == 2 ? URL(fileURLWithPath: arguments[1]) : nil)
            default: fail(usage, code: 2)
            }
        } catch let error as InvalidDocument {
            fail("\(error)\n", code: 1)
        } catch let error as ExportError {
            fail("\(error)\n", code: 1)
        } catch {
            fail("\(error.localizedDescription)\n", code: 1)
        }
    }

    private static func fail(_ message: String, code: Int32) -> Never {
        FileHandle.standardError.write(Data(message.utf8))
        exit(code)
    }

    private static func read(_ path: String) throws -> Document {
        try Document(parsing: Array(try Data(contentsOf: URL(fileURLWithPath: path))))
    }

    private static func write(_ bytes: [UInt8], to path: String) throws {
        try Data(bytes).write(to: URL(fileURLWithPath: path), options: .atomic)
        print("wrote \(bytes.count) bytes")
    }

    private static func info(_ path: String) throws {
        let document = try read(path)
        let (mesh, issues) = document.flattened()
        let m = Measures(mesh)
        print("objects: \(document.objects.count)")
        print("vertices: \(m.vertices), edges: \(m.edges), faces: \(m.faces)")
        print("Euler characteristic: \(m.vertices - m.edges + m.faces)")
        print(m.isClosed ? "closed, volume: \(m.volume) mm^3" : "not closed")
        print("area: \(m.area) mm^2")
        if let b = m.bounds {
            print("from \(b.min.x) \(b.min.y) \(b.min.z) to \(b.max.x) \(b.max.y) \(b.max.z) mm")
        }
        for issue in issues { print(issue) }
    }

    private static func convert(_ path: String, to out: String) throws {
        let document = try read(path)
        switch URL(fileURLWithPath: out).pathExtension.lowercased() {
        case "glb": try write(try document.glb(), to: out)
        case "stl": try write(document.stl(), to: out)
        case "pmesh": try write(Array(document.text().utf8), to: out)
        default: fail(usage, code: 2)
        }
        for issue in document.flattened().issues { print(issue) }
    }

    private static func conformance(_ folder: URL?) throws {
        let here = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let run = try Conformance(directory: folder ?? Conformance.sharedFixtures(package: here))
        for result in run.results {
            let reason = result.failure.map { "\($0); " } ?? ""
            print("\(result.failure == nil ? "pass" : "FAIL")  \(result.name): \(reason)\(result.detail)")
        }
        print("\(run.results.count - run.failures.count) of \(run.results.count) passed")
        if !run.passed { exit(1) }
    }
}
