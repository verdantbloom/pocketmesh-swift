/// A sentence for the person who asked for an export that cannot be made.
public struct ExportError: Error, Equatable, Sendable, CustomStringConvertible {
    public let message: String
    public var description: String { message }
}

extension Document {
    /// The scene as binary glTF 2.0: modifiers applied, triangles only, one node per object, one primitive per
    /// material slot in use. Millimetres with Z up become metres with Y up. The same document always gives the
    /// same bytes.
    public func glb() throws(ExportError) -> [UInt8] {
        var writer = GLBWriter(document: self)
        return try writer.write()
    }

    /// The scene as binary STL: triangles in millimetres with Z up. Hidden objects are left out.
    public func stl() -> [UInt8] {
        var triangles = ByteList()
        var count: UInt32 = 0
        let transforms = worldTransforms()
        for object in objects where object.isVisible {
            guard let mesh = geometry(of: object)?.applying(object.modifiers).mesh else { continue }
            let transform = transforms[object.id]!
            // A mirroring scale would turn the triangles inside out.
            let isMirrored = object.isMirrored(in: transform)
            for t in Triangulation(mesh).corners {
                let a = transform.point(mesh.positions[mesh.corners[t.x]])
                let b = transform.point(mesh.positions[mesh.corners[isMirrored ? t.z : t.y]])
                let c = transform.point(mesh.positions[mesh.corners[isMirrored ? t.y : t.z]])
                for v in [(b - a).cross(c - a).direction ?? .zero, a, b, c] {
                    for k in 0..<3 { triangles.append(Float(v[k])) }
                }
                triangles.bytes += [0, 0]
                count += 1
            }
        }
        var out = ByteList()
        out.bytes = Array("pocketmesh STL, millimetres".utf8)
        out.bytes += [UInt8](repeating: 0x20, count: 80 - out.bytes.count)
        out.append(count)
        return out.bytes + triangles.bytes
    }
}

extension Document.Object {
    fileprivate func isMirrored(in transform: Transform) -> Bool {
        transform.x.cross(transform.y).dot(transform.z) < 0
    }
}

/// Little-endian bytes.
private struct ByteList {
    var bytes: [UInt8] = []

    mutating func append(_ value: UInt32) {
        for shift in stride(from: UInt32(0), to: 32, by: 8) { bytes.append(UInt8(truncatingIfNeeded: value >> shift)) }
    }

    mutating func append(_ value: Float) { append(value.bitPattern) }

    mutating func pad(with byte: UInt8) { while bytes.count % 4 != 0 { bytes.append(byte) } }
}

private struct GLBWriter {
    let document: Document
    private var binary = ByteList()
    private var views: [JSON] = []
    private var accessors: [JSON] = []
    private var meshes: [JSON] = []
    private var materials: [JSON] = []
    /// The place in `materials` for each material id, with "" for faces without a material.
    private var materialPlaces: [String: Int] = [:]

    init(document: Document) { self.document = document }

    mutating func write() throws(ExportError) -> [UInt8] {
        var nodes: [JSON] = []
        for object in document.objects { nodes.append(try node(object)) }
        let roots = document.objects.indices.filter { document.objects[$0].parent == nil }

        var scene = JSONObject()
        if let name = document.name, !name.isEmpty { scene.append("name", .string(name)) }
        if !roots.isEmpty { scene.append("nodes", .array(roots.map { JSON($0) })) }
        var gltf = JSONObject()
        gltf.append("asset", object(("version", .string("2.0")), ("generator", .string("pocketmesh-swift"))))
        gltf.append("scene", JSON(0))
        gltf.append("scenes", .array([.object(scene)]))
        // glTF does not allow empty lists.
        for (key, list) in [
            ("nodes", nodes), ("meshes", meshes), ("materials", materials), ("accessors", accessors),
            ("bufferViews", views),
        ] where !list.isEmpty { gltf.append(key, .array(list)) }
        if !binary.bytes.isEmpty {
            gltf.append("buffers", .array([object(("byteLength", JSON(binary.bytes.count)))]))
        }

        var text = ByteList()
        text.bytes = Array(JSON.object(gltf).compact().utf8)
        text.pad(with: 0x20)
        let total = 20 + text.bytes.count + (binary.bytes.isEmpty ? 0 : 8 + binary.bytes.count)
        guard let length = UInt32(exactly: total) else {
            throw ExportError(message: "This model is too large for a GLB file.")
        }
        var out = ByteList()
        for word in [0x4654_6C67, 2, length, UInt32(text.bytes.count), 0x4E4F_534A] { out.append(word) }
        out.bytes += text.bytes
        if !binary.bytes.isEmpty {
            out.append(UInt32(binary.bytes.count))
            out.append(UInt32(0x004E_4942))
            out.bytes += binary.bytes
        }
        return out.bytes
    }

