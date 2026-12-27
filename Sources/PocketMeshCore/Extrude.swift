extension Mesh {
    /// Extrudes faces as regions, by distance 0. Every region of faces joined by edges gets new vertices at the
    /// old places and a wall along each edge of its outline. The faces keep their numbers and sit on the new
    /// vertices, so moving those is all that is left to do.
    ///
    /// A region that touches no other face, such as a single quad, leaves a turned-over copy behind, so that
    /// moving it gives a closed solid. A region without an outline is a whole body and is only moved.
    ///
    /// `normal` is the average of the faces, weighted by area.
    func extruding(_ faces: Set<Int>) -> (mesh: Mesh, normal: Vec3) {
        let t = Topology(self)
        // All corners on the edges of the chosen faces, those of other faces included.
        var isOnChosen = [Bool](repeating: false, count: t.faceEdges)
        for face in faces { for c in t.corners(of: face) { isOnChosen[t.cornerEdge[c]] = true } }
        var cornersOnEdge: [Int: [Int]] = [:]
        for (c, e) in t.cornerEdge.enumerated() where isOnChosen[e] { cornersOnEdge[e, default: []].append(c) }

        var out = self
        var newEdges: [Edge: [Edge]] = [:]
        var sum = Vec3.zero
        for region in Mesh.regions(of: faces, t, cornersOnEdge) {
            for face in region { sum += newell(t.corners(of: face)) }
            let inside = region.flatMap { Array(t.corners(of: $0)) }
            var outline: [Int] = []
            var isAttached = false
            for c in inside {
                let others = cornersOnEdge[t.cornerEdge[c]]!.filter { $0 != c }
                if others.contains(where: { faces.contains(t.cornerFace[$0]) }) { continue }
                outline.append(c)
                if !others.isEmpty { isAttached = true }
            }
            if outline.isEmpty { continue }

            var copy: [Int: Int] = [:]
            for c in inside {
                let v = corners[c]
                if copy[v] == nil {
                    copy[v] = out.positions.count
                    out.positions.append(positions[v])
                }
                out.corners[c] = copy[v]!
            }
            for c in inside {
                let edge = t.edges[t.cornerEdge[c]]
                newEdges[edge, default: []].append(Edge(copy[edge.a]!, copy[edge.b]!))
            }
            for c in outline {
                let next = t.next(c)
                let a = corners[c], b = corners[next]
                out.appendFace([a, b, copy[b]!, copy[a]!], from: t.cornerFace[c], corners: [c, next, next, c])
            }
            if !isAttached {
                for face in region {
                    let from = Array(t.corners(of: face).reversed())
                    out.appendFace(from.map { corners[$0] }, from: face, corners: from)
                }
            }
        }
        if let attributes = edgeAttributes {
            // The new edges take over the attributes. An old edge keeps its own while something still uses it.
            let left = Set(Topology(out).edges)
            out.edgeAttributes = attributes.mapped { edge in
                guard let new = newEdges[edge] else { return [edge] }
                return left.contains(edge) ? [edge] + new : new
            }
        }
        out.removeUnused(faces.flatMap { t.corners(of: $0).map { corners[$0] } })
        // Opposite faces cancel out. Then any fixed direction will do.
        return (out, sum.direction ?? Vec3(0, 0, 1))
    }

    /// Groups faces that are joined by an edge.
    private static func regions(of faces: Set<Int>, _ t: Topology, _ cornersOnEdge: [Int: [Int]]) -> [[Int]] {
        var left = faces
        var out: [[Int]] = []
        for first in faces.sorted() where left.remove(first) != nil {
            var region = [first]
            var at = 0
            while at < region.count {
                for c in t.corners(of: region[at]) {
                    for other in cornersOnEdge[t.cornerEdge[c]]! {
                        if let face = left.remove(t.cornerFace[other]) { region.append(face) }
                    }
                }
                at += 1
            }
            out.append(region)
        }
        return out
    }

    /// Removes those of the given vertices that nothing uses any more.
    private mutating func removeUnused(_ candidates: [Int]) {
        var isRemoved = [Bool](repeating: false, count: positions.count)
        for v in candidates { isRemoved[v] = true }
        for v in corners { isRemoved[v] = false }
        for v in looseEdges ?? [] { isRemoved[v] = false }
        guard isRemoved.contains(true) else { return }
        var place: [Int] = []
        var kept: [Vec3] = []
        for (v, p) in positions.enumerated() {
            place.append(kept.count)
            if !isRemoved[v] { kept.append(p) }
        }
        positions = kept
        corners = corners.map { place[$0] }
        looseEdges = looseEdges?.map { place[$0] }
        // Attributes may be listed for a pair of vertices that is not an edge.
        edgeAttributes = edgeAttributes?.mapped { edge in
            isRemoved[edge.a] || isRemoved[edge.b] ? [] : [Edge(place[edge.a], place[edge.b])]
        }
    }
}
