/// Everything wrong with a file, as full sentences in file order. Never empty.
public struct InvalidDocument: Error, Equatable, Sendable, CustomStringConvertible {
    /// The code the shared fixtures use for a refused file.
    public static let code = "E_INVALID"
    public let problems: [String]

    public var description: String { problems.map { "\(InvalidDocument.code): \($0)" }.joined(separator: "\n") }
}

public enum DisplayUnit: String, Sendable {
    case mm, cm, m
    case inch = "in"

    public var millimetres: Double {
        switch self {
        case .mm: 1
        case .cm: 10
        case .m: 1000
        case .inch: 25.4
        }
    }
}

/// A version 1 document. Every part keeps the JSON it was read from and changes only what is edited, so that
/// keys this app does not know survive.
public struct Document: Equatable, Sendable {
    public internal(set) var materials: [Material] = []
    public internal(set) var meshes: [DocumentMesh] = []
    public internal(set) var objects: [Object] = []
    /// The document without the three lists, whose places are kept by nulls.
    var json: JSONObject

    public struct Material: Equatable, Sendable {
        let id: String
        let json: JSONObject
    }

    public struct DocumentMesh: Equatable, Sendable {
        let id: String
        public internal(set) var geometry: Mesh
        /// The mesh without its long lists, whose places are kept by nulls.
        var json: JSONObject
    }

    public struct Object: Equatable, Sendable {
        public let id: String
        let parent: String?
        let mesh: String?
        public internal(set) var translate: Vec3 { didSet { json.set("translate", JSON(translate)) } }
        let rotate: Vec3
        let scale: Vec3
        let isVisible: Bool
        let materialSlots: [String]
        public let modifiers: [Modifier]
        var json: JSONObject

        public var name: String {
            let name = json["name"]?.string ?? ""
            return name.isEmpty ? id : name
        }
    }

    public var name: String? { json["name"]?.string }
    public var displayUnit: DisplayUnit { json["displayUnit"]?.string.flatMap(DisplayUnit.init) ?? .mm }

    // MARK: Making

    /// One cube of 20 mm that stands on the ground.
    public static func cube(size: Double = 20) -> Document {
        var json = JSONObject()
        json.append("format", .string("pocketmesh"))
        json.append("version", JSON(1))
        json.append("name", .string("Untitled"))
        for list in ["materials", "meshes", "objects"] { json.append(list, .null) }
        json.append("extras", .object(JSONObject()))
        var out = Document(json: json)
        _ = out.add(.cube(size: size), name: "Cube", at: .zero)
        return out
    }

    /// Adds an object with a mesh of its own, and returns the object's id.
    mutating func add(_ geometry: Mesh, name: String, at place: Vec3) -> String {
        func free(_ stem: String, _ taken: [String]) -> String {
            let taken = Set(taken)
            var n = taken.count + 1
            while taken.contains("\(stem)\(n)") { n += 1 }
            return "\(stem)\(n)"
        }
        let meshID = free("mesh", meshes.map(\.id)), id = free("object", objects.map(\.id))
        var meshJSON = JSONObject()
        meshJSON.append("id", .string(meshID))
        for list in ["positions", "faceSizes", "corners"] { meshJSON.append(list, .null) }
        meshes.append(DocumentMesh(id: meshID, geometry: geometry, json: meshJSON))
        var object = JSONObject()
        object.append("id", .string(id))
        object.append("name", .string(name))
        object.append("parent", .null)
        object.append("mesh", .string(meshID))
        object.append("translate", JSON(place))
        object.append("rotate", JSON(Vec3.zero))
        object.append("scale", JSON(Vec3.one))
        object.append("visible", .bool(true))
        object.append("materialSlots", .array([]))
        object.append("modifiers", .array([]))
        objects.append(
            Object(
                id: id, parent: nil, mesh: meshID, translate: place, rotate: .zero, scale: .one, isVisible: true,
                materialSlots: [], modifiers: [], json: object))
        return id
    }

    // MARK: Asking

    public func object(_ id: String?) -> Object? { objects.first { $0.id == id } }

    func meshIndex(of object: Object) -> Int? { meshes.firstIndex { $0.id == object.mesh } }

    /// The mesh of an object before its modifiers.
    public func geometry(of object: Object) -> Mesh? { meshIndex(of: object).map { meshes[$0].geometry } }

    /// From the space of each object to the world. One pass is enough, because parents come first.
    func worldTransforms() -> [String: Transform] {
        var out: [String: Transform] = [:]
        for o in objects {
            let own = Transform(translate: o.translate, rotate: o.rotate, scale: o.scale)
            out[o.id] = o.parent.flatMap { out[$0] }.map(own.followed) ?? own
        }
        return out
    }

    /// All objects as one mesh in world space, after their modifiers and without attributes. For measuring.
    /// `issues` has a sentence for each modifier that was skipped.
    public func flattened() -> (mesh: Mesh, issues: [String]) {
        var out = Mesh()
        out.looseEdges = []
        var issues: [String] = []
        let transforms = worldTransforms()
        for object in objects {
            guard let (mesh, found) = geometry(of: object)?.applying(object.modifiers) else { continue }
            issues += found.map { "\(quoted(object.name)): \($0)" }
            let base = out.positions.count, transform = transforms[object.id]!
            out.positions += mesh.positions.map(transform.point)
            out.faceSizes += mesh.faceSizes
            out.corners += mesh.corners.map { base + $0 }
            out.looseEdges! += (mesh.looseEdges ?? []).map { base + $0 }
        }
        return (out, issues)
    }
}

// MARK: - Writing

extension Document {
    /// The document as the text of a `.pmesh` file.
    public func text() -> String {
        var out = json
        out.set("materials", .array(materials.map { .object($0.json) }))
        out.set("meshes", .array(meshes.map { .object($0.fullJSON()) }))
        out.set("objects", .array(objects.map { .object($0.json) }))
        return JSON.object(out).formatted() + "\n"
    }
}

extension Document.DocumentMesh {
    fileprivate func fullJSON() -> JSONObject {
        func whole(_ list: [Int]) -> JSON { .array(list.map { JSON($0) }) }
        func flags(_ list: [Bool]) -> JSON { .array(list.map { JSON($0 ? 1 : 0) }) }
        func reals<V: SIMD>(_ list: [V], _ size: Int) -> JSON where V.Scalar == Double {
            .array(list.flatMap { v in (0..<size).map { JSON(v[$0]) } })
        }
        var out = json
        out.set("positions", reals(geometry.positions, 3))
        out.set("faceSizes", whole(geometry.faceSizes))
        out.set("corners", whole(geometry.corners))
        out.set("faceMaterial", geometry.faceMaterial.map(whole))
        out.set("faceSmooth", geometry.faceSmooth.map(flags))
        out.set("looseEdges", geometry.looseEdges.map(whole))
        if let attributes = geometry.edgeAttributes {
            var o = json["edgeAttrs"]?.object ?? JSONObject()
            o.set("edges", whole(attributes.edges))
            o.set("crease", attributes.crease.map { .array($0.map { JSON($0) }) })
            o.set("sharp", attributes.sharp.map(flags))
            o.set("seam", attributes.seam.map(flags))
            out.set("edgeAttrs", .object(o))
        }
        if geometry.uv0 != nil || geometry.color0 != nil {
            var o = json["cornerAttrs"]?.object ?? JSONObject()
            o.set("uv0", geometry.uv0.map { reals($0, 2) })
            o.set("color0", geometry.color0.map { reals($0, 4) })
            out.set("cornerAttrs", .object(o))
        }
        return out
    }
}
