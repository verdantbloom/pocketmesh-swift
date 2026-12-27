import Testing

@testable import PocketMeshCore

private let view = Vec2(400, 600)

private func camera(_ editor: Editor, yaw: Double = -60, pitch: Double = 30) -> OrbitCamera {
    var camera = OrbitCamera()
    camera.yaw = yaw
    camera.pitch = pitch
    camera.fit(editor.scene.bounds!, viewSize: view)
    return camera
}

/// Where a world point is on the screen.
private func screen(_ p: Vec3, _ camera: OrbitCamera) -> Vec2 {
    let q = camera.inPlane(p) / camera.millimetresPerPoint(view)
    return Vec2(view.x / 2 + q.x, view.y / 2 - q.y)
}

/// Repeats the same numbers on every run.
private struct Dice: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

@Suite struct EditorTests {
    /// The standard cube in Edit mode.
    private func editing(_ kind: Selection.Kind) -> Editor {
        var editor = Editor()
        editor.selectAll()
        editor.setEditing(true)
        editor.setKind(kind)
        return editor
    }

    @Test func selectExtrudeUndoRedo() {
        var editor = Editor()
        let c = camera(editor)
        #expect(!editor.canEdit && !editor.hasChanges)
        editor.tap(at: view / 2, camera: c, viewSize: view)
        #expect(editor.activeObject?.name == "Cube")
        editor.setEditing(true)
        editor.tap(at: screen(Vec3(0, 0, 20), c), camera: c, viewSize: view)
        #expect(editor.selection.faces == [1])
        editor.beginExtrude()
        #expect(editor.tool?.lock == .normal && editor.tool?.label == "Extrude")
        editor.setDistance(10)
        editor.confirmTool()
        func measured() -> Measures { Measures(editor.document.flattened().mesh) }
        #expect(measured().counts == [12, 20, 10])
        #expect(measured().isClosed && isClose(measured().volume, 12000))
        #expect(editor.selection.faces == [1], "the top stays selected")
        #expect(editor.hasChanges && editor.undoLabel == "Extrude")
        let after = editor.document
        editor.undo()
        #expect(editor.document == .cube() && editor.selection.faces == [1] && editor.isEditing && !editor.hasChanges)
        #expect(editor.undoLabel == nil && editor.redoLabel == "Extrude")
        editor.redo()
        #expect(editor.document == after)
        editor.markSaved(editor.step)
        #expect(!editor.hasChanges)
        editor.undo()
        #expect(editor.hasChanges)
    }

    @Test func tapsFindWhatIsInFrontAndOnlyThat() {
        var editor = editing(.vertex)
        let c = camera(editor)
        // Seen from yaw -60 and above, vertex 3 (-x, +y) on the floor is behind the cube.
        for v in 0..<8 {
            editor.selectNothing()
            let p = editor.scene.items[0].points[v]
            editor.tap(at: screen(p, c), camera: c, viewSize: view)
            #expect(editor.selection.vertices == (v == 3 ? [] : [v]), "vertex \(v)")
        }
        editor.tap(at: screen(Vec3(10, -10, 20), c) + Vec2(12, -9), camera: c, viewSize: view)
        #expect(editor.selection.vertices == [5], "a finger is not exact")
        editor.setKind(.edge)
        editor.tap(at: screen(Vec3(10, 0, 20), c), camera: c, viewSize: view)
        #expect(editor.selection.edges == [Edge(5, 6)])
        editor.setKind(.face)
        for (place, face) in [(Vec3(0, 0, 20), 1), (Vec3(0, -10, 10), 2), (Vec3(10, 0, 10), 3)] {
            editor.tap(at: screen(place, c), camera: c, viewSize: view)
            #expect(editor.selection.faces == [face])
        }
        editor.tap(at: Vec2(2, 2), camera: c, viewSize: view)
        #expect(editor.selection.isEmpty)
    }

