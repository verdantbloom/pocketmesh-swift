extension Document {
    /// Reads a `.pmesh` file and checks all of it.
    public init(parsing bytes: [UInt8]) throws(InvalidDocument) {
        let value: JSON
        do {
            value = try JSON(parsing: bytes)
        } catch {
            throw InvalidDocument(problems: ["This file cannot be read. Near line \(error.line), \(error.reason)."])
        }
        guard case .object(let root) = value, root["format"]?.string == "pocketmesh" else {
            throw InvalidDocument(problems: ["This is not a pocketmesh document."])
        }
        guard let version = root["version"], version.double == 1 else {
            let newer = (root["version"]?.double ?? 0) > 1
            throw InvalidDocument(problems: [
                newer
                    ? "This document needs a newer app: it has version \(show(root["version"])), and this app reads version 1."
                    : "The document has version \(show(root["version"])), and this app reads version 1."
            ])
        }
        var reader = Reader()
        self = reader.document(root)
        if !reader.problems.isEmpty { throw InvalidDocument(problems: reader.problems) }
    }
}

/// A name from the document, for use in a message. Its own quotes become single ones, so that the double quotes of a
/// message always enclose names. The feedback form relies on that to leave them out.
func quoted(_ name: some StringProtocol) -> String { "\"" + String(name.map { $0 == "\"" ? "'" : $0 }) + "\"" }

/// Short text for a value, for use in a message.
private func show(_ value: JSON?) -> String {
    guard let value else { return "nothing" }
    if case .array(let items) = value { return "a list of \(items.count)" }
    if case .object = value { return "an object" }
    if let text = value.string { return quoted(text.count > 40 ? "\(text.prefix(37))…" : text) }
    let text = value.compact()
    return text.count > 40 ? "\(text.prefix(37))…" : text
}

/// Collects problems and goes on, so that one look shows everything that is wrong.
private struct Reader {
    private(set) var problems: [String] = []
    /// What is being read, for the start of a message.
    private var place = ""

    /// More would not help anyone.
    private static let most = 50

    private mutating func report(_ message: String) {
        if problems.count < Reader.most { problems.append("\(place)\(message).") }
    }

    private mutating func at<T>(_ place: String, _ body: (inout Reader) -> T) -> T {
        let before = self.place
        self.place = place
        defer { self.place = before }
        return body(&self)
    }

    // MARK: Document

    mutating func document(_ root: JSONObject) -> Document {
        var json = root
        if let name = root["name"], name.string == nil { report("The document's \"name\" must be text") }
        if let unit = root["displayUnit"], unit.string.flatMap(DisplayUnit.init) == nil {
            report("The document's \"displayUnit\" must be mm, cm, m or in, not \(show(unit))")
        }
        for list in ["materials", "meshes", "objects"] { json.set(list, .null) }
        var out = Document(json: json)
        out.materials = list(root, "materials", "Material") { $0.material($1, $2) }
        out.meshes = list(root, "meshes", "Mesh") { $0.mesh($1, $2) }
        let materials = Set(out.materials.map(\.id)), meshes = Set(out.meshes.map(\.id))
        let all = Set((root["objects"]?.array ?? []).compactMap { $0.object?["id"]?.string })
        var earlier: Set<String> = []
        out.objects = list(root, "objects", "Object") { reader, id, json in
            defer { earlier.insert(id) }
            return reader.object(id, json, materials: materials, meshes: meshes, earlier: earlier, all: all)
        }
        return out
    }

    /// Reads a list of objects that each have an id of their own.
    private mutating func list<T>(
        _ owner: JSONObject, _ key: String, _ kind: String, _ read: (inout Reader, String, JSONObject) -> T
    ) -> [T] {
        guard let items = owner[key]?.array else {
            report("\"\(key)\" must be a list, not \(show(owner[key]))")
            return []
        }
        var ids: Set<String> = []
        var out: [T] = []
        for (i, item) in items.enumerated() {
            let id = item.object?["id"]?.string ?? ""
            let label = "\(place)\(kind) " + (id.isEmpty ? "number \(i + 1)" : quoted(id))
            guard let object = item.object else {
                at("\(label) ") { $0.report("must be an object, not \(show(item))") }
                continue
            }
            at("\(label): ") { reader in
                if id.isEmpty {
                    reader.report("\"id\" must be text, not \(show(object["id"]))")
                } else if !ids.insert(id).inserted {
                    reader.report("this id is used more than once")
                }
                if let name = object["name"], name.string == nil { reader.report("\"name\" must be text") }
                out.append(read(&reader, id, object))
            }
        }
        return out
    }

    // MARK: Values

    /// The numbers of a list, or nil after reporting what is wrong. `count` is how many there must be.
    private mutating func reals(_ o: JSONObject, _ key: String, count: Int? = nil, _ why: String = "") -> [Double]? {
        guard let items = o[key]?.array else {
            report("\"\(key)\" must be a list of numbers, not \(show(o[key]))")
            return nil
        }
        if let count, items.count != count {
            report("\"\(key)\" has \(items.count) numbers, but \(count) are needed\(why)")
            return nil
        }
        var out: [Double] = []
        out.reserveCapacity(items.count)
        for (i, item) in items.enumerated() {
            guard let value = item.double, value.isFinite else {
                report("\"\(key)\" entry \(i) must be a finite number, not \(show(item))")
                return nil
            }
            out.append(value)
        }
        return out
    }

