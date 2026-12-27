public struct Modifier: Equatable, Sendable {
    public let id: String
    public let type: String
    public let isEnabled: Bool
    let params: JSONObject
}

/// Why a modifier could not run, phrased to follow a colon.
private struct Skip: Error {
    let reason: String
}

private func need(_ ok: Bool, _ reason: String) throws(Skip) {
    if !ok { throw Skip(reason: reason) }
}

extension Mesh {
    /// The largest result of a modifier, in corners and in vertices. Protects against files that ask for more
    /// than a phone can hold.
    private static let largest = 4_000_000

    /// Applies the enabled modifiers in order. One that is unknown or cannot run is skipped, and `issues` then
    /// has a sentence about it.
    func applying(_ modifiers: [Modifier]) -> (mesh: Mesh, issues: [String]) {
        var mesh = self
        var issues: [String] = []
        for m in modifiers where m.isEnabled {
            do throws(Skip) {
                switch m.type {
                case "mirror": mesh = try mesh.mirrored(m.params)
                case "array": mesh = try mesh.repeated(m.params)
                case "triangulate": mesh = mesh.triangulated()
                case "subdivide": mesh = try mesh.subdivided(m.params)
                default: throw Skip(reason: "this app does not know this type yet")
                }
            } catch {
                issues.append("Modifier \(quoted(m.id)) (\(quoted(m.type))) was skipped: \(error.reason).")
            }
        }
        return (mesh, issues)
    }

    private func checkSize(times factor: Int) throws(Skip) {
        let (size, overflow) = max(corners.count, positions.count).multipliedReportingOverflow(by: factor)
        try need(!overflow && size <= Mesh.largest, "the result would be too large")
    }

    // MARK: Mirror

    private func mirrored(_ params: JSONObject) throws(Skip) -> Mesh {
        let axes = params["axes"]?.array?.map(\.bool) ?? []
        try need(axes.count == 3 && !axes.contains(nil), "\"axes\" must be three true or false values")
        guard let merge = (params["merge"] ?? .bool(false)).bool else {
            throw Skip(reason: "\"merge\" must be true or false")
        }
        let distance = params["mergeDistance"]?.double ?? -1
        try need(!merge || (distance >= 0 && distance.isFinite), "\"mergeDistance\" must be 0 or more")
        let used = (0..<3).filter { axes[$0] == true }
        try checkSize(times: 1 << used.count)
        return used.reduce(self) { $0.mirrored(axis: $1, merge: merge ? distance : nil) }
    }

    /// Adds a copy reflected through the plane where coordinate `axis` is 0, with reversed winding.
    func mirrored(axis: Int, merge distance: Double?) -> Mesh {
        var out = self
        /// The mirror image of each vertex. A merged vertex is its own image.
        var image: [Int] = []
        image.reserveCapacity(positions.count)
        for (v, p) in positions.enumerated() {
            if let distance, abs(p[axis]) <= distance {
                out.positions[v][axis] = 0
                image.append(v)
            } else {
                var q = p
                q[axis] = -p[axis]
                image.append(out.positions.count)
                out.positions.append(q)
            }
        }
        var start = 0
        for (f, n) in faceSizes.enumerated() {
            let face = start..<(start + n)
            start += n
            // A face that lies on the plane would be its own copy.
            if face.allSatisfy({ image[corners[$0]] == corners[$0] }) { continue }
            let from = [face.lowerBound] + face.dropFirst().reversed()
            out.appendFace(from.map { image[corners[$0]] }, from: f, corners: from)
        }
        if let loose = looseEdges {
            for i in stride(from: 0, to: loose.count, by: 2) {
                let a = loose[i], b = loose[i + 1]
                if image[a] != a || image[b] != b { out.looseEdges! += [image[a], image[b]] }
            }
        }
        out.edgeAttributes = edgeAttributes?.mapped { [$0, Edge(image[$0.a], image[$0.b])] }
        return out
    }

    // MARK: Array

    private func repeated(_ params: JSONObject) throws(Skip) -> Mesh {
        guard let count = params["count"]?.whole, count >= 1 else {
            throw Skip(reason: "\"count\" must be a whole number from 1")
        }
        let offset = params["offset"]?.array?.map { $0.double ?? .nan } ?? []
        try need(offset.count == 3 && offset.allSatisfy(\.isFinite), "\"offset\" must be three numbers")
        try checkSize(times: count)
        return repeated(count: count, offset: Vec3(offset[0], offset[1], offset[2]))
    }

    /// Copy k is moved by k * offset. Nothing is merged.
    func repeated(count: Int, offset: Vec3) -> Mesh {
        let n = positions.count
        func copies<T>(_ values: [T]) -> [T] { (0..<count).flatMap { _ in values } }
        func shifted(_ indices: [Int]) -> [Int] { (0..<count).flatMap { k in indices.map { $0 + k * n } } }
        var out = Mesh()
        out.positions = (0..<count).flatMap { k in positions.map { $0 + offset * Double(k) } }
        out.faceSizes = copies(faceSizes)
        out.corners = shifted(corners)
        out.faceMaterial = faceMaterial.map(copies)
        out.faceSmooth = faceSmooth.map(copies)
        out.looseEdges = looseEdges.map(shifted)
        out.uv0 = uv0.map(copies)
        out.color0 = color0.map(copies)
        out.edgeAttributes = edgeAttributes?.mapped { edge in
            (0..<count).map { Edge(edge.a + $0 * n, edge.b + $0 * n) }
        }
        return out
    }

    // MARK: Triangulate

