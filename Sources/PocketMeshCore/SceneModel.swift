/// The visible objects after their modifiers, placed in the world: what is drawn and what a tap can hit.
public struct SceneModel: Sendable {
    /// A mesh with everything derived from it.
    struct Shape: Sendable {
        let source: Mesh
        let modifiers: [Modifier]
        let mesh: Mesh
        let issues: [String]
        let topology: Topology
        let triangles: Triangulation
        let normals: [Vec3]

        init(_ source: Mesh, _ modifiers: [Modifier], reusing old: Shape?) {
            self.source = source
            self.modifiers = modifiers
            let (mesh, issues) = source.applying(modifiers)
            self.mesh = mesh
            self.issues = issues
            // Comparing lists that share their storage takes no time, so moving vertices keeps the topology.
            if let old, old.mesh.corners == mesh.corners, old.mesh.faceSizes == mesh.faceSizes,
                old.mesh.looseEdges == mesh.looseEdges, old.mesh.positions.count == mesh.positions.count
            {
                topology = old.topology
            } else {
                topology = Topology(mesh)
            }
            triangles = Triangulation(mesh)
            normals = mesh.cornerNormals(topology, groups: mesh.normalGroups(topology))
        }
    }

    struct Item: Sendable {
        let object: Document.Object
        let transform: Transform
        let shape: Shape
        /// The vertices in the world.
        let points: [Vec3]
        /// The colour of each material slot.
        let colors: [SIMD3<Float>]
    }

    let items: [Item]
    /// The modifiers that were skipped, a sentence for each.
    public let issues: [String]
    /// Nil when there is nothing to see.
    public let bounds: Bounds?

    /// The object in `editing` is shown without its modifiers, because its own vertices are being worked on.
    init(_ document: Document, editing: String? = nil, reusing old: SceneModel? = nil) {
        let transforms = document.worldTransforms()
        items = document.objects.compactMap { object in
            guard object.isVisible || object.id == editing, let source = document.geometry(of: object) else { return nil }
            let modifiers = object.id == editing ? [] : object.modifiers
            let before = old?.items.first { $0.object.id == object.id }?.shape
            let shape =
                before.flatMap { $0.source == source && $0.modifiers == modifiers ? $0 : nil }
                ?? Shape(source, modifiers, reusing: before)
            let transform = transforms[object.id]!
            return Item(
                object: object, transform: transform, shape: shape, points: shape.mesh.positions.map(transform.point),
                colors: object.materialSlots.map(document.viewColor))
        }
        issues = items.flatMap { item in item.shape.issues.map { "\(quoted(item.object.name)): \($0)" } }
        bounds = Bounds(items.lazy.flatMap(\.points))
    }

    /// How much there is to see, after modifiers.
    public var counts: (vertices: Int, edges: Int, faces: Int) {
        items.reduce((0, 0, 0)) { sum, item in
            (sum.0 + item.points.count, sum.1 + item.shape.topology.edges.count, sum.2 + item.shape.mesh.faceSizes.count)
        }
    }

    func item(_ id: String?) -> Item? { items.first { $0.object.id == id } }
}

extension Document {
    fileprivate func viewColor(_ material: String) -> SIMD3<Float> {
        let color = materials.first { $0.id == material }?.json["baseColor"]?.array?.compactMap(\.double) ?? []
        guard color.count == 4 else { return SIMD3(1, 1, 1) }
        // The file has linear light, the screen does not. The square root is close enough for a preview.
        return SIMD3(color[0], color[1], color[2]).clamped(lowerBound: .zero, upperBound: .one).squareRoot().float
    }
}

extension SIMD3 where Scalar == Double {
    var float: SIMD3<Float> { SIMD3<Float>(self) }
}

// MARK: - Picking

extension SceneModel {
    /// How near a tap must be to a vertex or an edge, in points. About half a fingertip.
    static let reach = 22.0

