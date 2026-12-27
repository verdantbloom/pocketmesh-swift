/// The whole modeler without its screen: a document, what is selected, the running tool, and undo.
public struct Editor: Sendable {
    private var state: History.State
    private var history: History
    private var savedStep: Int?

    public private(set) var scene: SceneModel
    public private(set) var tool: MoveTool?
    /// Taps then add to the selection or take away from it. Fingers have no Shift key.
    public var addsToSelection = false

    /// A new document counts as saved until something is changed, because there is nothing to lose. One that was
    /// recovered does not.
    public init(_ document: Document = .cube(), isSaved: Bool = true) {
        state = History.State(document: document)
        history = History(state)
        savedStep = isSaved ? history.current : nil
        scene = SceneModel(document)
    }

    public var document: Document { state.document }
    public var isEditing: Bool { state.isEditing }
    public var selection: Selection { state.selection }
    public var selectedObjects: Set<String> { state.selectedObjects }
    public var activeObject: Document.Object? { document.object(state.activeObject) }
    public var hasChanges: Bool { step != savedStep }

    /// Names what the document is now. It changes with every finished edit, and undo brings the old name back.
    public var step: Int { history.current }

    /// Says that what the document was at `step` is in a file. Editing may have gone on while it was written.
    public mutating func markSaved(_ step: Int) { savedStep = step }

    private mutating func refresh() {
        scene = SceneModel(document, editing: isEditing ? state.activeObject : nil, reusing: scene)
    }

    // MARK: Undo

    public var undoLabel: String? { tool == nil ? history.undoLabel : nil }
    public var redoLabel: String? { tool == nil ? history.redoLabel : nil }

    public mutating func undo() {
        guard tool == nil, let old = history.undo() else { return }
        state = old
        refresh()
    }

    public mutating func redo() {
        guard tool == nil, let new = history.redo() else { return }
        state = new
        refresh()
    }

    // MARK: Modes and selection

    /// Can Edit mode start? It needs an object with a mesh.
    public var canEdit: Bool { activeObject.flatMap(document.geometry) != nil }

    public mutating func setEditing(_ on: Bool) {
        guard tool == nil, on != isEditing, !on || canEdit else { return }
        state.isEditing = on
        if on {
            state.selectedObjects = [state.activeObject!]
            state.selection = Selection(state.selection.kind)
        }
        refresh()
    }

    public mutating func setKind(_ kind: Selection.Kind) {
        guard tool == nil, isEditing, let mesh = editedMesh else { return }
        state.selection = selection.converted(to: kind, in: mesh)
    }

    private var editedMesh: Mesh? { activeObject.flatMap(document.geometry) }

    public var hasSelection: Bool { isEditing ? !selection.isEmpty : !selectedObjects.isEmpty }

    public mutating func selectAll() {
        guard tool == nil else { return }
        if isEditing, let mesh = editedMesh {
            state.selection = .all(selection.kind, of: mesh)
        } else {
            state.selectedObjects = Set(scene.items.map(\.object.id))
            if !selectedObjects.contains(state.activeObject ?? "") { state.activeObject = scene.items.last?.object.id }
        }
    }

    public mutating func selectNothing() {
        guard tool == nil else { return }
        if isEditing {
            state.selection = Selection(selection.kind)
        } else {
            state.selectedObjects = []
            state.activeObject = nil
        }
    }

    /// A tap on the 3D view. It selects, and beside everything it clears the selection.
    public mutating func tap(at place: Vec2, camera: OrbitCamera, viewSize: Vec2) {
        guard tool == nil, viewSize.min() > 0 else { return }
        let pick = SceneModel.Pick(scene, at: place, camera: camera, viewSize: viewSize)
        let adding = addsToSelection
        if !isEditing {
            guard let id = pick.face()?.object else {
                if !adding { selectNothing() }
                return
            }
            state.selectedObjects.tap(id, adding: adding)
            state.activeObject = selectedObjects.contains(id) ? id : document.objects.last { selectedObjects.contains($0.id) }?.id
            return
        }
        guard let item = scene.item(state.activeObject) else { return }
        switch selection.kind {
        case .vertex:
            if let vertex = pick.vertex(of: item) { return state.selection.tap(vertex: vertex, adding: adding) }
        case .edge:
            if let edge = pick.edge(of: item) { return state.selection.tap(edge: edge, adding: adding) }
        case .face:
            if let hit = pick.face(), hit.object == item.object.id {
                return state.selection.tap(face: hit.face, adding: adding)
            }
        }
        if !adding { selectNothing() }
    }

    // MARK: Changing things

    /// Adds a cube beside everything else and selects it.
    public mutating func addCube() {
        guard tool == nil, !isEditing else { return }
        let before = state
        let size = 20.0
        let place = scene.bounds.map { Vec3($0.max.x + size, 0, 0) } ?? .zero
        let id = state.document.add(.cube(size: size), name: "Cube \(document.objects.count + 1)", at: place)
        state.selectedObjects = [id]
        state.activeObject = id
        history.record("Add cube", before: before, after: state)
        refresh()
    }

    public mutating func beginMove() {
        guard tool == nil, hasSelection else { return }
        if isEditing, let mesh = editedMesh {
            begin(MoveTool(label: "Move", before: state, vertices: selection.allVertices(in: mesh)))
        } else {
            begin(MoveTool(label: "Move", before: state, objects: outermostSelected()))
        }
    }

