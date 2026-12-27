/// Edges and neighbours, worked out from the corners of a mesh. Any number of faces may share an edge.
public struct Topology: Equatable, Sendable {
    /// First corner of each face, and the number of corners at the end.
    private(set) var starts: [Int] = [0]
    private(set) var cornerFace: [Int] = []
    /// The edge from each corner to the next one of its face.
    private(set) var cornerEdge: [Int] = []
    /// Edges of faces first, then loose ones.
    public private(set) var edges: [Edge] = []
    /// How many edges belong to a face.
    private(set) var faceEdges = 0
    /// How many faces use each edge.
    private(set) var uses: [Int] = []
    /// The first two corners on each edge, or -1.
    private(set) var first: [Int] = []
    private(set) var second: [Int] = []

    init(_ mesh: Mesh) {
        // Per vertex, a chain of the edges whose smaller end it is. Faster than hashing pairs.
        var chain = [Int](repeating: -1, count: mesh.positions.count)
        var link: [Int] = []
        starts.reserveCapacity(mesh.faceSizes.count + 1)
        cornerFace.reserveCapacity(mesh.corners.count)
        cornerEdge.reserveCapacity(mesh.corners.count)

        var c = 0
        for (f, n) in mesh.faceSizes.enumerated() {
            let start = c
            while c < start + n {
                let next = c + 1 < start + n ? c + 1 : start
                let e = add(Edge(mesh.corners[c], mesh.corners[next]), &chain, &link)
                if uses[e] == 0 { first[e] = c } else if uses[e] == 1 { second[e] = c }
                uses[e] += 1
                cornerFace.append(f)
                cornerEdge.append(e)
                c += 1
            }
            starts.append(c)
        }
        faceEdges = edges.count
        let loose = mesh.looseEdges ?? []
        for i in stride(from: 0, to: loose.count, by: 2) {
            _ = add(Edge(loose[i], loose[i + 1]), &chain, &link)
        }
    }

    /// The number of the edge, which is new if it was not there yet.
    private mutating func add(_ edge: Edge, _ chain: inout [Int], _ link: inout [Int]) -> Int {
        var e = chain[edge.a]
        while e >= 0 {
            if edges[e].b == edge.b { return e }
            e = link[e]
        }
        e = edges.count
        link.append(chain[edge.a])
        chain[edge.a] = e
        edges.append(edge)
        uses.append(0)
        first.append(-1)
        second.append(-1)
        return e
    }

    func corners(of face: Int) -> Range<Int> { starts[face]..<starts[face + 1] }

    /// The corner after `c` in its face.
    func next(_ c: Int) -> Int {
        let f = cornerFace[c]
        return c + 1 < starts[f + 1] ? c + 1 : starts[f]
    }

    /// Joins the corners around each vertex that can be reached from one another across edges with exactly
    /// two faces for which `crossable` holds. The result names one corner of the group for every corner.
    func fans(_ mesh: Mesh, crossable: (_ edge: Int) -> Bool = { _ in true }) -> [Int] {
        var parent = Array(mesh.corners.indices)
        func find(_ start: Int) -> Int {
            var c = start
            while parent[c] != c {
                parent[c] = parent[parent[c]]
                c = parent[c]
            }
            return c
        }
        func join(_ a: Int, _ b: Int) {
            let root = find(b)
            parent[find(a)] = root
        }
        for e in 0..<faceEdges where uses[e] == 2 && crossable(e) {
            let a = first[e], b = second[e]
            let sameWay = mesh.corners[a] == mesh.corners[b]
            join(a, sameWay ? b : next(b))
            join(next(a), sameWay ? next(b) : b)
        }
        return mesh.corners.indices.map(find)
    }
}