    private func object(_ members: (String, JSON)...) -> JSON {
        var o = JSONObject()
        for (key, value) in members { o.append(key, value) }
        return .object(o)
    }

    // MARK: Nodes

    private mutating func node(_ object: Document.Object) throws(ExportError) -> JSON {
        var node = JSONObject()
        node.append("name", .string(object.name))
        let t = GLBWriter.metres(object.translate)
        if t != .zero { node.append("translation", JSON(t)) }
        if object.rotate != .zero { node.append("rotation", GLBWriter.quaternion(object.rotate)) }
        let s = object.scale
        if s != .one { node.append("scale", JSON(Vec3(s.x, s.z, s.y))) }
        let children = document.objects.indices.filter { document.objects[$0].parent == object.id }
        if !children.isEmpty { node.append("children", .array(children.map { JSON($0) })) }
        guard object.isVisible, let mesh = document.geometry(of: object)?.applying(object.modifiers).mesh else {
            return .object(node)
        }
        let primitives = try primitives(mesh, object)
        if !primitives.isEmpty {
            node.append("mesh", JSON(meshes.count))
            meshes.append(self.object(("name", .string(object.name)), ("primitives", .array(primitives))))
        }
        return .object(node)
    }

    private static func metres(_ p: Vec3) -> Vec3 { Vec3(p.x, p.z, 0 - p.y) * 0.001 }

    /// Rz * Ry * Rx as a quaternion in the axes of glTF.
    private static func quaternion(_ degrees: Vec3) -> JSON {
        let half = degrees / 2
        let cx = cosDegrees(half.x), sx = sinDegrees(half.x)
        let cy = cosDegrees(half.y), sy = sinDegrees(half.y)
        let cz = cosDegrees(half.z), sz = sinDegrees(half.z)
        let x: Double = sx * cy * cz - cx * sy * sz
        let y: Double = cx * sy * cz + sx * cy * sz
        let z: Double = cx * cy * sz - sx * sy * cz
        let w: Double = cx * cy * cz + sx * sy * sz
        return .array([JSON(x), JSON(z), JSON(0 - y), JSON(w)])
    }

    // MARK: Geometry

    /// Corners become one glTF vertex when they share position and normal and carry no other values.
    private mutating func primitives(_ mesh: Mesh, _ object: Document.Object) throws(ExportError) -> [JSON] {
        struct Part {
            var used: [Int] = []
            var place: [Int: Int] = [:]
            var indices: [Int] = []

            mutating func add(_ corner: Int, key: Int) {
                if place[key] == nil {
                    place[key] = used.count
                    used.append(corner)
                }
                indices.append(place[key]!)
            }
        }
        let topology = Topology(mesh)
        let groups = mesh.normalGroups(topology)
        let normals = mesh.cornerNormals(topology, groups: groups)
        let hasValues = mesh.uv0 != nil || mesh.color0 != nil
        let triangles = Triangulation(mesh)
        var parts: [Int: Part] = [:]
        for (t, face) in zip(triangles.corners, triangles.faces) {
            let slot = mesh.faceMaterial?[face] ?? 0
            for k in 0..<3 {
                let c = t[k], key = hasValues ? c : groups[c]
                parts[slot, default: Part()].add(c, key: key)
            }
        }
        var out: [JSON] = []
        for (slot, part) in parts.sorted(by: { $0.key < $1.key }) {
            var attributes = JSONObject()
            let points = part.used.map { GLBWriter.metres(mesh.positions[mesh.corners[$0]]) }
            let extent = try GLBWriter.extent(points, object)
            attributes.append("POSITION", floats(points, 3, extent))
            attributes.append("NORMAL", floats(part.used.map { c in
                let n = normals[c]
                return Vec3(n.x, n.z, 0 - n.y)
            }, 3))
            if let uv = mesh.uv0 {
                attributes.append("TEXCOORD_0", floats(part.used.map { Vec2(uv[$0].x, 1 - uv[$0].y) }, 2))
            }
            if let color = mesh.color0 {
                attributes.append("COLOR_0", floats(part.used.map { color[$0].clamped(lowerBound: .zero, upperBound: .one) }, 4))
            }
            out.append(
                self.object(
                    ("attributes", .object(attributes)), ("indices", indices(part.indices)),
                    ("material", JSON(material(object, slot)))))
        }
        return out
    }

