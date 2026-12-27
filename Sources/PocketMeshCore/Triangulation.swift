/// Every face split into n - 2 triangles that use all of its corners.
struct Triangulation: Equatable, Sendable {
    /// Three corner indices (into `Mesh.corners`) per triangle.
    private(set) var corners: [SIMD3<Int>] = []
    /// The face each triangle came from.
    private(set) var faces: [Int] = []

    init(_ mesh: Mesh) {
        corners.reserveCapacity(mesh.corners.count - 2 * mesh.faceSizes.count)
        faces.reserveCapacity(corners.capacity)
        var start = 0
        for (f, n) in mesh.faceSizes.enumerated() {
            switch n {
            case 3: corners.append(SIMD3(start, start + 1, start + 2))
            case 4: splitQuad(mesh, start)
            default: clipEars(mesh, start..<(start + n))
            }
            for _ in 0..<(n - 2) { faces.append(f) }
            start += n
        }
    }

    /// Along the shorter diagonal, and from the first to the third corner on a tie, as the format asks.
    private mutating func splitQuad(_ mesh: Mesh, _ s: Int) {
        func squared(_ i: Int, _ j: Int) -> Double {
            let d = mesh.positions[mesh.corners[i]] - mesh.positions[mesh.corners[j]]
            return d.dot(d)
        }
        if squared(s, s + 2) <= squared(s + 1, s + 3) {
            corners.append(SIMD3(s, s + 1, s + 2))
            corners.append(SIMD3(s, s + 2, s + 3))
        } else {
            corners.append(SIMD3(s, s + 1, s + 3))
            corners.append(SIMD3(s + 1, s + 2, s + 3))
        }
    }

    /// Ear clipping on the Newell plane. An ear is a corner that turns left and whose triangle holds no other
    /// remaining corner, not even on its border. That keeps corners in the middle of a straight side, so the
    /// result stays joined to the neighbours. Bent or self-crossing faces may run out of ears; then the
    /// corner that turns left the most is taken.
    private mutating func clipEars(_ mesh: Mesh, _ face: Range<Int>) {
        let n = face.count
        let normal = mesh.newell(face)
        // Dropping the axis along which the face is thinnest changes neither turns nor containment.
        var drop = 0
        for k in 1..<3 where abs(normal[k]) > abs(normal[drop]) { drop = k }
        let u = (drop + 1) % 3, v = (drop + 2) % 3
        let sign: Double = normal[drop] < 0 ? -1 : 1
        let origin = mesh.positions[mesh.corners[face.lowerBound]]
        let points = face.map { c in
            let p = mesh.positions[mesh.corners[c]] - origin
            return Vec2(p[u], sign * p[v])
        }
        let size = points.reduce(0) { max($0, abs($1.x), abs($1.y)) }
        let tiny = 1e-12 * size * size
        var next = (0..<n).map { ($0 + 1) % n }
        var previous = (0..<n).map { ($0 + n - 1) % n }

        func turn(_ a: Int, _ b: Int, _ c: Int) -> Double { (points[b] - points[a]).cross(points[c] - points[a]) }
        func isEar(_ b: Int) -> Bool {
            let a = previous[b], c = next[b]
            if turn(a, b, c) <= tiny { return false }
            var p = next[c]
            while p != a {
                let q = points[p]
                let onCorner = q == points[a] || q == points[b] || q == points[c]
                if !onCorner && turn(a, b, p) >= -tiny && turn(b, c, p) >= -tiny && turn(c, a, p) >= -tiny {
                    return false
                }
                p = next[p]
            }
            return true
        }

        var at = 0
        for left in stride(from: n, to: 3, by: -1) {
            var ear: Int?
            var widest = at
            var b = at
            for _ in 0..<left {
                if isEar(b) {
                    ear = b
                    break
                }
                if turn(previous[b], b, next[b]) > turn(previous[widest], widest, next[widest]) { widest = b }
                b = next[b]
            }
            let cut = ear ?? widest
            let a = previous[cut], c = next[cut]
            corners.append(SIMD3(a, cut, c) &+ face.lowerBound)
            next[a] = c
            previous[c] = a
            // Going on after the next corner gives better shapes than a fan around one corner.
            at = next[c]
        }
        corners.append(SIMD3(previous[at], at, next[at]) &+ face.lowerBound)
    }
}