    @Test func addingToTheSelection() {
        var editor = editing(.face)
        let c = camera(editor)
        editor.addsToSelection = true
        let top = screen(Vec3(0, 0, 20), c), side = screen(Vec3(0, -10, 10), c)
        editor.tap(at: top, camera: c, viewSize: view)
        editor.tap(at: side, camera: c, viewSize: view)
        editor.tap(at: Vec2(2, 2), camera: c, viewSize: view)
        #expect(editor.selection.faces == [1, 2])
        editor.tap(at: top, camera: c, viewSize: view)
        #expect(editor.selection.faces == [2])
    }

    @Test func changingTheKindOfSelection() {
        var editor = editing(.face)
        let c = camera(editor)
        editor.tap(at: screen(Vec3(0, 0, 20), c), camera: c, viewSize: view)
        editor.setKind(.edge)
        #expect(editor.selection.edges.count == 4)
        editor.setKind(.vertex)
        #expect(editor.selection.vertices == [4, 5, 6, 7])
        editor.setKind(.face)
        #expect(editor.selection.faces == [1])
        editor.setKind(.vertex)
        editor.tap(at: screen(Vec3(10, -10, 20), c), camera: c, viewSize: view)
        editor.setKind(.edge)
        #expect(editor.selection.isEmpty)
    }

    @Test func aDragMovesWhatIsUnderTheFinger() {
        var editor = editing(.vertex)
        let c = camera(editor)
        let corner = Vec3(10, -10, 20), start = screen(corner, c)
        editor.tap(at: start, camera: c, viewSize: view)
        editor.beginMove()
        editor.dragTool(from: start, to: start + Vec2(30, 0), camera: c, viewSize: view)
        editor.dragTool(from: start + Vec2(30, 0), to: start + Vec2(30, -40), camera: c, viewSize: view)
        let free = editor.scene.items[0].points[5]
        #expect((screen(free, c) - (start + Vec2(30, -40))).length < 1e-9)
        editor.setLock(.z)
        let locked = editor.scene.items[0].points[5]
        #expect(locked.x == 10 && locked.y == -10 && isClose(locked.z, free.z))
        editor.setDistance(0)
        editor.dragTool(from: start, to: start + Vec2(0, -40), camera: c, viewSize: view)
        #expect(isClose(screen(editor.scene.items[0].points[5], c).y, start.y - 40))
        editor.setDistance(7.5)
        #expect(editor.tool?.distance == 7.5)
        editor.confirmTool()
        #expect(editor.document.meshes[0].geometry.positions[5] == Vec3(10, -10, 27.5))
        #expect(editor.document.meshes[0].geometry.positions[4] == Vec3(-10, -10, 20))
    }

    @Test func anAxisTowardsTheViewerDoesNotRunAway() {
        var editor = editing(.face)
        let c = camera(editor, pitch: 90)
        editor.selectAll()
        editor.beginMove()
        editor.setLock(.z)
        editor.dragTool(from: .zero, to: Vec2(50, 50), camera: c, viewSize: view)
        #expect(editor.tool?.distance == 0)
    }

    @Test func cancellingAndDoingNothingLeaveNoTrace() {
        var editor = editing(.face)
        let c = camera(editor)
        editor.tap(at: screen(Vec3(0, 0, 20), c), camera: c, viewSize: view)
        for confirm in [false, true] {
            editor.beginExtrude()
            #expect(editor.undoLabel == nil && !editor.canExtrude)
            if !confirm { editor.setDistance(5) }
            // Nothing else may happen while a tool runs.
            editor.undo()
            editor.setEditing(false)
            editor.selectNothing()
            #expect(editor.tool != nil && editor.isEditing && editor.selection.faces == [1])
            confirm ? editor.confirmTool() : editor.cancelTool()
            #expect(editor.document == .cube() && !editor.hasChanges && editor.tool == nil && editor.selection.faces == [1])
        }
        editor.beginMove()
        editor.setLock(.x)
        editor.setDistance(.nan)
        editor.setDistance(1e300)
        #expect(editor.tool?.distance == 0)
    }

