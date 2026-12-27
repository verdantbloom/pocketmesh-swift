/// Selected parts of one mesh, all of one kind.
public struct Selection: Equatable, Sendable {
    public enum Kind: String, CaseIterable, Sendable { case vertex, edge, face }

    public private(set) var kind: Kind
    /// Only the set that fits `kind` is ever filled.
    public private(set) var vertices: Set<Int> = []
    public private(set) var edges: Set<Edge> = []
    public private(set) var faces: Set<Int> = []

    init(_ kind: Kind) { self.kind = kind }

    static func all(_ kind: Kind, of mesh: Mesh) -> Selection {
        var out = Selection(kind)
        switch kind {
        case .vertex: out.vertices = Set(mesh.positions.indices)
        case .edge: out.edges = Set(Topology(mesh).edges)
        case .face: out.faces = Set(mesh.faceSizes.indices)
        }
        return out
    }

    public var count: Int { vertices.count + edges.count + faces.count }
    public var isEmpty: Bool { count == 0 }

    /// Every vertex that belongs to something selected.
    func allVertices(in mesh: Mesh) -> Set<Int> {
        switch kind {
        case .vertex: return vertices
        case .edge: return Set(edges.flatMap { [$0.a, $0.b] })
        case .face:
            let t = Topology(mesh)
            return Set(faces.flatMap { t.corners(of: $0).map { mesh.corners[$0] } })
        }
    }

    /// The same selection in another kind. A selected thing takes its parts along; parts make a larger thing
    /// only when all of them are selected.
    func converted(to kind: Kind, in mesh: Mesh) -> Selection {
        if kind == self.kind { return self }
        let t = Topology(mesh)
        let vertices = allVertices(in: mesh)
        var out = Selection(kind)
        switch (self.kind, kind) {
        case (_, .vertex): out.vertices = vertices
        case (.face, .edge): out.edges = Set(faces.flatMap { t.corners(of: $0).map { t.edges[t.cornerEdge[$0]] } })
        case (_, .edge): out.edges = Set(t.edges.filter { vertices.contains($0.a) && vertices.contains($0.b) })
        case (.edge, .face):
            out.faces = Set(mesh.faceSizes.indices.filter { f in
                t.corners(of: f).allSatisfy { edges.contains(t.edges[t.cornerEdge[$0]]) }
            })
        case (_, .face):
            out.faces = Set(mesh.faceSizes.indices.filter { f in
                t.corners(of: f).allSatisfy { vertices.contains(mesh.corners[$0]) }
            })
        }
        return out
    }

    /// What tapping an element does: it becomes the selection, or, when `adding`, joins or leaves it.
    mutating func tap(vertex: Int, adding: Bool) { vertices.tap(vertex, adding: adding) }
    mutating func tap(edge: Edge, adding: Bool) { edges.tap(edge, adding: adding) }
    mutating func tap(face: Int, adding: Bool) { faces.tap(face, adding: adding) }
}

extension Set {
    mutating func tap(_ element: Element, adding: Bool) {
        if !adding {
            self = [element]
        } else if remove(element) == nil {
            insert(element)
        }
    }
}
