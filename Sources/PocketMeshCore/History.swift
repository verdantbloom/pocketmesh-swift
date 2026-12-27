/// Snapshots for undo. States share the storage of whatever did not change between them, so a step costs only
/// the lists it changed.
struct History: Sendable {
    /// Everything undo brings back.
    struct State: Equatable, Sendable {
        var document: Document
        var isEditing = false
        var selectedObjects: Set<String> = []
        /// The object that Edit mode works on: the one selected last.
        var activeObject: String?
        var selection = Selection(.face)
    }

    private struct Step: Sendable {
        let id: Int
        /// What led here from the step before.
        let label: String
        var state: State
        /// Bytes this step does not share with the one before.
        let cost: Int
    }

    private var steps: [Step]
    private var at = 0
    private var made = 0
    private let budget: Int

    init(_ state: State, budget: Int = 256 << 20) {
        steps = [Step(id: 0, label: "", state: state, cost: 0)]
        self.budget = budget
    }

    /// Names the current step. Saving remembers it, to know later whether anything changed.
    var current: Int { steps[at].id }
    var undoLabel: String? { at > 0 ? steps[at].label : nil }
    var redoLabel: String? { at + 1 < steps.count ? steps[at + 1].label : nil }

    /// `before` may differ from the last step in what is selected, and undo comes back to exactly that.
    mutating func record(_ label: String, before: State, after: State) {
        steps[at].state = before
        steps.removeSubrange((at + 1)...)
        made += 1
        steps.append(Step(id: made, label: label, state: after, cost: after.document.cost(beside: before.document)))
        at += 1
        var total = steps.reduce(0) { $0 + $1.cost }
        while total > budget && at > 1 {
            steps.removeFirst()
            at -= 1
            total -= steps[0].cost
        }
    }

    mutating func undo() -> State? {
        guard at > 0 else { return nil }
        at -= 1
        return steps[at].state
    }

    mutating func redo() -> State? {
        guard at + 1 < steps.count else { return nil }
        at += 1
        return steps[at].state
    }
}

extension Document {
    /// Roughly how many bytes this document needs next to `other`.
    fileprivate func cost(beside other: Document) -> Int {
        func size<T: Equatable>(_ new: [T]?, _ old: [T]?) -> Int {
            // Shared storage compares equal at once.
            new == old ? 0 : (new?.count ?? 0) * MemoryLayout<T>.stride
        }
        let before = Dictionary(other.meshes.map { ($0.id, $0.geometry) }, uniquingKeysWith: { a, _ in a })
        // The rest of a document is small: a rough number per object is enough.
        return meshes.reduce(1000 * (objects.count + 1)) { sum, mesh in
            let new = mesh.geometry, old = before[mesh.id]
            let lists = [
                size(new.positions, old?.positions), size(new.faceSizes, old?.faceSizes),
                size(new.corners, old?.corners), size(new.faceMaterial, old?.faceMaterial),
                size(new.faceSmooth, old?.faceSmooth), size(new.looseEdges, old?.looseEdges),
                size(new.edgeAttributes?.edges, old?.edgeAttributes?.edges), size(new.uv0, old?.uv0),
                size(new.color0, old?.color0),
            ]
            return lists.reduce(sum, +)
        }
    }
}