    private let family = """
        {"format":"pocketmesh","version":1,"materials":[],"meshes":[{"id":"m","positions":[0,0,0,1,0,0,0,1,0],
         "faceSizes":[3],"corners":[0,1,2]}],"objects":[
         {"id":"a","mesh":"m","translate":[0,0,0],"rotate":[0,0,90],"scale":[2,2,2]},
         {"id":"b","parent":"a","mesh":"m","translate":[5,0,0],"rotate":[0,0,0],"scale":[1,1,1]},
         {"id":"c","mesh":null,"translate":[0,0,0],"rotate":[0,0,0],"scale":[1,1,1]}]}
        """

    @Test func childrenMoveOnceAndTheWayTheyWereAsked() throws {
        var editor = Editor(try parse(family))
        editor.selectAll()
        #expect(editor.selectedObjects == ["a", "b"])
        editor.beginMove()
        editor.setLock(.x)
        editor.setDistance(3)
        editor.confirmTool()
        #expect(editor.document.objects.map(\.translate) == [Vec3(3, 0, 0), Vec3(5, 0, 0), .zero])
        // The child alone: 4 along the world's X, although its parent is turned and twice as large.
        editor.selectNothing()
        let before = editor.scene.item("b")!.points[0]
        let c = camera(editor, pitch: 90)
        editor.tap(at: screen(before + Vec3(-0.5, 0.5, 0), c), camera: c, viewSize: view)
        #expect(editor.selectedObjects == ["b"])
        editor.beginMove()
        editor.setLock(.x)
        editor.setDistance(4)
        #expect(isClose(editor.scene.item("b")!.points[0], before + Vec3(4, 0, 0)))
        editor.confirmTool()
        editor.setEditing(true)
        editor.selectAll()
        editor.beginExtrude()
        editor.setDistance(2)
        #expect(isClose(editor.scene.item("b")!.points.map(\.z).max()!, 2), "distances are in the world, not in the object")
    }