    /// What the viewer sees near one place on the screen.
    struct Pick {
        private let scene: SceneModel
        private let camera: OrbitCamera
        private let place: Vec2
        private let radius: Double
        /// A little depth that does not count as being behind something.
        private let slack: Double
        /// The triangles that come within the radius, flat on the screen.
        private var near: [(item: Int, face: Int, a: Vec2, b: Vec2, c: Vec2, depth: Vec3)] = []

        init(_ scene: SceneModel, at screen: Vec2, camera: OrbitCamera, viewSize: Vec2) {
            self.scene = scene
            self.camera = camera
            place = camera.inPlane(screen, viewSize: viewSize)
            radius = SceneModel.reach * camera.millimetresPerPoint(viewSize)
            slack = camera.millimetresPerPoint(viewSize) / 2
            let low = place - radius, high = place + radius
            for (i, item) in scene.items.enumerated() {
                let flat = item.points.map(camera.inPlane)
                let corners = item.shape.mesh.corners
                for (t, face) in zip(item.shape.triangles.corners, item.shape.triangles.faces) {
                    let va = corners[t.x], vb = corners[t.y], vc = corners[t.z]
                    let a = flat[va], b = flat[vb], c = flat[vc]
                    if max(a.x, b.x, c.x) < low.x || min(a.x, b.x, c.x) > high.x { continue }
                    if max(a.y, b.y, c.y) < low.y || min(a.y, b.y, c.y) > high.y { continue }
                    let depth = Vec3(
                        camera.nearness(item.points[va]), camera.nearness(item.points[vb]),
                        camera.nearness(item.points[vc]))
                    near.append((i, face, a, b, c, depth))
                }
            }
        }

        /// The nearest face at a place in the view plane, seen from either side.
        private func hit(_ p: Vec2) -> (item: Int, face: Int, depth: Double)? {
            var best: (item: Int, face: Int, depth: Double)?
            for t in near {
                let whole = (t.b - t.a).cross(t.c - t.a)
                if whole == 0 { continue }
                let u = (t.b - p).cross(t.c - p) / whole
                let v = (t.c - p).cross(t.a - p) / whole
                let w = 1 - u - v
                // The slack makes a ray through the seam of two triangles hit at least one.
                if min(u, v, w) < -1e-9 { continue }
                let depth = t.depth.dot(Vec3(u, v, w))
                if best.map({ $0.depth < depth }) ?? true { best = (t.item, t.face, depth) }
            }
            return best
        }

        func face() -> (object: String, face: Int)? {
            hit(place).map { (scene.items[$0.item].object.id, $0.face) }
        }

        /// The nearest of these to the finger that no face hides.
        private func firstVisible(_ found: [(index: Int, gap: Double, point: Vec3)]) -> Int? {
            found.sorted { $0.gap < $1.gap }.first { candidate in
                guard let front = hit(camera.inPlane(candidate.point)) else { return true }
                return camera.nearness(candidate.point) >= front.depth - slack
            }?.index
        }

        func vertex(of item: Item) -> Int? {
            firstVisible(
                item.points.enumerated().compactMap { i, p in
                    let gap = (camera.inPlane(p) - place).length
                    return gap <= radius ? (i, gap, p) : nil
                })
        }

        func edge(of item: Item) -> Edge? {
            let edges = item.shape.topology.edges
            let found = edges.enumerated().compactMap { i, edge -> (index: Int, gap: Double, point: Vec3)? in
                let p = item.points[edge.a], q = item.points[edge.b]
                let a = camera.inPlane(p), along = camera.inPlane(q) - a
                let squared = along.dot(along)
                let s = squared > 0 ? min(1, max(0, (place - a).dot(along) / squared)) : 0
                let gap = (a + along * s - place).length
                return gap <= radius ? (i, gap, p + (q - p) * s) : nil
            }
            return firstVisible(found).map { edges[$0] }
        }
    }
}