    func triangulated() -> Mesh {
        let triangles = Triangulation(self)
        let from = triangles.corners.flatMap { [$0.x, $0.y, $0.z] }
        var out = self
        out.faceSizes = [Int](repeating: 3, count: triangles.faces.count)
        out.corners = from.map { corners[$0] }
        out.faceMaterial = faceMaterial.map { values in triangles.faces.map { values[$0] } }
        out.faceSmooth = faceSmooth.map { values in triangles.faces.map { values[$0] } }
        out.uv0 = uv0.map { values in from.map { values[$0] } }
        out.color0 = color0.map { values in from.map { values[$0] } }
        return out
    }

    // MARK: Subdivide

    private func subdivided(_ params: JSONObject) throws(Skip) -> Mesh {
        guard let levels = params["levels"]?.whole, (0...6).contains(levels) else {
            throw Skip(reason: "\"levels\" must be a whole number from 0 to 6")
        }
        let scheme = params["scheme"]?.string
        try need(
            scheme == "catmull-clark" || scheme == "simple", "\"scheme\" must be \"catmull-clark\" or \"simple\"")
        try checkSize(times: 1 << (2 * levels))
        return (0..<levels).reduce(self) { mesh, _ in mesh.subdivided(smooth: scheme == "catmull-clark") }
    }

    /// One level. Vertices come out as old vertices, edge points, face points. Each corner becomes the quad
    /// (vertex, next edge point, face point, previous edge point).
    ///
    /// The smooth rules are those of Catmull and Clark, 1978. That paper has none for boundaries; the format
    /// uses the rules of cubic B-spline curves there. Loose edges stay as they are and do not affect the surface.
    func subdivided(smooth: Bool) -> Mesh {
        let t = Topology(self)
        let facePoints = faceSizes.indices.map { f in
            t.corners(of: f).reduce(Vec3.zero) { $0 + positions[corners[$1]] } / Double(faceSizes[f])
        }
        let edgePoints = (0..<t.faceEdges).map { e in
            let ends = positions[t.edges[e].a] + positions[t.edges[e].b]
            guard smooth && t.uses[e] == 2 else { return ends / 2 }
            let sides = facePoints[t.cornerFace[t.first[e]]] + facePoints[t.cornerFace[t.second[e]]]
            return (ends + sides) / 4
        }
        var out = Mesh()
        out.positions = smooth ? smoothedVertices(t, facePoints) : positions
        out.positions += edgePoints
        out.positions += facePoints
        out.faceSizes = [Int](repeating: 4, count: corners.count)
        out.corners.reserveCapacity(4 * corners.count)
        let firstEdge = positions.count, firstFace = firstEdge + t.faceEdges
        for f in faceSizes.indices {
            let face = t.corners(of: f)
            var before = firstEdge + t.cornerEdge[face.upperBound - 1]
            for c in face {
                let after = firstEdge + t.cornerEdge[c]
                out.corners += [corners[c], after, firstFace + f, before]
                before = after
            }
        }
        out.faceMaterial = faceMaterial.map { values in t.cornerFace.map { values[$0] } }
        out.faceSmooth = faceSmooth.map { values in t.cornerFace.map { values[$0] } }
        out.looseEdges = looseEdges
        if let edgeAttributes {
            var middle: [Edge: Int] = [:]
            for e in 0..<t.faceEdges { middle[t.edges[e]] = firstEdge + e }
            out.edgeAttributes = edgeAttributes.mapped { edge in
                middle[edge].map { [Edge(edge.a, $0), Edge($0, edge.b)] } ?? [edge]
            }
        }
        out.uv0 = uv0.map { Mesh.subdividedCorners($0, t) }
        out.color0 = color0.map { Mesh.subdividedCorners($0, t) }
        return out
    }

    private func smoothedVertices(_ t: Topology, _ facePoints: [Vec3]) -> [Vec3] {
        struct Around {
            var faces = 0, fans = 0, boundary = 0
            var isCrowded = false
            var faceSum = Vec3.zero, midpointSum = Vec3.zero, boundarySum = Vec3.zero
        }
        var around = [Around](repeating: Around(), count: positions.count)
        for (c, fan) in t.fans(self).enumerated() {
            let v = corners[c]
            around[v].faces += 1
            if fan == c { around[v].fans += 1 }
            around[v].faceSum += facePoints[t.cornerFace[c]]
        }
        for e in 0..<t.faceEdges {
            let edge = t.edges[e]
            let middle = (positions[edge.a] + positions[edge.b]) / 2
            for (v, other) in [(edge.a, edge.b), (edge.b, edge.a)] {
                around[v].midpointSum += middle
                if t.uses[e] == 1 {
                    around[v].boundary += 1
                    around[v].boundarySum += positions[other]
                }
                if t.uses[e] > 2 { around[v].isCrowded = true }
            }
        }
        return zip(positions, around).map { p, a in
            // Anything but one fan of faces is not a surface there, and stays.
            if a.isCrowded || a.fans != 1 { return p }
            let n = Double(a.faces)
            switch a.boundary {
            case 0:
                let f = a.faceSum / n
                let r = a.midpointSum / n * 2
                return (f + r + p * (n - 3)) / n
            case 2: return a.boundarySum / 8 + p * 0.75
            default: return p
            }
        }
    }

    /// Values of corners are averaged inside each face, never across faces.
    private static func subdividedCorners<V: SIMD>(_ values: [V], _ t: Topology) -> [V]
    where V.Scalar == Double {
        var out: [V] = []
        out.reserveCapacity(4 * values.count)
        for f in 0..<(t.starts.count - 1) {
            let face = t.corners(of: f)
            let centre = values[face].reduce(V.zero, +) / Double(face.count)
            for c in face {
                let own = values[c]
                let before = values[c > face.lowerBound ? c - 1 : face.upperBound - 1]
                out += [own, (own + values[t.next(c)]) / 2, centre, (own + before) / 2]
            }
        }
        return out
    }
}