    @Test func editModeShowsTheMeshWithoutItsModifiers() throws {
        let text = Document.cube().text().replacingOccurrences(
            of: #""modifiers": []"#,
            with: #""modifiers": [{"id":"x","type":"subdivide","enabled":true,"params":{"levels":2,"scheme":"catmull-clark"}}]"#)
        var editor = Editor(try parse(text))
        #expect(editor.scene.items[0].points.count == 98)
        editor.selectAll()
        editor.setEditing(true)
        #expect(editor.scene.items[0].points.count == 8)
        editor.setEditing(false)
        #expect(editor.scene.items[0].points.count == 98)
    }

    @Test func addingACube() {
        var editor = Editor()
        editor.addCube()
        #expect(editor.document.objects.map(\.id) == ["object1", "object2"] && editor.selectedObjects == ["object2"])
        let m = Measures(editor.document.flattened().mesh)
        #expect(m.isClosed && isClose(m.volume, 16000) && m.bounds!.max.x == 40)
        editor.undo()
        #expect(editor.document == .cube())
    }

    @Test func randomEditingNeverBreaksAMesh() throws {
        for seed in 1...20 as ClosedRange<UInt64> {
            var dice = Dice(state: seed)
            var editor = editing(.face)
            var states = [editor.document]
            for _ in 0..<25 {
                let mesh = editor.document.meshes[0].geometry
                editor.setKind(Selection.Kind.allCases.randomElement(using: &dice)!)
                editor.selectNothing()
                editor.addsToSelection = true
                var c = camera(editor)
                for _ in 0..<Int.random(in: 1...6, using: &dice) {
                    c.yaw = .random(in: 0..<360, using: &dice)
                    c.pitch = .random(in: -90...90, using: &dice)
                    let place = Vec2(.random(in: 100...300, using: &dice), .random(in: 200...400, using: &dice))
                    editor.tap(at: place, camera: c, viewSize: view)
                }
                if editor.selection.isEmpty { continue }
                editor.canExtrude && Bool.random(using: &dice) ? editor.beginExtrude() : editor.beginMove()
                let label = editor.tool!.label
                editor.dragTool(from: .zero, to: Vec2(.random(in: 1...50, using: &dice), 20), camera: c, viewSize: view)
                editor.confirmTool()
                if editor.document == states.last { continue }
                states.append(editor.document)
                let new = editor.document.meshes[0].geometry
                #expect(faults(new) == [])
                let before = Measures(mesh), after = Measures(new)
                #expect(after.isClosed, "seed \(seed)")
                if label == "Move" { #expect(before.faces == after.faces && mesh.corners == new.corners) }
                #expect(try parse(editor.document.text()) == editor.document)
            }
            for old in states.dropLast().reversed() {
                editor.undo()
                #expect(editor.document == old)
            }
            #expect(editor.undoLabel == nil)
            for new in states.dropFirst() {
                editor.redo()
                #expect(editor.document == new)
            }
            #expect(editor.redoLabel == nil)
        }
    }

    @Test func historyForgetsTheOldestSteps() {
        var state = History.State(document: .cube())
        var history = History(state, budget: 10_000)
        for i in 1...50 {
            let before = state
            state.document.meshes[0].geometry.positions[0].x = Double(i)
            history.record("Step \(i)", before: before, after: state)
        }
        var steps = 0
        while let old = history.undo() {
            steps += 1
            #expect(old.document.meshes[0].geometry.positions[0].x == Double(50 - steps))
        }
        #expect(steps > 1 && steps < 10)
    }
}

@Suite struct RenderBuffersTests {
    @Test func theCubeAndItsSelection() {
        var editor = Editor()
        func colors(_ list: [Float], _ stride: Int, from: Int = 0) -> Int {
            Set(Swift.stride(from: from, to: list.count, by: stride).map { [list[$0 + stride - 3], list[$0 + stride - 1]] }).count
        }
        var b = RenderBuffers(editor)
        #expect(b.triangles.count == 12 * 27 && b.lines.count == (12 + b.groundLines) * 12 && b.points.isEmpty)
        #expect(colors(b.triangles, 9) == 1 && colors(b.lines, 6, from: b.groundLines * 12) == 1)
        editor.selectAll()
        editor.setEditing(true)
        editor.setKind(.vertex)
        editor.selectAll()
        b = RenderBuffers(editor)
        #expect(b.points.count == 8 * 6)
        let c = camera(editor)
        editor.tap(at: screen(Vec3(10, -10, 20), c), camera: c, viewSize: view)
        b = RenderBuffers(editor)
        #expect(colors(b.points, 6) == 2)
        editor.setKind(.face)
        editor.tap(at: screen(Vec3(0, 0, 20), c), camera: c, viewSize: view)
        b = RenderBuffers(editor)
        #expect(colors(b.triangles, 9) == 2 && b.points.isEmpty && colors(b.lines, 6, from: b.groundLines * 12) == 2)
        for (list, size) in [(b.triangles, 9), (b.lines, 6)] {
            for i in stride(from: 0, to: list.count, by: size) {
                #expect(Vec3(Double(list[i]), Double(list[i + 1]), Double(list[i + 2])).length <= b.reach)
            }
        }
    }
}

@Suite struct TouchTests {
    @Test func aShortTouchIsATap() {
        var touches = TouchTracker()
        touches.began(1, at: Vec2(50, 60), time: 0)
        #expect(touches.moved([1: Vec2(54, 63)]) == nil)
        #expect(touches.ended(1, time: 0.2) == .tap(fingers: 1, at: Vec2(50, 60)))
        touches.began(2, at: .zero, time: 1)
        #expect(touches.ended(2, time: 2) == nil, "too long")
        touches.began(3, at: .zero, time: 3)
        touches.began(4, at: Vec2(80, 0), time: 3.02)
        #expect(touches.ended(3, time: 3.1) == nil)
        #expect(touches.ended(4, time: 3.12) == .tap(fingers: 2, at: .zero))
    }

    @Test func aMoveIsADragAndNeverATap() {
        var touches = TouchTracker()
        touches.began(1, at: Vec2(0, 0), time: 0)
        #expect(touches.moved([1: Vec2(6, 0)]) == nil)
        #expect(touches.moved([1: Vec2(12, 0)]) == .drag(from: [Vec2(6, 0)], to: [Vec2(12, 0)]))
        // A second finger joins without a jump.
        touches.began(2, at: Vec2(100, 0), time: 0.1)
        #expect(touches.moved([2: Vec2(101, 0)]) == .drag(from: [Vec2(12, 0), Vec2(100, 0)], to: [Vec2(12, 0), Vec2(101, 0)]))
        #expect(touches.ended(1, time: 0.2) == nil)
        #expect(touches.moved([2: Vec2(103, 0)]) == .drag(from: [Vec2(101, 0)], to: [Vec2(103, 0)]))
        #expect(touches.ended(2, time: 0.3) == nil)
        touches.began(5, at: .zero, time: 1)
        touches.cancelled()
        #expect(touches.ended(5, time: 1.1) == nil)
    }
}

@Suite struct CameraTests {
    @Test func theMatrixAgreesWithTheMeasuring() {
        var c = OrbitCamera()
        c.fit(Bounds(min: Vec3(5, 5, 5), max: Vec3(30, 40, 50)), viewSize: view)
        let origin = Vec3(1, 2, 3)
        let m = c.clipMatrix(origin: origin, depth: 1000, viewSize: view)
        for p in [Vec3(5, 6, 7), Vec3(30, 0, -4), .zero] {
            let q = SIMD3<Float>(p - origin)
            let clip = m[0] * q.x + m[1] * q.y + m[2] * q.z + m[3]
            let x = (Double(clip.x) + 1) / 2 * view.x, y = (1 - Double(clip.y)) / 2 * view.y
            #expect((screen(p, c) - Vec2(x, y)).length < 0.01)
            #expect(isClose(c.inPlane(screen(p, c), viewSize: view).x, c.inPlane(p).x))
        }
        // Nearer things have a smaller depth.
        let near = m[2] * Float(c.toViewer.z * 10) + m[1] * Float(c.toViewer.y * 10) + m[0] * Float(c.toViewer.x * 10)
        #expect(near.z < 0 && c.nearness(c.target + c.toViewer) > 0)
    }

    @Test func fingersOrbitPanAndZoom() {
        let start = OrbitCamera()
        var c = start
        c.drag(from: [Vec2(0, 0)], to: [Vec2(40, 10)], viewSize: view)
        #expect(c.yaw != start.yaw && c.pitch > start.pitch && c.target == start.target && c.halfHeight == start.halfHeight)
        c = start
        // Two points in the plane of the screen stay under the fingers that hold them.
        let p = c.right * 10, q = c.right * -10 + c.up * 8
        let old = [screen(p, c), screen(q, c)]
        let middle = Vec2(150, 200)
        let new = old.map { middle + ($0 - (old[0] + old[1]) / 2) * 1.5 }
        c.drag(from: old, to: new, viewSize: view)
        #expect(isClose(c.halfHeight, start.halfHeight / 1.5))
        #expect((screen(p, c) - new[0]).length < 1e-6 && (screen(q, c) - new[1]).length < 1e-6)
        c.orbit(by: Vec2(0, 1e6), viewSize: view)
        #expect(c.pitch == 90)
    }

    @Test func aSmallerViewKeepsTheScale() {
        var c = OrbitCamera()
        let before = c.millimetresPerPoint(Vec2(400, 700))
        c.resize(from: Vec2(400, 700), to: Vec2(400, 500))
        #expect(isClose(c.millimetresPerPoint(Vec2(400, 500)), before))
        c.resize(from: Vec2(400, 500), to: Vec2(400, 700))
        #expect(isClose(c.halfHeight, 50))
        c.resize(from: Vec2(400, 700), to: Vec2(800, 400))
        #expect(isClose(c.millimetresPerPoint(Vec2(800, 400)), before))
    }
}