    private static func extent(_ points: [Vec3], _ object: Document.Object) throws(ExportError) -> (Vec3, Vec3) {
        let bounds = Bounds(points)!
        func rounded(_ v: Vec3) -> Vec3 { Vec3(SIMD3<Float>(v)) }
        let low = rounded(bounds.min), high = rounded(bounds.max)
        guard low.isFinite, high.isFinite else {
            throw ExportError(message: "\(quoted(object.name)) is too large for a GLB file, which stores 32-bit numbers.")
        }
        return (low, high)
    }

    private mutating func floats<V: SIMD>(_ values: [V], _ size: Int, _ extent: (Vec3, Vec3)? = nil) -> JSON
    where V.Scalar == Double {
        let start = binary.bytes.count
        for v in values { for k in 0..<size { binary.append(Float(v[k])) } }
        var more: [(String, JSON)] = []
        if let extent { more = [("min", JSON(extent.0)), ("max", JSON(extent.1))] }
        return accessor(from: start, component: 5126, count: values.count, "VEC\(size)", target: 34962, more)
    }

    private mutating func indices(_ values: [Int]) -> JSON {
        let start = binary.bytes.count
        for v in values { binary.append(UInt32(v)) }
        return accessor(from: start, component: 5125, count: values.count, "SCALAR", target: 34963, [])
    }

    private mutating func accessor(
        from start: Int, component: Int, count: Int, _ type: String, target: Int, _ more: [(String, JSON)]
    ) -> JSON {
        views.append(
            object(
                ("buffer", JSON(0)), ("byteOffset", JSON(start)), ("byteLength", JSON(binary.bytes.count - start)),
                ("target", JSON(target))))
        var o = JSONObject()
        o.append("bufferView", JSON(views.count - 1))
        o.append("componentType", JSON(component))
        o.append("count", JSON(count))
        o.append("type", .string(type))
        for (key, value) in more { o.append(key, value) }
        accessors.append(.object(o))
        return JSON(accessors.count - 1)
    }

    // MARK: Materials

    private mutating func material(_ object: Document.Object, _ slot: Int) -> Int {
        let id = object.materialSlots.indices.contains(slot) ? object.materialSlots[slot] : ""
        if let place = materialPlaces[id] { return place }
        let own = document.materials.first { $0.id == id }
        materialPlaces[id] = materials.count
        materials.append(own.map(gltf) ?? plain)
        return materials.count - 1
    }

    /// glTF's own default is fully metallic, which looks black in many viewers.
    private var plain: JSON {
        object(
            ("name", .string("Default")),
            (
                "pbrMetallicRoughness",
                object(
                    ("baseColorFactor", .array([JSON(0.8), JSON(0.8), JSON(0.8), JSON(1)])),
                    ("metallicFactor", JSON(0)), ("roughnessFactor", JSON(0.5)))
            ))
    }

    private func gltf(_ material: Document.Material) -> JSON {
        let m = material.json
        func unit(_ value: Double) -> JSON { JSON(min(1, max(0, value))) }
        func units(_ key: String, _ standard: [Double]) -> [Double] {
            m[key]?.array?.compactMap(\.double) ?? standard
        }
        var out = JSONObject()
        if let name = m["name"], name != .string("") { out.append("name", name) }
        out.append(
            "pbrMetallicRoughness",
            object(
                ("baseColorFactor", .array(units("baseColor", [1, 1, 1, 1]).map(unit))),
                ("metallicFactor", unit(m["metallic"]?.double ?? 1)),
                ("roughnessFactor", unit(m["roughness"]?.double ?? 1))))
        let emissive = units("emissive", [0, 0, 0])
        if emissive.contains(where: { $0 > 0 }) { out.append("emissiveFactor", .array(emissive.map(unit))) }
        let mode = m["alphaMode"]?.string ?? "OPAQUE"
        if mode != "OPAQUE" { out.append("alphaMode", .string(mode)) }
        // glTF allows the cutoff only together with MASK.
        if mode == "MASK" { out.append("alphaCutoff", JSON(max(0, m["alphaCutoff"]?.double ?? 0.5))) }
        if m["doubleSided"]?.bool == true { out.append("doubleSided", .bool(true)) }
        return .object(out)
    }
}
