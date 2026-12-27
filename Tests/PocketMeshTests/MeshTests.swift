import Testing

@testable import PocketMeshCore

@Suite struct TriangulationTests {
    @Test(arguments: [
        prism((0..<5).map { Vec2(cosDegrees(Double($0) * 72), sinDegrees(Double($0) * 72)) }, height: 3),
        // An L, whose floor and roof bend inwards.
        prism([Vec2(0, 0), Vec2(4, 0), Vec2(4, 1), Vec2(1, 1), Vec2(1, 3), Vec2(0, 3)], height: 2),
        // Extra points in the middle of straight sides.
        prism([Vec2(0, 0), Vec2(1, 0), Vec2(2, 0), Vec2(2, 2), Vec2(1, 2), Vec2(0, 2), Vec2(0, 1)], height: 1),
        Mesh.cube(size: 2),
    ])
    func areaAndVolumeStay(mesh: Mesh) {
        // The volume by the divergence theorem over whole faces needs no triangles.
        let volume = mesh.faceSizes.indices.reduce(0.0) { sum, f in
            let corners = Topology(mesh).corners(of: f)
            return sum + mesh.positions[mesh.corners[corners.lowerBound]].dot(mesh.newell(corners)) / 6
        }
        let area = mesh.faceSizes.indices.reduce(0.0) { $0 + mesh.newell(Topology(mesh).corners(of: $1)).length / 2 }
        let split = mesh.triangulated()
        #expect(split.faceSizes.count == mesh.faceSizes.reduce(0) { $0 + $1 - 2 })
        let m = Measures(split)
        #expect(m.isClosed && isClose(m.volume, volume) && isClose(m.area, area))
        #expect(isClose(Measures(mesh).volume, volume))
    }

    @Test func quadsSplitOnTheShorterDiagonal() {
        func split(_ points: [Vec2]) -> [Int] {
            Mesh(positions: points.map { Vec3($0.x, $0.y, 0) }, faces: [[0, 1, 2, 3]]).triangulated().corners
        }
        #expect(split([Vec2(0, 0), Vec2(1, 0), Vec2(1, 1), Vec2(0, 1)]) == [0, 1, 2, 0, 2, 3])
        #expect(split([Vec2(0, 0), Vec2(1, 0), Vec2(3, 3), Vec2(0, 1)]) == [0, 1, 3, 1, 2, 3])
    }

    @Test func aFaceWithoutAreaStillGivesTriangles() {
        let flat = Mesh(positions: (0..<6).map { Vec3(Double($0), 0, 0) }, faces: [[0, 1, 2, 3, 4, 5]])
        #expect(flat.triangulated().faceSizes.count == 4)
    }
}

@Suite struct ModifierTests {
    private func run(_ mesh: Mesh, _ type: String, _ params: String, enabled: Bool = true) throws -> (mesh: Mesh, issues: [String]) {
        let params = try JSON(parsing: Array(params.utf8)).object!
        return mesh.applying([Modifier(id: "m", type: type, isEnabled: enabled, params: params)])
    }

    @Test func catmullClarkOfACube() {
        let ball = Mesh.cube(size: 2).subdivided(smooth: true)
        let m = Measures(ball)
        #expect(m.counts == [26, 48, 24] && m.isClosed)
        // Around the middle: corners go to 5/9, edge points to 3/4, face points stay at 1.
        let places = ball.positions.map { p in (p - Vec3(0, 0, 1)).sizes }
        #expect(places[..<8].allSatisfy { isClose($0, Vec3(repeating: 5.0 / 9)) })
        #expect(places[8..<20].allSatisfy { isClose(Vec3($0.x + $0.y + $0.z, $0.max(), $0.min()), Vec3(1.5, 0.75, 0)) })
        #expect(places[20...].allSatisfy { isClose($0.x + $0.y + $0.z, 1) && isClose($0.max(), 1) })
    }

