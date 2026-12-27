/// A pair of vertices. The smaller index always comes first, so equal edges compare equal.
public struct Edge: Hashable, Comparable, Sendable {
    public let a: Int
    public let b: Int

    public init(_ a: Int, _ b: Int) {
        self.a = min(a, b)
        self.b = max(a, b)
    }

    public static func < (l: Edge, r: Edge) -> Bool { (l.a, l.b) < (r.a, r.b) }
}

/// Polygons as the file format stores them. A plain value: copies share their storage until one is changed.
public struct Mesh: Equatable, Sendable {
    public var positions: [Vec3] = []
    /// Corners per face, each at least 3.
    public var faceSizes: [Int] = []
    /// Vertex of every corner, faces one after the other.
    public var corners: [Int] = []
    /// An index into the object's material slots.
    public var faceMaterial: [Int]?
    public var faceSmooth: [Bool]?
    /// Pairs of vertices.
    public var looseEdges: [Int]?
    public var edgeAttributes: EdgeAttributes?
    public var uv0: [Vec2]?
    public var color0: [Vec4]?

    public init() {}

    public init(positions: [Vec3], faces: [[Int]]) {
        self.positions = positions
        faceSizes = faces.map(\.count)
        corners = faces.flatMap { $0 }
    }

    public struct EdgeAttributes: Equatable, Sendable {
        /// Pairs of vertices. The other lists have one entry per pair.
        public var edges: [Int] = []
        public var crease: [Double]?
        public var sharp: [Bool]?
        public var seam: [Bool]?

        /// Gives the attributes of each edge to the edges that `expand` names for it, sorted as the format asks.
        func mapped(_ expand: (Edge) -> [Edge]) -> EdgeAttributes {
            var entries: [(edge: Edge, from: Int)] = []
            for i in 0..<(edges.count / 2) {
                for edge in expand(Edge(edges[2 * i], edges[2 * i + 1])) { entries.append((edge, i)) }
            }
            entries.sort { ($0.edge, $0.from) < ($1.edge, $1.from) }
            var kept: [(edge: Edge, from: Int)] = []
            for entry in entries where kept.last?.edge != entry.edge { kept.append(entry) }
            var out = EdgeAttributes()
            out.edges = kept.flatMap { [$0.edge.a, $0.edge.b] }
            out.crease = crease.map { values in kept.map { values[$0.from] } }
            out.sharp = sharp.map { values in kept.map { values[$0.from] } }
            out.seam = seam.map { values in kept.map { values[$0.from] } }
            return out
        }
    }

    /// Adds a face that takes its attributes from face `face` and from one existing corner per new corner.
    mutating func appendFace(_ vertices: [Int], from face: Int, corners source: [Int]) {
        corners += vertices
        faceSizes.append(vertices.count)
        if let value = faceMaterial?[face] { faceMaterial?.append(value) }
        if let value = faceSmooth?[face] { faceSmooth?.append(value) }
        for c in source {
            if let value = uv0?[c] { uv0?.append(value) }
            if let value = color0?[c] { color0?.append(value) }
        }
    }

    /// A box of six quads on the ground (z = 0), around the Z axis.
    public static func cube(size: Double) -> Mesh {
        let h = size / 2
        let ring = [Vec2(-h, -h), Vec2(h, -h), Vec2(h, h), Vec2(-h, h)]
        return Mesh(
            positions: ring.map { Vec3($0.x, $0.y, 0) } + ring.map { Vec3($0.x, $0.y, size) },
            faces: [[0, 3, 2, 1], [4, 5, 6, 7], [0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7]])
    }
}

/// Counts and sizes of a mesh.
public struct Measures: Equatable, Sendable {
    public let vertices: Int
    public let edges: Int
    public let faces: Int
    /// Every edge joins exactly two faces, which run along it in opposite directions.
    public let isClosed: Bool
    /// Only means something when the mesh is closed.
    public let volume: Double
    public let area: Double
    /// Nil without vertices.
    public let bounds: Bounds?

    public init(_ mesh: Mesh) {
        let t = Topology(mesh)
        vertices = mesh.positions.count
        edges = t.edges.count
        faces = mesh.faceSizes.count
        isClosed =
            !mesh.faceSizes.isEmpty
            && (0..<t.faceEdges).allSatisfy {
                t.uses[$0] == 2 && mesh.corners[t.first[$0]] != mesh.corners[t.second[$0]]
            }
        bounds = Bounds(mesh.positions)
        // Measured from a point near the mesh, so that a mesh far from the origin loses no accuracy.
        let origin = bounds?.min ?? .zero
        var volume = 0.0, area = 0.0
        for corners in Triangulation(mesh).corners {
            let a = mesh.positions[mesh.corners[corners.x]] - origin
            let b = mesh.positions[mesh.corners[corners.y]] - origin
            let c = mesh.positions[mesh.corners[corners.z]] - origin
            area += (b - a).cross(c - a).length / 2
            volume += a.dot(b.cross(c)) / 6
        }
        self.volume = volume
        self.area = area
    }
}