    private mutating func whole(
        _ o: JSONObject, _ key: String, count: Int? = nil, _ why: String = "", below limit: Int = .max, not range: String
    ) -> [Int]? {
        guard let items = o[key]?.array else {
            report("\"\(key)\" must be a list of numbers, not \(show(o[key]))")
            return nil
        }
        if let count, items.count != count {
            report("\"\(key)\" has \(items.count) numbers, but \(count) are needed\(why)")
            return nil
        }
        var out: [Int] = []
        out.reserveCapacity(items.count)
        for (i, item) in items.enumerated() {
            guard let value = item.whole, value >= 0, value < limit else {
                report("\"\(key)\" entry \(i) is \(show(item)), which is not \(range)")
                return nil
            }
            out.append(value)
        }
        return out
    }

    private mutating func flags(_ o: JSONObject, _ key: String, count: Int, _ why: String) -> [Bool]? {
        whole(o, key, count: count, why, below: 2, not: "0 or 1")?.map { $0 == 1 }
    }

    private mutating func pairs(_ o: JSONObject, _ key: String, vertices: Int) -> [Int]? {
        guard let list = whole(o, key, below: vertices, not: "the number of a vertex") else { return nil }
        if list.count % 2 != 0 {
            report("\"\(key)\" must hold pairs, but has \(list.count) numbers")
            return nil
        }
        for i in stride(from: 0, to: list.count, by: 2) where list[i] == list[i + 1] {
            report("\"\(key)\" pair \(i / 2) joins vertex \(list[i]) to itself")
            return nil
        }
        return list
    }

    private mutating func vector(_ o: JSONObject, _ key: String) -> Vec3 {
        guard let v = reals(o, key, count: 3) else { return .one }
        return Vec3(v[0], v[1], v[2])
    }

    // MARK: Parts

    private mutating func material(_ id: String, _ json: JSONObject) -> Document.Material {
        if json["baseColor"] != nil { _ = reals(json, "baseColor", count: 4) }
        if json["emissive"] != nil { _ = reals(json, "emissive", count: 3) }
        for key in ["metallic", "roughness", "alphaCutoff"] {
            if let value = json[key], !(value.double ?? .nan).isFinite {
                report("\"\(key)\" must be a number, not \(show(value))")
            }
        }
        if let mode = json["alphaMode"], !["OPAQUE", "MASK", "BLEND"].contains(mode.string) {
            report("\"alphaMode\" must be OPAQUE, MASK or BLEND, not \(show(mode))")
        }
        if let value = json["doubleSided"], value.bool == nil {
            report("\"doubleSided\" must be true or false, not \(show(value))")
        }
        return Document.Material(id: id, json: json)
    }

    private mutating func mesh(_ id: String, _ json: JSONObject) -> Document.DocumentMesh {
        var rest = json
        for key in ["positions", "faceSizes", "corners", "faceMaterial", "faceSmooth", "looseEdges"]
        where json[key] != nil { rest.set(key, .null) }
        for (key, long) in [("edgeAttrs", ["edges", "crease", "sharp", "seam"]), ("cornerAttrs", ["uv0", "color0"])] {
            guard var inner = json[key]?.object else { continue }
            for channel in long where inner[channel] != nil { inner.set(channel, .null) }
            rest.set(key, .object(inner))
        }
        return Document.DocumentMesh(id: id, geometry: geometry(json) ?? Mesh(), json: rest)
    }

