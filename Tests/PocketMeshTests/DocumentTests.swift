import Feedback
import Foundation
import Testing

@testable import PocketMeshCore

private let triangle = #""positions":[0,0,0,1,0,0,0,1,0],"faceSizes":[3],"corners":[0,1,2]"#

/// A document around one mesh and any objects, each written as JSON.
private func document(mesh: String = triangle, objects: [String] = [object()], more: String = "") -> String {
    #"{"format":"pocketmesh","version":1,"materials":[{"id":"red"}],"meshes":[{"id":"m","# + mesh
        + #"}],"objects":["# + objects.joined(separator: ",") + "]" + more + "}"
}

private func object(_ id: String = "o", _ more: String = #""parent":null"#, scale: String = "[1,1,1]") -> String {
    #"{"id":"\#(id)","mesh":"m","translate":[0,0,0],"rotate":[0,0,0],"scale":\#(scale),\#(more)}"#
}

/// Meshes with one mistake each, and what the message must say.
private let wrongMeshes: [(String, String)] = [
    (#""positions":[0,0,0,1,0,0,0,1,0],"faceSizes":[3],"corners":[0,1,3]"#, "\"corners\" entry 2 is 3"),
    (#""positions":[0,0,0,1,0,0,0,1,0],"faceSizes":[3],"corners":[0,1,-1]"#, "\"corners\" entry 2 is -1"),
    (#""positions":[0,0,0,1,0,0,0,1,0],"faceSizes":[3],"corners":[0,1,1.5]"#, "\"corners\" entry 2 is 1.5"),
    (#""positions":[0,0,0,1,0,0],"faceSizes":[2],"corners":[0,1]"#, "face 0 has 2 corners"),
    (#""positions":[0,0,0,1,0,0,0,1,0],"faceSizes":[3],"corners":[0,1,1]"#, "face 0 uses vertex 1 more than once"),
    (#""positions":[0,0,0,1,0,0,0,1,0],"faceSizes":[4],"corners":[0,1,2]"#, "does not match the sum"),
    (#""positions":[0,0,0,1,0,0,0,1,0],"faceSizes":[9223372036854775806,3],"corners":[0,1,2]"#, "does not match the sum"),
    (#""positions":[0,0],"faceSizes":[],"corners":[]"#, "x, y and z"),
    (#""positions":[0,0,1e999],"faceSizes":[],"corners":[]"#, "finite number"),
    (#""positions":[0,0,"1"],"faceSizes":[],"corners":[]"#, "finite number, not \"1\""),
    (#""faceSizes":[],"corners":[]"#, "\"positions\" must be a list of numbers, not nothing"),
    (triangle + #","faceMaterial":[0,0]"#, "\"faceMaterial\" has 2 numbers, but 1 are needed, one for each face"),
    (triangle + #","faceSmooth":[2]"#, "not 0 or 1"),
    (triangle + #","looseEdges":[0,0]"#, "joins vertex 0 to itself"),
    (triangle + #","looseEdges":[0,1,2]"#, "pairs"),
    (triangle + #","edgeAttrs":{"edges":[0,1],"crease":[1,1]}"#, "\"crease\" has 2 numbers"),
    (triangle + #","cornerAttrs":{"uv0":[0,0]}"#, "\"uv0\" has 2 numbers, but 6 are needed"),
    (triangle + #","cornerAttrs":[]"#, "\"cornerAttrs\" must be an object"),
]

/// The same for lists of objects.
private let wrongObjects: [([String], String)] = [
    ([object("a"), object("a")], "Object \"a\": this id is used more than once"),
    ([object("a", #""parent":"b""#), object("b")], "Object \"a\": parent \"b\" comes later"),
    ([object("a", #""parent":"a""#)], "is the object itself"),
    ([object("a", #""parent":"x""#)], "parent \"x\" does not exist"),
    ([object("a", #""materialSlots":["red","blue"]"#)], "material \"blue\" does not exist"),
    ([object("a", scale: "[1,0,1]")], "\"scale\" must not contain 0"),
    ([object("a", scale: "[1,1]")], "\"scale\" has 2 numbers, but 3 are needed"),
    ([object("a", #""modifiers":[{"id":"x","type":"mirror","enabled":1,"params":{}}]"#)], "Object \"a\": modifier \"x\": \"enabled\""),
    ([object("a", #""modifiers":[{"id":"x","type":"boolean","enabled":true,"params":{"operand":"b"}}]"#), object("b")], "operand \"b\" comes later"),
    (["7"], "Object number 1 must be an object, not 7"),
]

@Suite struct DocumentTests {
    @Test func aNewCubeIsWhatTheSpecSays() throws {
        let document = try parse(Document.cube(size: 20).text())
        #expect(document.objects.count == 1)
        let m = Measures(document.flattened().mesh)
        #expect(m.counts == [8, 12, 6])
        #expect(m.isClosed && isClose(m.volume, 8000) && isClose(m.area, 2400))
        #expect(m.bounds == Bounds(min: Vec3(-10, -10, 0), max: Vec3(10, 10, 20)))
        #expect(document == Document.cube(size: 20))
    }

    @Test(arguments: wrongMeshes)
    func aWrongMeshIsRefused(mesh: String, reason: String) {
        let found = problems(document(mesh: mesh))
        #expect(found.count == 1 && found[0].hasPrefix("Mesh \"m\": ") && found[0].contains(reason), "\(found)")
    }

    @Test(arguments: wrongObjects)
    func aWrongObjectIsRefused(objects: [String], reason: String) {
        let found = problems(document(objects: objects))
        #expect(found.count == 1 && found[0].contains(reason), "\(found)")
    }

    @Test func otherFilesAreRefused() {
        #expect(problems("hello") == ["This file cannot be read. Near line 1, a value is not valid."])
        #expect(problems("{\n\n\"a\": NaN}")[0].contains("Near line 3"))
        #expect(problems("[]") == ["This is not a pocketmesh document."])
        #expect(problems(#"{"format":"pocketcad","version":1}"#) == ["This is not a pocketmesh document."])
        #expect(problems(#"{"format":"pocketmesh","version":2}"#)[0].contains("needs a newer app"))
        #expect(problems(#"{"format":"pocketmesh"}"#)[0].contains("version nothing"))
        // Everything that is wrong is listed, up to a limit.
        #expect(problems(#"{"format":"pocketmesh","version":1}"#).count == 3)
        let many = (0..<200).map { _ in "1" }
        #expect(problems(document(objects: many)).count == 50)
    }

    @Test func uglyButValidMeshesLoad() throws {
        for mesh in [
            // Three faces on one edge.
            #""positions":[0,0,0,0,0,1,1,0,0,0,1,0,-1,0,0],"faceSizes":[3,3,3],"corners":[0,1,2,0,1,3,0,1,4]"#,
            // Two faces that share only a vertex.
            #""positions":[0,0,0,1,0,0,0,1,0,-1,0,0,0,-1,0],"faceSizes":[3,3],"corners":[0,1,2,0,3,4]"#,
            // A loose edge and a loose vertex.
            #""positions":[0,0,0,1,0,0,5,5,5],"faceSizes":[],"corners":[],"looseEdges":[1,0]"#,
            #""positions":[],"faceSizes":[],"corners":[]"#,
        ] {
            let loaded = try parse(document(mesh: mesh))
            #expect(faults(loaded.meshes[0].geometry) == [])
            #expect(try parse(loaded.text()) == loaded)
            // Nothing that works on a scene may trip over them.
            _ = RenderBuffers(Editor(loaded))
            #expect(try loaded.glb().count > 20)
        }
    }

    /// Keys this app has never heard of, everywhere a file can have them.
    private static let strange = """
        {"later":{"a":[1,{"b":null}],"big":123456789012345678901234567890},"format":"pocketmesh","version":1.0,
         "materials":[{"id":"red","shine":[1.50]}],
         "meshes":[{"uv7":[0],"id":"m",\(triangle),"edgeAttrs":{"edges":[0,1],"crease":[0.5],"glue":[3]},
                    "cornerAttrs":{"uv0":[0,0,1,0,0,1],"tangent":[1,2,3]}}],
         "objects":[{"id":"o","mesh":"m","translate":[0,0,0],"rotate":[0,0,0],"scale":[1,1,1],"hue":7,
                     "modifiers":[{"id":"x","type":"melt","enabled":true,"params":{"heat":{"c":100}},"note":"hi"}]}],
         "extras":{"mesh-node":{"camera":[1,2]},"n":{"n":{"n":-0}}}}
        """

    @Test func unknownKeysSurviveSaving() throws {
        let original = try JSON(parsing: Array(DocumentTests.strange.utf8))
        let document = try parse(DocumentTests.strange)
        let saved = document.text()
        #expect(try JSON(parsing: Array(saved.utf8)).hasSameValue(as: original))
        #expect(saved.contains("123456789012345678901234567890"))
        #expect(try parse(saved).text() == saved)
        #expect(document.flattened().issues == ["\"o\": Modifier \"x\" (\"melt\") was skipped: this app does not know this type yet."])
    }

    /// The feedback form shows messages to everybody, so it must be able to leave out every name.
    @Test func messagesCanLoseTheirNames() throws {
        for name in ["secret", #"my \"secret\" part"#, #"\"secret"#, "“secret", "secret” a/b", #"a \" “secret\nsecret"#,
            #"aaaaaaaaaaaaaaaaaaaaaaaaaa\"secret \"aaaaaaaaaaaaaaaaaaaa"#]
        {
            let wrong = document(objects: [
                object(name, #""parent":"x \#(name)""#),
                object("b", #""materialSlots":["\#(name)"],"modifiers":[{"id":"\#(name)","type":7}]"#),
            ])
            let error = #expect(throws: InvalidDocument.self) { try parse(wrong) }
            let problems = try #require(error?.problems)
            #expect(problems.count == 5)
            let odd = object("o", #""name":"\#(name)","modifiers":[{"id":"\#(name)","type":"\#(name)","enabled":true,"params":{}}]"#)
            let skipped = Editor(try parse(document(objects: [odd]))).scene.issues
            #expect(skipped.count == 1)
            for message in problems + skipped + [(problems + skipped).joined(separator: "\n")] {
                #expect(message.contains("secret") || message.contains("\"b\""))
                #expect(!FeedbackReport.withoutNames(message).contains("secret"), "\(message)")
            }
        }
    }

    @Test func unknownKeysSurviveEditing() throws {
        var editor = Editor(try parse(DocumentTests.strange))
        editor.selectAll()
        editor.beginMove()
        editor.setLock(.x)
        editor.setDistance(5)
        editor.confirmTool()
        editor.setEditing(true)
        editor.selectAll()
        editor.beginExtrude()
        editor.setDistance(2)
        editor.confirmTool()
        let saved = editor.document.text()
        for key in ["later", "shine", "uv7", "glue", "tangent", "hue", "heat", "note", "mesh-node"] {
            #expect(saved.contains("\"\(key)\""), "\(key)")
        }
        let again = try parse(saved)
        #expect(again == editor.document)
        #expect(again.objects[0].translate == Vec3(5, 0, 0))
        #expect(again.meshes[0].geometry.faceSizes == [3, 4, 4, 4, 3])
        // Only what was edited is different.
        var expected = try JSON(parsing: Array(DocumentTests.strange.utf8)).object!
        var got = try JSON(parsing: Array(saved.utf8)).object!
        for list in ["meshes", "objects"] {
            expected.set(list, nil)
            got.set(list, nil)
        }
        #expect(JSON.object(got).hasSameValue(as: .object(expected)))
    }

    @Test func numbersSurviveBitForBit() throws {
        var random = SystemRandomNumberGenerator()
        var values: [Double] = [0, -0.0, .leastNonzeroMagnitude, .greatestFiniteMagnitude, 1e15, 1e16, 0.1, 1.0 / 3, 9007199254740992]
        while values.count < 10_000 {
            let v = Double(bitPattern: random.next())
            if v.isFinite { values.append(v) }
        }
        let text = JSON.array(values.map { JSON($0) }).formatted()
        let back = try JSON(parsing: Array(text.utf8)).array!.map { $0.double! }
        #expect(back.map(\.bitPattern) == values.map(\.bitPattern))
    }

    @Test func valuesAreComparedNotTheirText() throws {
        func json(_ text: String) throws -> JSON { try JSON(parsing: Array(text.utf8)) }
        #expect(try json(#"{"a":1.0,"b":[2e1]}"#).hasSameValue(as: json(#"{"b":[20],"a":1}"#)))
        for other in [#"{"a":1}"#, #"{"a":1,"b":[21]}"#, #"{"a":1,"b":[20,1]}"#, #"{"a":"1","b":[20]}"#, "[]"] {
            #expect(try !json(#"{"a":1,"b":[20]}"#).hasSameValue(as: json(other)))
        }
    }

    @Test func objectsArePlacedByTheirParents() throws {
        let text = document(objects: [
            #"{"id":"a","mesh":null,"translate":[10,0,0],"rotate":[0,0,90],"scale":[2,1,1]}"#,
            #"{"id":"b","parent":"a","mesh":"m","translate":[1,0,0],"rotate":[90,0,0],"scale":[1,1,1]}"#,
        ])
        // (x, y, z) -> turn around X: (x, -z, y) -> + (1, 0, 0) -> scale X by 2 -> turn around Z -> + (10, 0, 0).
        let mesh = try parse(text).flattened().mesh
        for (got, wanted) in zip(mesh.positions, [Vec3(10, 2, 0), Vec3(10, 4, 0), Vec3(10, 2, 1)]) {
            #expect(isClose(got, wanted), "\(got)")
        }
    }
}

@Suite struct ExportTests {
    private struct GLB {
        let json: JSONObject
        let binary: [UInt8]

        init(_ bytes: [UInt8]) {
            func word(_ at: Int) -> Int { (0..<4).reduce(0) { $0 | Int(bytes[at + $1]) << (8 * $1) } }
            #expect(word(0) == 0x4654_6C67 && word(4) == 2 && word(8) == bytes.count && bytes.count % 4 == 0)
            let length = word(12)
            #expect(word(16) == 0x4E4F_534A && length % 4 == 0)
            json = (try? JSON(parsing: Array(bytes[20..<(20 + length)])))?.object ?? JSONObject()
            if bytes.count > 20 + length {
                #expect(word(20 + length) == bytes.count - 28 - length && word(24 + length) == 0x004E_4942)
                binary = Array(bytes[(28 + length)...])
            } else {
                binary = []
            }
        }

        subscript(_ list: String, _ i: Int) -> JSONObject { json[list]!.array![i].object! }

        func floats(_ accessor: Int) -> [Float] {
            let a = self["accessors", accessor], view = self["bufferViews", a["bufferView"]!.whole!]
            let start = view["byteOffset"]!.whole!
            return stride(from: start, to: start + view["byteLength"]!.whole!, by: 4).map { at in
                Float(bitPattern: (0..<4).reduce(UInt32(0)) { $0 | UInt32(binary[at + $1]) << UInt32(8 * $1) })
            }
        }
    }

    @Test func theCubeAsGLB() throws {
        let glb = GLB(try Document.cube(size: 20).glb())
        let primitive = glb["meshes", 0]["primitives"]!.array![0].object!
        let position = primitive["attributes"]!.object!["POSITION"]!.whole!
        #expect(glb["accessors", primitive["indices"]!.whole!]["count"]!.whole == 36)
        #expect(glb["accessors", position]["count"]!.whole == 24)
        // Metres with Y up: the cube stands on y = 0.
        let y = stride(from: 1, to: 72, by: 3).map { glb.floats(position)[$0] }
        #expect(y.min() == 0 && y.max() == 0.02)
        #expect(glb["accessors", position]["min"]!.array!.map { Float($0.double!) } == [-0.01, 0, -0.01])
        #expect(glb["accessors", position]["max"]!.array!.map { Float($0.double!) } == [0.01, 0.02, 0.01])
        #expect(try Document.cube().glb() == Document.cube().glb())
    }

    @Test func attributesMaterialsAndNodesAreExported() throws {
        var document = Document.cube(size: 2)
        document.meshes[0].geometry = decoratedCube()
        let red = try JSON(parsing: Array(#"{"id":"red","name":"Red","baseColor":[1,0,0,0.5],"alphaMode":"MASK"}"#.utf8))
        document.materials = [Document.Material(id: "red", json: red.object!)]
        let text = document.text().replacingOccurrences(of: #""materialSlots": []"#, with: #""materialSlots": ["red"]"#)
            .replacingOccurrences(of: #""rotate": [0, 0, 0]"#, with: #""rotate": [0, 0, 90]"#)
            .replacingOccurrences(of: #""scale": [1, 1, 1]"#, with: #""scale": [1, 2, 3]"#)
        let glb = GLB(try parse(text).glb())
        let primitives = glb["meshes", 0]["primitives"]!.array!
        #expect(primitives.count == 3)
        // Slots 1 and 2 are empty and share the default material.
        #expect(primitives.map { $0.object!["material"]!.whole } == [0, 1, 1])
        #expect(glb["materials", 0]["name"]!.string == "Red" && glb["materials", 0]["alphaCutoff"]!.double == 0.5)
        let uv = glb.floats(primitives[0].object!["attributes"]!.object!["TEXCOORD_0"]!.whole!)
        #expect(uv[0] == 0 && uv[1] == 0, "v is flipped")
        // A quarter turn around Z is one around Y in glTF.
        let turn = glb["nodes", 0]["rotation"]!.array!.map { $0.double! }
        #expect(isClose(turn[1], 0.5.squareRoot()) && isClose(turn[3], 0.5.squareRoot()) && turn[0] == 0 && turn[2] == 0)
        #expect(glb["nodes", 0]["scale"]!.array!.map { $0.double } == [1, 3, 2])
    }

    @Test func emptyAndHiddenScenes() throws {
        let hidden = Document.cube().text().replacingOccurrences(of: #""visible": true"#, with: #""visible": false"#)
        let glb = GLB(try parse(hidden).glb())
        #expect(glb.binary.isEmpty && glb.json["buffers"] == nil && glb["nodes", 0]["mesh"] == nil)
        #expect(try parse(hidden).stl().count == 84)
    }

    @Test func anImpossibleSizeIsExplained() throws {
        #expect(throws: ExportError(message: "\"Cube\" is too large for a GLB file, which stores 32-bit numbers.")) {
            try Document.cube(size: 1e300).glb()
        }
    }

    @Test func theCubeAsSTL() throws {
        let bytes = Document.cube(size: 20).stl()
        #expect(bytes.count == 84 + 50 * 12)
        #expect(bytes[80] == 12 && !bytes.starts(with: "solid".utf8))
    }

    @Test func smoothFacesShareNormals() {
        var ball = Mesh.cube(size: 2).subdivided(smooth: true)
        let t = Topology(ball)
        #expect(Set(ball.normalGroups(t)).count == 96)
        ball.faceSmooth = [Bool](repeating: true, count: 24)
        #expect(Set(ball.normalGroups(t)).count == 26)
        // A sharp ring of edges splits the vertices on it.
        ball.edgeAttributes = Mesh.EdgeAttributes()
        let ring = t.edges.filter { ball.positions[$0.a].z == 1 && ball.positions[$0.b].z == 1 }.sorted()
        #expect(ring.count == 8)
        ball.edgeAttributes!.edges = ring.flatMap { [$0.a, $0.b] }
        ball.edgeAttributes!.sharp = ring.map { _ in true }
        #expect(Set(ball.normalGroups(t)).count == 26 + 8)
        for n in ball.cornerNormals(t, groups: ball.normalGroups(t)) { #expect(isClose(n.length, 1)) }
    }
}