    @Test func boundariesFollowACurve() {
        // A flat 2 x 2 grid: the middle stays, the corners pull in by the curve rule.
        let points = (0..<9).map { Vec3(Double($0 % 3), Double($0 / 3), 0) }
        let grid = Mesh(positions: points, faces: [[0, 1, 4, 3], [1, 2, 5, 4], [3, 4, 7, 6], [4, 5, 8, 7]])
        let out = grid.subdivided(smooth: true).positions
        #expect(isClose(out[4], Vec3(1, 1, 0)))
        #expect(isClose(out[1], Vec3(1, 0, 0)))
        #expect(isClose(out[0], Vec3(0.125, 0.125, 0)))
    }

    @Test func nonManifoldVerticesStay() {
        let bowTie = Mesh(
            positions: [.zero, Vec3(1, 0, 0), Vec3(0, 1, 0), Vec3(-1, 0, 0), Vec3(0, -1, 0)], faces: [[0, 1, 2], [0, 3, 4]])
        #expect(bowTie.subdivided(smooth: true).positions[0] == .zero)
        let fin = Mesh(
            positions: [.zero, Vec3(0, 0, 1), Vec3(1, 0, 0), Vec3(0, 1, 0), Vec3(-1, 0, 0)],
            faces: [[0, 1, 2], [0, 1, 3], [0, 1, 4]])
        let out = fin.subdivided(smooth: true)
        #expect(out.positions[0] == .zero && out.positions[1] == Vec3(0, 0, 1))
        #expect(out.positions[5] == Vec3(0, 0, 0.5), "an edge with three faces gets its midpoint")
    }

    @Test func attributesFollowEveryModifier() {
        let cube = decoratedCube()
        for mesh in [
            cube.mirrored(axis: 0, merge: nil), cube.mirrored(axis: 2, merge: 0.001),
            cube.repeated(count: 3, offset: Vec3(5, 0, 0)), cube.triangulated(), cube.subdivided(smooth: true),
            cube.subdivided(smooth: false).subdivided(smooth: true),
        ] {
            #expect(faults(mesh) == [])
            #expect(mesh.uv0 != nil && mesh.color0 != nil && mesh.faceSmooth != nil && mesh.edgeAttributes!.edges.count >= 6)
        }
        // Each half of a split edge keeps the crease.
        #expect(cube.subdivided(smooth: false).edgeAttributes!.crease!.sorted() == [0.25, 0.25, 0.5, 0.5, 1, 1])
        // The reflected top face keeps its corner values with its corners.
        let twice = cube.mirrored(axis: 0, merge: nil)
        #expect(twice.uv0![24..<28] == [cube.uv0![0], cube.uv0![3], cube.uv0![2], cube.uv0![1]])
    }

