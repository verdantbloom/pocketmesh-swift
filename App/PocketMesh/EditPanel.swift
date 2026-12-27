import PocketMeshCore
import SwiftUI

/// Modes, selection and tools, or the running tool. Both have the same rows, so that starting a tool does not
/// move the 3D view.
struct EditPanel: View {
    let store: EditorStore
    /// For a picture that others will see.
    let hidesNames: Bool

    private static let row = 44.0

    var body: some View {
        VStack(spacing: 8) {
            StatusLines(editor: store.editor, hidesNames: hidesNames)
            if let tool = store.editor.tool {
                DistanceField(store: store, tool: tool).frame(height: EditPanel.row)
                lockPicker(tool).frame(height: EditPanel.row)
                HStack {
                    wide("Cancel", "xmark") { $0.cancelTool() }.buttonStyle(.bordered)
                    wide("Done", "checkmark") { $0.confirmTool() }.buttonStyle(.borderedProminent)
                }
                .frame(height: EditPanel.row)
            } else {
                modePicker.frame(height: EditPanel.row)
                Group {
                    if store.editor.isEditing {
                        kindPicker
                    } else {
                        wide("Add cube", "plus") { $0.addCube() }.buttonStyle(.bordered)
                    }
                }
                .frame(height: EditPanel.row)
                HStack {
                    tool("Move", "arrow.up.and.down.and.arrow.left.and.right") { $0.beginMove() }
                        .disabled(!store.editor.hasSelection)
                    if store.editor.isEditing {
                        tool("Extrude", "square.stack.3d.up") { $0.beginExtrude() }
                            .disabled(!store.editor.canExtrude)
                    }
                    if store.editor.hasSelection {
                        tool("None", "circle.dashed") { $0.selectNothing() }
                    } else {
                        tool("All", "checkmark.circle") { $0.selectAll() }
                    }
                    Toggle(isOn: Binding(get: { store.editor.addsToSelection }, set: { on in store.edit { $0.addsToSelection = on } })) {
                        ToolLabel(name: "Multiple", image: "plus.circle")
                    }
                    .toggleStyle(.button)
                    .accessibilityHint("Taps then add to the selection or take away from it.")
                }
                .buttonStyle(.bordered)
                .frame(height: EditPanel.row)
            }
        }
        .frame(maxWidth: 500)
        .frame(maxWidth: .infinity)
    }

    private func wide(_ name: String, _ image: String, _ change: @escaping (inout Editor) -> Void) -> some View {
        Button { store.edit(change) } label: { Label(name, systemImage: image).frame(maxWidth: .infinity) }
    }

    private func tool(_ name: String, _ image: String, _ change: @escaping (inout Editor) -> Void) -> some View {
        Button { store.edit(change) } label: { ToolLabel(name: name, image: image) }
    }

    private var modePicker: some View {
        Picker("Mode", selection: Binding(get: { store.editor.isEditing }, set: { on in store.edit { $0.setEditing(on) } })) {
            Text("Object").tag(false)
            Text("Edit").tag(true)
        }
        .pickerStyle(.segmented)
        // Edit mode needs an object to work on.
        .disabled(!store.editor.isEditing && !store.editor.canEdit)
    }

    private var kindPicker: some View {
        Picker("Select", selection: Binding(get: { store.editor.selection.kind }, set: { kind in store.edit { $0.setKind(kind) } })) {
            Text("Vertex").tag(Selection.Kind.vertex)
            Text("Edge").tag(Selection.Kind.edge)
            Text("Face").tag(Selection.Kind.face)
        }
        .pickerStyle(.segmented)
    }

    private func lockPicker(_ tool: MoveTool) -> some View {
        Picker("Direction", selection: Binding(get: { tool.lock }, set: { lock in store.edit { $0.setLock(lock) } })) {
            ForEach(tool.locks, id: \.self) { Text($0.name).tag($0) }
        }
        .pickerStyle(.segmented)
    }
}

extension MoveTool.Lock {
    fileprivate var name: String {
        switch self {
        case .free: "Free"
        case .x: "X"
        case .y: "Y"
        case .z: "Z"
        case .normal: "Normal"
        }
    }
}

private struct ToolLabel: View {
    let name: String
    let image: String

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: image).imageScale(.medium).frame(height: 18).accessibilityHidden(true)
            Text(name).font(.caption2).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }
}

/// What is selected, and how large the scene is.
private struct StatusLines: View {
    let editor: Editor
    let hidesNames: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(selected).font(.callout).lineLimit(1).accessibilityIdentifier("selected")
            let c = editor.scene.counts
            Text("\(count(c.vertices, "vertex", "vertices")) · \(count(c.edges, "edge", "edges")) · \(count(c.faces, "face", "faces"))")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("counts")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func count(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }

    private var selected: String {
        if editor.isEditing {
            let n = editor.selection.count
            switch editor.selection.kind {
            case .vertex: return n == 0 ? "Tap a vertex to select it" : count(n, "vertex", "vertices") + " selected"
            case .edge: return n == 0 ? "Tap an edge to select it" : count(n, "edge", "edges") + " selected"
            case .face: return n == 0 ? "Tap a face to select it" : count(n, "face", "faces") + " selected"
            }
        }
        let n = editor.selectedObjects.count
        if n == 1, !hidesNames, let object = editor.activeObject { return "\(object.name) selected" }
        return n == 0 ? "Tap an object to select it" : count(n, "object", "objects") + " selected"
    }
}

/// The running tool: how far it has gone, to read or to type.
private struct DistanceField: View {
    let store: EditorStore
    let tool: MoveTool

    @State private var text = ""
    @FocusState private var isTyping: Bool

    private var unit: DisplayUnit { store.editor.document.displayUnit }

    private func shown(_ millimetres: Double) -> String {
        (millimetres / unit.millimetres).formatted(.number.precision(.fractionLength(0...3)).grouping(.never))
    }

    var body: some View {
        HStack {
            Text(tool.label).font(.headline).accessibilityIdentifier("tool")
            Spacer()
            if let distance = tool.distance {
                // Empty while typing starts, with the old value in grey, so that nothing has to be deleted first.
                TextField("Distance", text: $text, prompt: Text(shown(distance)))
                    .keyboardType(.numbersAndPunctuation)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .multilineTextAlignment(.trailing)
                    .textFieldStyle(.roundedBorder)
                    .font(.body.monospacedDigit())
                    .frame(width: 130)
                    .focused($isTyping)
                    .accessibilityIdentifier("distance")
                    .onAppear { text = shown(distance) }
                    .onChange(of: isTyping) { text = isTyping ? "" : shown(tool.distance ?? 0) }
                    .onChange(of: distance) { if !isTyping { text = shown(distance) } }
                    .onChange(of: text) { if isTyping { apply() } }
                Text(unit.rawValue).foregroundStyle(.secondary)
            } else {
                let o = tool.offset
                Text("\(shown(o.x)), \(shown(o.y)), \(shown(o.z)) \(unit.rawValue)")
                    .font(.callout.monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .accessibilityIdentifier("offset")
            }
        }
    }

    private func apply() {
        let plain = text.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "\u{2212}", with: "-")
        guard let value = Double(plain) else { return }
        let distance = value * unit.millimetres
        store.edit { $0.setDistance(distance) }
    }
}