    private mutating func geometry(_ json: JSONObject) -> Mesh? {
        let places = reals(json, "positions")
        let sizes = whole(json, "faceSizes", not: "a whole number")
        guard let places, let sizes else { return nil }
        if places.count % 3 != 0 {
            report("\"positions\" must hold x, y and z for each vertex, but has \(places.count) numbers")
            return nil
        }
        var mesh = Mesh()
        mesh.positions = stride(from: 0, to: places.count, by: 3).map { Vec3(places[$0], places[$0 + 1], places[$0 + 2]) }
        mesh.faceSizes = sizes
        let vertices = mesh.positions.count
        if let f = sizes.firstIndex(where: { $0 < 3 }) {
            report("face \(f) has \(sizes[f]) corners, and a face needs at least 3")
            return nil
        }
        guard let corners = whole(json, "corners", below: vertices, not: "the number of one of the \(vertices) vertices")
        else { return nil }
        mesh.corners = corners
        // Sizes near the largest integer must not overflow the sum.
        let total = sizes.reduce(0) { min($0, corners.count) + min($1, corners.count + 1) }
        if total != corners.count {
            report("\"corners\" has \(corners.count) entries, which does not match the sum of \"faceSizes\"")
            return nil
        }
        var lastFace = [Int](repeating: -1, count: vertices)
        var c = 0
        for (f, n) in sizes.enumerated() {
            for _ in 0..<n {
                if lastFace[corners[c]] == f {
                    report("face \(f) uses vertex \(corners[c]) more than once")
                    return nil
                }
                lastFace[corners[c]] = f
                c += 1
            }
        }

        let perFace = ", one for each face"
        if json["faceMaterial"] != nil {
            mesh.faceMaterial = whole(json, "faceMaterial", count: sizes.count, perFace, not: "a whole number from 0")
        }
        if json["faceSmooth"] != nil { mesh.faceSmooth = flags(json, "faceSmooth", count: sizes.count, perFace) }
        if json["looseEdges"] != nil { mesh.looseEdges = pairs(json, "looseEdges", vertices: vertices) }
        if let value = json["edgeAttrs"] {
            if let o = value.object {
                mesh.edgeAttributes = edgeAttributes(o, vertices: vertices)
            } else {
                report("\"edgeAttrs\" must be an object, not \(show(value))")
            }
        }
        if let value = json["cornerAttrs"] {
            guard let o = value.object else {
                report("\"cornerAttrs\" must be an object, not \(show(value))")
                return nil
            }
            if o["uv0"] != nil, let v = reals(o, "uv0", count: 2 * corners.count, ", 2 for each corner") {
                mesh.uv0 = corners.indices.map { Vec2(v[2 * $0], v[2 * $0 + 1]) }
            }
            if o["color0"] != nil, let v = reals(o, "color0", count: 4 * corners.count, ", 4 for each corner") {
                mesh.color0 = corners.indices.map { Vec4(v[4 * $0], v[4 * $0 + 1], v[4 * $0 + 2], v[4 * $0 + 3]) }
            }
        }
        return mesh
    }

    private mutating func edgeAttributes(_ o: JSONObject, vertices: Int) -> Mesh.EdgeAttributes? {
        guard let edges = pairs(o, "edges", vertices: vertices) else { return nil }
        let perEdge = ", one for each edge listed"
        var out = Mesh.EdgeAttributes()
        out.edges = edges
        if o["crease"] != nil { out.crease = reals(o, "crease", count: edges.count / 2, perEdge) }
        if o["sharp"] != nil { out.sharp = flags(o, "sharp", count: edges.count / 2, perEdge) }
        if o["seam"] != nil { out.seam = flags(o, "seam", count: edges.count / 2, perEdge) }
        return out
    }

    private mutating func object(
        _ id: String, _ json: JSONObject, materials: Set<String>, meshes: Set<String>, earlier: Set<String>,
        all: Set<String>
    ) -> Document.Object {
        /// The id of an earlier object. Null and a missing key both mean none.
        func reference(_ reader: inout Reader, _ o: JSONObject, _ key: String) -> String? {
            guard let value = o[key], value != .null else { return nil }
            guard let name = value.string, all.contains(name) else {
                reader.report("\(key) \(show(value)) does not exist")
                return nil
            }
            if name == id {
                reader.report("\(key) \(show(value)) is the object itself")
            } else if !earlier.contains(name) {
                reader.report("\(key) \(show(value)) comes later in the list, and it must come earlier")
            }
            return name
        }
        let parent = reference(&self, json, "parent")
        let mesh = json["mesh"]?.string
        if let value = json["mesh"], value != .null, mesh.map(meshes.contains) != true {
            report("mesh \(show(value)) does not exist")
        }
        let translate = vector(json, "translate"), rotate = vector(json, "rotate"), scale = vector(json, "scale")
        if scale.x == 0 || scale.y == 0 || scale.z == 0 { report("\"scale\" must not contain 0") }
        if let value = json["visible"], value.bool == nil {
            report("\"visible\" must be true or false, not \(show(value))")
        }
        var slots: [String] = []
        if let value = json["materialSlots"] {
            if value.array == nil { report("\"materialSlots\" must be a list, not \(show(value))") }
            for slot in value.array ?? [] {
                if slot.string.map(materials.contains) != true { report("material \(show(slot)) does not exist") }
                slots.append(slot.string ?? "")
            }
        }
        var modifiers: [Modifier] = []
        if json["modifiers"] != nil {
            modifiers = list(json, "modifiers", "modifier") { reader, id, m in
                let type = m["type"]?.string, isEnabled = m["enabled"]?.bool, params = m["params"]?.object
                if type == nil { reader.report("\"type\" must be text, not \(show(m["type"]))") }
                if isEnabled == nil { reader.report("\"enabled\" must be true or false, not \(show(m["enabled"]))") }
                if params == nil { reader.report("\"params\" must be an object, not \(show(m["params"]))") }
                if type == "boolean", let params {
                    if params["operand"] == nil { reader.report("\"operand\" is missing") }
                    _ = reference(&reader, params, "operand")
                }
                return Modifier(id: id, type: type ?? "", isEnabled: isEnabled ?? false, params: params ?? JSONObject())
            }
        }
        return Document.Object(
            id: id, parent: parent, mesh: mesh, translate: translate, rotate: rotate, scale: scale,
            isVisible: json["visible"]?.bool ?? true, materialSlots: slots, modifiers: modifiers, json: json)
    }
}