    @Test func mirrorMergesOnThePlane() throws {
        // The cube stands on z = 0: its floor lies on the plane and is not doubled.
        let out = try run(.cube(size: 2), "mirror", #"{"axes":[false,false,true],"merge":true,"mergeDistance":0.01}"#)
        let m = Measures(out.mesh)
        #expect(out.issues.isEmpty && m.vertices == 12 && m.faces == 11 && !m.isClosed)
        let all = Measures(try run(.cube(size: 2), "mirror", #"{"axes":[true,true,true]}"#).mesh)
        #expect(all.vertices == 64 && all.isClosed && isClose(all.volume, 64))
    }

    @Test func whatCannotRunIsSkippedAndNamed() throws {
        for (type, params, reason) in [
            ("melt", "{}", "does not know this type"), ("solidify", #"{"thickness":1}"#, "does not know this type"),
            ("array", #"{"count":0,"offset":[0,0,0]}"#, "count"), ("array", #"{"count":2,"offset":[0,0]}"#, "offset"),
            ("array", #"{"count":9223372036854775807,"offset":[0,0,0]}"#, "too large"),
            ("mirror", #"{"axes":[1,0,0]}"#, "axes"), ("mirror", #"{"axes":[true,true,true],"merge":true}"#, "mergeDistance"),
            ("subdivide", #"{"levels":7,"scheme":"simple"}"#, "levels"), ("subdivide", #"{"levels":1}"#, "scheme"),
        ] {
            let out = try run(.cube(size: 2), type, params)
            #expect(out.mesh == .cube(size: 2))
            #expect(out.issues.count == 1 && out.issues[0].contains(reason), "\(out.issues)")
        }
        #expect(try run(.cube(size: 2), "melt", "{}", enabled: false).issues.isEmpty)
    }
}

extension Vec3 {
    fileprivate var sizes: Vec3 { Vec3(abs(x), abs(y), abs(z)) }
}

@Suite struct ExtrudeTests {
    /// Extrudes and pulls the faces along the normal.
    private func pull(_ mesh: Mesh, _ faces: Set<Int>, by distance: Double) -> Mesh {
        var (out, normal) = mesh.extruding(faces)
        let t = Topology(out)
        for v in Set(faces.flatMap { t.corners(of: $0).map { out.corners[$0] } }) { out.positions[v] += normal * distance }
        #expect(faults(out) == [])
        return out
    }

    @Test func oneFaceOfACube() {
        let m = Measures(pull(.cube(size: 20), [1], by: 10))
        #expect(m.counts == [12, 20, 10])
        #expect(m.isClosed && isClose(m.volume, 12000))
        #expect(m.bounds!.max.z == 30)
    }

    @Test func neighboursMoveTogetherAndOppositeFacesApart() {
        // The top and one side share an edge, so there is no wall between them.
        let m = Measures(pull(.cube(size: 2), [1, 2], by: 1))
        #expect(m.counts == [8 + 6, 12 + 12, 6 + 6] && m.isClosed)
        let apart = Mesh.cube(size: 2).extruding([0, 1])
        #expect(apart.normal == Vec3(0, 0, 1))
        #expect(Measures(apart.mesh).faces == 6 + 8 && Measures(apart.mesh).isClosed)
    }

    @Test func aLoneFaceBecomesASolid() {
        let quad = Mesh(positions: [Vec3(0, 0, 0), Vec3(2, 0, 0), Vec3(2, 3, 0), Vec3(0, 3, 0)], faces: [[0, 1, 2, 3]])
        let m = Measures(pull(quad, [0], by: 4))
        #expect(m.counts == [8, 12, 6] && m.isClosed && isClose(m.volume, 24))
    }

    @Test func aWholeBodyOnlyMoves() {
        let cube = Mesh.cube(size: 2)
        #expect(cube.extruding(Set(0..<6)).mesh == cube)
    }

    @Test func verticesInsideARegionGoAlong() {
        // The four quads on top of a subdivided cube have a vertex in their middle.
        let mesh = Mesh.cube(size: 2).subdivided(smooth: false)
        let t = Topology(mesh)
        let top = mesh.faceSizes.indices.filter { f in t.corners(of: f).allSatisfy { mesh.positions[mesh.corners[$0]].z == 2 } }
        #expect(top.count == 4)
        let m = Measures(pull(mesh, Set(top), by: 1))
        #expect(m.vertices == 26 + 8 && m.faces == 24 + 8 && m.isClosed && isClose(m.volume, 12))
    }

    @Test func attributesAndLooseEdgesStay() {
        var mesh = decoratedCube()
        mesh.positions.append(Vec3(9, 9, 9))
        mesh.looseEdges = [6, 8]
        let out = mesh.extruding([1]).mesh
        #expect(faults(out) == [])
        #expect(out.faceMaterial == [0, 1, 2, 0, 1, 2, 1, 1, 1, 1])
        #expect(out.looseEdges == [6, 8])
        // Edges 4-5 and 5-6 of the top exist twice now, 0-1 once.
        #expect(out.edgeAttributes!.edges.count == 10 && out.edgeAttributes!.crease!.sorted() == [0.25, 0.5, 0.5, 1, 1])
    }

    @Test func aFinWithThreeFacesOnAnEdge() {
        let fin = Mesh(
            positions: [.zero, Vec3(0, 0, 1), Vec3(1, 0, 0), Vec3(0, 1, 0), Vec3(-1, 0, 0)],
            faces: [[0, 1, 2], [0, 1, 3], [0, 1, 4]])
        for faces in [[0], [0, 1], [0, 1, 2]] as [Set<Int>] { #expect(faults(fin.extruding(faces).mesh) == []) }
    }
}