    public var canExtrude: Bool { tool == nil && isEditing && !selection.faces.isEmpty }

    /// Pulls the selected faces out. They start locked to their own direction.
    public mutating func beginExtrude() {
        guard canExtrude, let object = activeObject, let mesh = editedMesh, let place = document.meshIndex(of: object)
        else { return }
        let before = state
        let (extruded, normal) = mesh.extruding(selection.faces)
        state.document.meshes[place].geometry = extruded
        // The faces keep their numbers, so the selection still holds.
        let vertices = selection.allVertices(in: extruded)
        let direction = document.worldTransforms()[object.id]!.normal(normal)
        begin(MoveTool(label: "Extrude", before: before, base: document, vertices: vertices, normal: direction))
    }

    private mutating func begin(_ tool: MoveTool) {
        self.tool = tool
        refresh()
    }

    /// A child of a selected object moves with it already.
    private func outermostSelected() -> [String] {
        var isInside: Set<String> = []
        var out: [String] = []
        for o in document.objects {
            if let parent = o.parent, isInside.contains(parent) || selectedObjects.contains(parent) {
                isInside.insert(o.id)
            } else if selectedObjects.contains(o.id) {
                out.append(o.id)
            }
        }
        return out
    }

    // MARK: The running tool

    public mutating func setLock(_ lock: MoveTool.Lock) {
        tool?.setLock(lock)
        applyTool()
    }

    /// Sets how far to go along the locked axis, in millimetres.
    public mutating func setDistance(_ distance: Double) {
        guard distance.isFinite, abs(distance) <= 1e9 else { return }
        tool?.setDistance(distance)
        applyTool()
    }

    public mutating func dragTool(from old: Vec2, to new: Vec2, camera: OrbitCamera, viewSize: Vec2) {
        guard viewSize.min() > 0 else { return }
        tool?.drag(by: new - old, camera: camera, viewSize: viewSize)
        applyTool()
    }

    private mutating func applyTool() {
        guard let tool else { return }
        state.document = tool.result(isEditing ? activeObject : nil)
        refresh()
    }

    /// Keeps the result as one step of undo. A tool that moved nothing leaves everything as it was; an extrusion
    /// by 0 would only leave invisible faces behind.
    public mutating func confirmTool() {
        guard let tool else { return }
        if tool.offset == .zero { return cancelTool() }
        self.tool = nil
        history.record(tool.label, before: tool.before, after: state)
    }

    public mutating func cancelTool() {
        guard let tool else { return }
        self.tool = nil
        state = tool.before
        refresh()
    }
}

/// A move in progress. It always starts again from the document it began with, so errors never add up.
public struct MoveTool: Sendable {
    public enum Lock: Hashable, Sendable {
        case free, x, y, z
        /// The direction of the extruded faces.
        case normal
    }

    public let label: String
    let before: History.State
    private let base: Document
    private var vertices: Set<Int> = []
    private var objects: [String] = []
    private var normal: Vec3?
    public private(set) var lock = Lock.free
    /// How far things have moved, in the world.
    public private(set) var offset = Vec3.zero

    init(
        label: String, before: History.State, base: Document? = nil, vertices: Set<Int> = [], objects: [String] = [],
        normal: Vec3? = nil
    ) {
        self.label = label
        self.before = before
        self.base = base ?? before.document
        self.vertices = vertices
        self.objects = objects
        self.normal = normal
        if normal != nil { lock = .normal }
    }

    public var locks: [Lock] { normal == nil ? [.free, .x, .y, .z] : [.normal, .x, .y, .z, .free] }

    private var axis: Vec3? {
        switch lock {
        case .free: nil
        case .x: .unit(0)
        case .y: .unit(1)
        case .z: .unit(2)
        case .normal: normal
        }
    }

    /// Along the locked axis. Nil when free.
    public var distance: Double? { axis.map { offset.dot($0) } }

    /// Keeps the part of the move that runs along the new axis.
    mutating func setLock(_ new: Lock) {
        guard locks.contains(new) else { return }
        lock = new
        if let axis { offset = axis * offset.dot(axis) }
    }

    mutating func setDistance(_ distance: Double) {
        if let axis { offset = axis * distance }
    }

    mutating func drag(by d: Vec2, camera: OrbitCamera, viewSize: Vec2) {
        if let axis {
            offset += axis * camera.distance(along: axis, by: d, viewSize: viewSize)
        } else {
            offset += camera.move(by: d, viewSize: viewSize)
        }
    }

    /// `edited` is the object whose vertices move. Without one, whole objects do.
    func result(_ edited: Document.Object?) -> Document {
        var out = base
        let transforms = base.worldTransforms()
        if let edited {
            guard let place = base.meshIndex(of: edited), let local = transforms[edited.id]!.inverseVector(offset)
            else { return base }
            for v in vertices { out.meshes[place].geometry.positions[v] += local }
            return out
        }
        for i in out.objects.indices where objects.contains(out.objects[i].id) {
            let parent = out.objects[i].parent.flatMap { transforms[$0] } ?? Transform()
            if let local = parent.inverseVector(offset) { out.objects[i].translate += local }
        }
        return out
    }
}
