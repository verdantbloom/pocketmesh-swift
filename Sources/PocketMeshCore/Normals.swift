extension Mesh {
    /// Newell normal of a face, given its corners. Its length is twice the area.
    func newell(_ face: Range<Int>) -> Vec3 {
        // Relative to the first corner, for accuracy.
        let origin = positions[corners[face.lowerBound]]
        var sum = Vec3.zero
        var previous = positions[corners[face.upperBound - 1]] - origin
        for c in face {
            let p = positions[corners[c]] - origin
            sum += previous.cross(p)
            previous = p
        }
        return sum
    }

    /// Names one corner for every group of corners that shares a normal. Corners of flat faces stand alone;
    /// smooth faces are split at sharp edges.
    func normalGroups(_ t: Topology) -> [Int] {
        guard let smooth = faceSmooth, smooth.contains(true) else { return Array(corners.indices) }
        var sharp: Set<Edge> = []
        if let attributes = edgeAttributes, let flags = attributes.sharp {
            for (i, isSharp) in flags.enumerated() where isSharp {
                sharp.insert(Edge(attributes.edges[2 * i], attributes.edges[2 * i + 1]))
            }
        }
        return t.fans(self) { e in
            smooth[t.cornerFace[t.first[e]]] && smooth[t.cornerFace[t.second[e]]]
                && (sharp.isEmpty || !sharp.contains(t.edges[e]))
        }
    }

    /// Unit normal per corner: the face's own for flat faces, the average weighted by area for smooth ones.
    /// A face without area gets (0, 0, 1), so that every normal has a length of 1.
    func cornerNormals(_ t: Topology, groups: [Int]) -> [Vec3] {
        var sums = [Vec3](repeating: .zero, count: corners.count)
        for f in faceSizes.indices {
            let n = newell(t.corners(of: f))
            for c in t.corners(of: f) { sums[groups[c]] += n }
        }
        return groups.map { sums[$0].direction ?? Vec3(0, 0, 1) }
    }
}
