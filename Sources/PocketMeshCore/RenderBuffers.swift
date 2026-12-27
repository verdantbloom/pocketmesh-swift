/// What the renderer uploads, so that the renderer needs no geometry code. Positions are relative to `origin`,
/// which keeps their precision as 32-bit floats.
public struct RenderBuffers: Sendable {
    /// Nine floats per vertex, three vertices per triangle: position, normal, colour.
    public private(set) var triangles: [Float] = []
    /// Six floats per end, two ends per line: position, colour. The ground comes first.
    public private(set) var lines: [Float] = []
    /// How many of the lines are the ground and the axes.
    public private(set) var groundLines = 0
    /// Six floats per point: position, colour.
    public private(set) var points: [Float] = []
    public let origin: Vec3
    /// Everything lies within this distance of `origin`.
    public let reach: Double

    private static let selected = SIMD3<Float>(1.0, 0.55, 0.1)
    private static let edge = SIMD3<Float>(0.05, 0.06, 0.08)
    private static let surface = SIMD3<Float>(0.62, 0.65, 0.70)

    public init(_ editor: Editor) {
        let scene = editor.scene
        let bounds = scene.bounds ?? Bounds(min: Vec3(-10, -10, 0), max: Vec3(10, 10, 20))
        origin = bounds.center
        let ground = Ground(size: max(1e-3, bounds.diagonal))
        reach = origin.length + bounds.diagonal + ground.half * 2
        for line in ground.lines { append(line.from, line.to, line.color) }
        groundLines = ground.lines.count
        for item in scene.items {
            let isEdited = editor.isEditing && item.object.id == editor.activeObject?.id
            add(
                item, selection: isEdited ? editor.selection : nil,
                isSelected: !editor.isEditing && editor.selectedObjects.contains(item.object.id))
        }
    }

    private mutating func append(_ from: Vec3, _ to: Vec3, _ color: SIMD3<Float>) {
        for end in [from, to] {
            lines.append(end - origin)
            lines.append(color)
        }
    }

    /// `selection` is set for the object in Edit mode.
    private mutating func add(_ item: SceneModel.Item, selection: Selection?, isSelected: Bool) {
        let mesh = item.shape.mesh
        let chosen = selection?.converted(to: .face, in: mesh).faces ?? []
        triangles.reserveCapacity(triangles.count + 27 * item.shape.triangles.faces.count)
        for (t, face) in zip(item.shape.triangles.corners, item.shape.triangles.faces) {
            let slot = mesh.faceMaterial?[face] ?? 0
            let own = item.colors.indices.contains(slot) ? item.colors[slot] : RenderBuffers.surface
            let color = chosen.contains(face) ? (own + RenderBuffers.selected * 3) / 4 : own
            for k in 0..<3 {
                triangles.append(item.points[mesh.corners[t[k]]] - origin)
                triangles.append(item.transform.normal(item.shape.normals[t[k]]))
                triangles.append(color)
            }
        }
        let edges = selection?.converted(to: .edge, in: mesh).edges ?? []
        for edge in item.shape.topology.edges {
            let isLit = isSelected || edges.contains(edge)
            append(
                item.points[edge.a], item.points[edge.b], isLit ? RenderBuffers.selected : RenderBuffers.edge)
        }
        guard let selection, selection.kind == .vertex else { return }
        for (v, p) in item.points.enumerated() {
            points.append(p - origin)
            points.append(selection.vertices.contains(v) ? RenderBuffers.selected : RenderBuffers.edge)
        }
    }
}

extension [Float] {
    fileprivate mutating func append(_ v: Vec3) { append(v.float) }

    fileprivate mutating func append(_ v: SIMD3<Float>) {
        append(v.x)
        append(v.y)
        append(v.z)
    }
}

/// The ground at z = 0 and the X, Y and Z axes, with a spacing that suits the size of the scene.
private struct Ground {
    let half: Double
    var lines: [(from: Vec3, to: Vec3, color: SIMD3<Float>)] = []

    init(size: Double) {
        let step = powerOfTen(below: size / 2)
        let cells = 10
        half = Double(cells) * step
        let minor = SIMD3<Float>(0.24, 0.26, 0.29), major = SIMD3<Float>(0.40, 0.42, 0.46)
        for i in -cells...cells where i != 0 {
            let at = Double(i) * step
            lines.append((Vec3(at, -half, 0), Vec3(at, half, 0), minor))
            lines.append((Vec3(-half, at, 0), Vec3(half, at, 0), minor))
        }
        lines.append((Vec3(-half, 0, 0), .zero, major))
        lines.append((Vec3(0, -half, 0), .zero, major))
        lines.append((.zero, Vec3(half, 0, 0), SIMD3(0.90, 0.30, 0.30)))
        lines.append((.zero, Vec3(0, half, 0), SIMD3(0.35, 0.75, 0.35)))
        lines.append((.zero, Vec3(0, 0, half), SIMD3(0.35, 0.55, 0.95)))
    }
}
