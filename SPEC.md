> **Shared format:** [../MESH-FORMAT.md](https://github.com/verdantbloom/pocketcad/blob/main/MESH-FORMAT.md) overrides anything below that disagrees with it.
> This track's required changes are listed in [../RECONCILIATION.md](https://github.com/verdantbloom/pocketcad/blob/main/RECONCILIATION.md).
> **Licence:** settled as 0BSD for this project's own code. Dependencies keep their own licences.

# pocketcad / mesh-swift: specification, v0 (draft for owner review)

A Blender-style polygon mesh modeler for iPhone and iPad, written in Swift, free and open source.
Track: mesh x swift. Companion files: RESEARCH.md (sources, with unverified items marked) and
SHARED.md (proposed shared mesh document format).

Read this first: **nothing in this spec has been compiled or run.** The only machine is Ubuntu 26.04
with no Swift toolchain and there is no Mac. Section 14 lists exactly what stays unverified and until
when. Numbers called "targets" are goals, not measurements.

## 1. Goals and non-goals

Goals

1. Model with polygons on a phone or tablet: vertices, edges, faces, quads and n-gons kept as such.
2. A non-destructive modifier stack and simple PBR materials.
3. Files open identically in the other three mesh apps (SHARED.md), and export to glTF 2.0.
4. A platform-independent core that builds and passes its tests with Swift on Linux. All geometry,
   file handling, undo, picking maths and gesture logic live there.
5. A thin iOS layer: Metal drawing, UIKit touch and Pencil input, SwiftUI panels, document browser.
6. Every dependency under a permissive licence compatible with App Store distribution.

Non-goals (v1)

- Animation, rigging, physics, geometry nodes, compositing, rendering beyond the viewport.
- A node-based material editor. Materials are factor-only until the shared format has textures.
- Blender file (.blend) import. Copying Blender source code (GPL) in any form.
- Parametric CAD features. CAD documents are imported one-way (section 9).
- macOS, visionOS and Android targets. The core should not prevent them, but none is planned.
- Dynamic-topology sculpting and voxel remeshing.

## 2. Features, prioritised, with milestones

Priority is our judgement; no usage data was found (RESEARCH.md section 5).

| M | Name | Runs on | Contents |
|---|------|---------|----------|
| M0 | Core skeleton, end to end | Linux only | Maths, JSON, mesh store built from polygon lists, validation, document load and save, cube primitive, triangulation, GLB and binary STL export, `pmesh` command-line tool |
| M1 | Editing core | Linux only | Euler operators, selection model, transform, extrude, inset, delete, merge, dissolve, loop cut, undo and redo, ray picking with a BVH, platform-free camera and gesture state machines, render-buffer builder |
| M2 | First app | iOS (needs Mac) | Metal viewport, navigation, tap/box/lasso select in vertex/edge/face modes, transform gizmo with numeric entry, the M1 tools, document browser, undo. iPhone and iPad layouts |
| M3 | Modifiers and materials | Linux, then iOS | Mirror, array, triangulate, subdivide (Catmull-Clark and simple), stack UI, material slots and factors, OBJ import and export, GLB import, more primitives (cylinder, sphere, plane, cone, torus) |
| M4 | Solids | Linux, then iOS | Boolean modifier through Manifold, solidify, CAD document import, bevel (edges), bridge, fill, knife, loop and ring select, proportional editing, snapping to grid and vertices |
| M5 | Sculpt and Pencil | iOS-heavy | Fixed-topology brushes (grab, draw, smooth, inflate, flatten) with Pencil pressure, symmetry, USDA and USDZ export |
| M6 | Later | open | UV editing, textures (needs shared format v2), weld, decimate, crease-aware subdivision, multiresolution sculpting |

Never on a phone (out of scope permanently unless the owner says otherwise): node editors,
simulation, animation timeline.

## 3. Architecture

Two layers with a hard boundary.

```
+--------------------------- iOS app (unverifiable on Linux) ----------------------------+
|  PocketMeshApp (SwiftUI)   PMTouch (UIKit gestures, Pencil)   PMMetal (MTKView, shaders) |
+------------------------------------ imports only ---------------------------------------+
|                         PocketMeshCore  (Swift package, Linux + iOS)                    |
|  PMInteraction   PMRenderData   PMIO   PMDocument   PMModifiers   PMOps   PMCad          |
|                       PMMesh            PMJSON            PMMath                         |
|  PMBoolean (optional product; the only target with a C++ dependency)                    |
+------------------------------------------------------------------------------------------+
```

Rules of the boundary

- No target in the core imports UIKit, SwiftUI, Metal, MetalKit, simd, CoreGraphics, Model I/O or
  RealityKit. A CI grep enforces it.
- The core never draws. It produces flat arrays (`[Float]` positions and normals, `[UInt32]`
  indices, line lists, per-element pick ids) that the app uploads to GPU buffers.
- The core never sees a `UITouch`. The app converts touches to `PointerEvent` values (id, kind
  finger or pencil, position in points, pressure, phase, timestamp) and feeds `PMInteraction`, which
  returns commands (orbit by, select at, begin tool, update tool, commit). Gesture logic is therefore
  testable on Linux with scripted event sequences.
- The app holds no document state of its own beyond view settings.

### Module layout

```
mesh-swift/
  Package.swift                  swift-tools-version 6.0; products: PocketMeshCore, PMBoolean, pmesh
  Sources/
    PMMath/         Vec2, Vec3, Vec4, Mat4, Quat (Double); AABB, Ray, Plane; Newell normal
    PMJSON/         JSONValue (order-preserving objects), parser, writer with round-trip doubles
    PMMesh/         Mesh store, handles, cycles, Euler operators, validation, queries, attributes
    PMOps/          Selection; transform, extrude, inset, bevel, loop cut, merge, dissolve, knife...
    PMModifiers/    Modifier protocol, stack evaluator with per-stage cache; mirror, array, ...
    PMDocument/     Document, Object, Material; pocketmesh load and save; History (undo)
    PMIO/           GLB writer and reader, STL, OBJ, USDA; all on [UInt8] or String
    PMRenderData/   Triangulation, vertex splitting, normals, edge and point lists, BVH, ray casts
    PMInteraction/  Orbit camera, PointerEvent, gesture recogniser state machines, gizmo maths,
                    modal tool protocol (begin, update, commit, cancel)
    PMCad/          Evaluator for pocketcad documents (import only)
    PMBoolean/      Adapter to manifold-swift (separate product, M4)
    pmesh/          Command-line tool: new, info, validate, convert, eval, bench
  Tests/            One test target per module, plus Fixtures/ and Conformance/
  App/              Xcode project, created on a Mac at M2
    PocketMeshApp/  SwiftUI scenes, panels, document type
    PMTouch/        Gesture adapters, UIPencilInteraction
    PMMetal/        MTKView host, pipeline states, shaders (.metal)
```

`PMMath`, `PMJSON` and `PMMesh` use the Swift standard library only (no Foundation), so they also
compile for the Wasm and Static SDKs if ever wanted. Foundation is allowed in `pmesh` and the tests
for file access.

## 4. Mesh core decision

**Decision: write our own mesh kernel in pure Swift.** Topology follows the design publicly
documented for Blender's BMesh (vertices, edges, loops, faces, linked by disk, loop and radial
cycles), implemented from that description only, without reading or porting Blender code. Storage
is struct-of-arrays with 32-bit handles inside a single value-type `Mesh`.

Why this topology

- Faces of any length, wire edges and non-manifold conditions are representable (verified claim of
  the BMesh design document). A modeler must hold unfinished, broken geometry.
- A loop is exactly a "corner" in the shared format, so per-corner UVs and colours map one to one.
- Editing tools reduce to a small set of Euler operators, which can be tested exhaustively.

Why this storage

- Swift arrays are values with copy-on-write. A `Mesh` made of arrays can be copied in O(1) and
  only the arrays that are later mutated get duplicated. That gives snapshot undo and cached
  modifier stages almost for free.
- Handles are indices, so there are no reference counts on links and no pointer cycles.
- Arrays map directly onto the file format and onto GPU buffers.
- The speed advantage over a class-per-element graph is expected but **not measured** (no published
  Swift numbers were found). M1 carries a benchmark that decides whether to keep it.

Rejected alternatives

| Alternative | Reason for rejection |
|---|---|
| Plain half-edge mesh | Assumes at most two faces per edge. Non-manifold input (legal in the shared format) would need side tables |
| Face-vertex index lists only | Good for files and rendering, which is what we use them for. Adjacency queries for editing would be linear scans or rebuilt maps on every edit |
| Winged-edge | No advantage over the loop-based design for n-gons; also manifold-oriented. Not researched in depth |
| Class objects with references (pointer graph) | ARC traffic on every link change, no cheap snapshot, awkward to serialise |
| Euclid (MIT, Swift, runs on Linux) as the kernel | It is a polygon and BSP-CSG library, not an editable topology structure. Kept as a reference and a possible fallback for booleans |
| Wrap a C++ kernel (OpenMesh, CGAL, OpenSubdiv topology) | Brings a C++ build into the core, complicates Linux testing and iOS builds, and CGAL's licences are not uniformly permissive (unverified, not opened). The core stays pure Swift; C++ is confined to `PMBoolean` |
| Port Blender's BMesh code | GPL. Not compatible with the Apache-2.0 choice or with App Store distribution as understood from the FSF's position |
| Manifold as the kernel | Triangles only, manifold only. Used for booleans, nothing else |

## 5. Data model

### In memory

```
struct VertID / EdgeID / LoopID / FaceID   { var raw: Int32 }      // -1 means none

struct Mesh {                                // value type; all members are arrays
  // vertices
  var vPos:   [Vec3]        // Double, millimetres, object-local
  var vEdge:  [EdgeID]      // one edge of the disk cycle, or none (loose vertex)
  var vFlags: [UInt8]       // selected, hidden, alive
  // edges
  var eVerts: [(VertID, VertID)]
  var eDisk:  [(EdgeID, EdgeID, EdgeID, EdgeID)]   // next/prev around v0, next/prev around v1
  var eLoop:  [LoopID]      // one loop of the radial cycle, or none (wire edge)
  var eCrease:[Float]
  var eFlags: [UInt8]       // selected, hidden, sharp, seam, alive
  // loops (face corners)
  var lVert, lEdge, lFace, lNext, lPrev, lRadialNext, lRadialPrev   // one array each
  var lUV:    [Vec2]?       // optional attribute layers, one entry per loop
  var lColor: [Vec4]?
  // faces
  var fLoop:  [LoopID]      // first loop
  var fCount: [Int32]
  var fMaterial: [Int16]
  var fFlags: [UInt8]       // selected, hidden, smooth, alive
  // bookkeeping
  var freeVerts, freeEdges, freeLoops, freeFaces: [Int32]
  var revision: UInt64      // bumped on every mutation; keys caches
}
```

Dead slots are reused through the free lists; handles are stable during an editing session and are
compacted on save. Handles are never written to a file.

Size estimate from this layout, for a closed quad mesh (V about F, E about 2F, loops 4F): roughly
230 bytes per face without UVs and 290 with. So about 25 MB per 100 000 faces. This is arithmetic
on the field sizes above, not a measurement.

Invariants, checked by `Mesh.validate()` (a debug and test tool, also run after load):

- every loop's edge joins the loop's vertex and the next loop's vertex;
- loop cycles close after exactly `fCount` steps; no face repeats a vertex;
- every radial cycle visits only loops of that edge; every disk cycle visits only edges at that vertex;
- no two live edges join the same vertex pair;
- free-list slots are not referenced by live elements.

Derived queries: `isClosed` (every edge has exactly two loops with opposite directions, the same
rule as the CAD spec's conformance test), `eulerCharacteristic`, `boundaryLoops`, `volume` and
`area` (after triangulation), `bounds`.

### Document

`Document` is a value type: materials, meshes, objects (with transform, material slots, modifier
list, optional CAD `source`), and an order-preserving bag of unknown JSON so foreign keys survive.
It maps one to one onto SHARED.md section 3.

### Undo and redo

`History` keeps an array of `Document` values plus a label per step. Committing a tool pushes the
new value; undo moves an index. Because of copy-on-write, a step costs only the arrays that changed:
moving vertices duplicates `vPos` (24 bytes per vertex), a topology edit duplicates most of one
mesh. History is capped by a byte budget (target 256 MB on device, configurable, unverified against
real iOS memory limits), oldest steps dropped first. If M5 sculpting shows the cap is hit too soon,
strokes store position deltas for touched vertices instead. A command-pattern undo with hand-written
inverses was rejected: every operator would need a second, equally bug-prone implementation.

### Modifier evaluation

`evaluated = modifiers.reduce(base)`. Each stage's output is cached under the key (input revision,
modifier parameters). Changing modifier k re-runs k and later stages only. Evaluation runs off the
main thread; the viewport shows the last finished result until the new one is ready.

## 6. Rendering (iOS layer)

**Decision: Metal directly, in an `MTKView` hosted in SwiftUI.**

- SceneKit is deprecated as of iOS 26 (verified in Apple's documentation).
- RealityKit is Apple's named replacement, but its updatable custom mesh type `LowLevelMesh` needs
  iOS 18 (verified), and a modeler needs custom overlays (wire edges, vertex dots, selection tints,
  x-ray) that we have not confirmed RealityKit can draw. Revisit only if Metal work stalls.
- Metal has been on iOS since 8.0 and runs in the Simulator through translation, so macOS CI can at
  least smoke-test it.

Planned passes (all details unverified until M2): shaded faces with a fixed studio light and the
material factors; wire edges with depth bias; vertex points; selection and hover tint; ground grid
and axes; transform gizmo; optional x-ray. `PMRenderData` produces every buffer, so what is drawn can
be asserted on Linux even though pixels cannot.

Picking is done on the CPU in the core: a BVH over evaluated triangles for faces, and nearest
projected vertex or edge within a touch radius, hidden elements excluded unless x-ray is on. GPU
id-buffer picking is a later optimisation if profiling asks for it.

Minimum OS: iOS 16.0 is the floor (minimum deployment version for current Swift, and the minimum
declared by manifold-swift). Raising it is an owner decision.

## 7. UI and interactions

No primary source on competitors' gesture conventions could be read (RESEARCH.md section 4), so
this is our own proposal, to be tested with real users at M2. Every gesture has a visible button
equivalent; nothing is reachable only by a hidden gesture.

Modes: Object, Edit (vertex, edge or face), and from M5 Sculpt. One segmented control.

| Input | Empty space or Navigate tool | On selection or gizmo | Tool active |
|---|---|---|---|
| One-finger drag | Orbit | Drag gizmo handle | Tool-specific (box, lasso, slide) |
| Two-finger drag | Pan | Pan | Pan |
| Pinch | Zoom | Zoom | Zoom |
| Tap | Select element under finger; tap empty space to deselect | | Confirm |
| Long press | Context menu (delete, merge, dissolve, ...) | | |
| Two-finger tap | Undo (also a button) | | Cancel tool |
| Three-finger tap | Redo (also a button) | | |
| Apple Pencil | Always selects or operates the tool, never navigates, once a Pencil has been seen (setting) | | Pressure feeds brush strength in M5 |

Finger and Pencil are told apart by `UITouch.TouchType` (verified to have `direct` and `pencil`
cases). Pencil double-tap or squeeze, through `UIPencilInteraction`, toggles the last two tools.

Tools are modal operators, the same shape for all: begin (captures selection and a snapshot),
update (one scalar or vector driven by a drag, a gizmo handle or a typed number), commit or cancel.
While a tool is live, a small strip shows its value as an editable number with unit, plus confirm
and cancel. This is how precision is recovered on a coarse input device.

Layout

- iPhone: full-screen viewport; mode control and undo/redo at the top; one row of tools at the
  bottom, scrolling sideways; properties, modifiers and materials in a bottom sheet with three
  detents.
- iPad: tool rail on the left, inspector on the right (object, modifiers, materials), both
  collapsible; same viewport and gestures.
- Selection add/remove is a toggle button, because touch has no modifier keys.
- Blender's own tablet direction (single area, floating regions, reduced density) points the same
  way, which is mild reassurance and no more.

Documents: a document-based app using SwiftUI `DocumentGroup` (iOS 14+) so files live in the Files
app; fall back to `UIDocument` if `DocumentGroup` proves too limiting. Autosave on every committed
tool. Custom type declaration for `.pocketmesh` is unverified detail for M2.

## 8. Tools: behaviour notes for the core

Each tool is specified fully in its milestone; this fixes scope. Names are generic modelling terms
and the behaviour is ours to define, informed by using Blender, not by its code.

- Transform: move, rotate, scale about selection median, active element or 3D cursor; axis and plane
  constraints; numeric entry.
- Extrude: faces (region, keeping shared interior edges out), edges, vertices; along averaged normal.
- Inset: region inset with a thickness; individual faces as an option.
- Loop cut: across a ring of quads; stops at non-quads; count and slide factor.
- Delete and dissolve: delete removes geometry and leaves holes; dissolve removes elements and
  merges their neighbours.
- Merge: at centre, at first or last selected, by distance.
- Bevel (M4): edges, with width and segment count. The hardest tool here; scheduled late on purpose.

## 9. Import and export

| Format | Direction | Milestone | Notes |
|---|---|---|---|
| `.pocketmesh` | read, write | M0 | Native, SHARED.md. Lossless |
| glTF 2.0 `.glb` | write M0, read M3 | | Own reader and writer in `PMIO` (JSON chunk plus BIN chunk). Triangles only, modifiers baked, Z-up mm converted to Y-up metres |
| STL binary | write M0, read M3 | | Triangles; millimetres, Z up |
| OBJ | read, write | M3 | Keeps quads and n-gons. MTL: base colour only |
| pocketcad JSON | read | M4 | One-way import (below) |
| USDA text, then USDZ | write | M5 | For Quick Look and other Apple apps. `faceVertexCounts` keeps polygons. Written by hand, no OpenUSD library. USDZ packaging rules beyond "zero-compression zip" are unverified |

No existing Swift glTF library can be used in the core: the two found are Apple-only. Model I/O is
avoided because its polygon handling is unknown and it does not exist on Linux.

Importing a CAD document (detail in SHARED.md section 6): evaluate the feature list to its root
solid; weld; optionally merge coplanar triangles into polygons; create one object and store the
original CAD JSON under `source`. Primitives, extrude and transform are evaluated by `PMCad` in
pure Swift from M3 on; documents containing `union`, `subtract` or `intersect` need `PMBoolean`
(M4) and before that are refused with a message that says why. If a cad-swift core exists by then,
`PMCad` is replaced by a dependency on it.

## 10. Booleans

`PMBoolean` wraps manifold-swift (MIT), which vendors Manifold (Apache-2.0), Clipper2 (BSL-1.0) and
oneTBB (Apache-2.0). Flow: evaluated mesh, triangulate, check closed, hand to Manifold, read
triangles back, optional coplanar merge. Non-manifold input makes the modifier report an error and
pass its input through, as SHARED.md says.

It is a separate package product so that the core builds and tests without any C++ compiler work,
and so that a failure to build Manifold for iOS (unverified) cannot block M0 to M3. Fallbacks if it
does fail: build Manifold's C bindings as an XCFramework on a Mac; or use Euclid's BSP CSG (MIT),
accepting that it has no manifoldness guarantee (unverified).

## 11. Performance targets

Provisional. To be replaced by measured baselines when the M1 benchmark (`pmesh bench`) first runs.
The reference device is an owner decision (open question 3).

| What | Target | Where measured |
|---|---|---|
| Load or save a 100 000-face `.pocketmesh` | under 1 s | Linux, release build |
| `Mesh` from polygon lists, 100 000 faces | under 100 ms | Linux |
| Catmull-Clark, one level, 100 000 quads in | under 500 ms | Linux |
| Extrude or inset on 1 000 selected faces of a 100 000-face mesh | under 50 ms | Linux |
| Ray pick against 400 000 triangles (BVH built) | under 1 ms | Linux |
| Render buffers for 100 000 faces | under 100 ms | Linux |
| Memory for a 100 000-face mesh, no UVs | under 40 MB | Linux (estimate from layout: about 25 MB) |
| Orbit frame rate at 200 000 evaluated triangles | 60 fps | reference device, unverifiable now |
| Tool drag latency at 50 000 faces | under 33 ms per update | reference device, unverifiable now |
| Largest editable base mesh on a phone | 250 000 faces | reference device, unverifiable now |

## 12. Test plan and acceptance criteria

Framework: Swift Testing, which ships in the Swift 6 toolchains for Linux (verified). XCTest only
where a tool requires it. Tests are geometry assertions, not screenshots; golden images break on
GPU and driver differences and are used only as optional smoke tests on macOS CI.

Standing checks, every milestone: `swift build` and `swift test` green on Ubuntu; boundary grep
finds no forbidden import in the core; `Mesh.validate()` passes after every operator in every test.

**M0. Acceptance (all on Linux)**

1. `swift build -c release` and `swift test` succeed with a current toolchain on Ubuntu 26.04.
2. `pmesh new cube --size 20 out.pocketmesh` writes a document with one object: 8 vertices,
   6 quads, 12 edges, closed, Euler characteristic 2, volume 8000 mm^3 within 1e-9 relative,
   bounding box 0..20 in z and -10..10 in x and y (CAD convention: on z = 0, centred in x and y).
3. Load, save, load gives value-equal documents, including an injected unknown top-level key, an
   unknown modifier type and nested `extras`.
4. Each invalid fixture (index out of range, 2-corner face, repeated vertex in a face, length
   mismatch, NaN, duplicate id, later parent, version 2) is rejected with a message naming the
   problem. Each ugly-but-valid fixture (three faces on one edge, open quad, loose edge, loose
   vertex, two faces sharing only a vertex) loads and validates.
5. Triangulating fixtures (cube of quads, pentagon prism, concave L-shaped extrusion) preserves
   area and volume within 1e-9 relative and yields `sum(n - 2)` triangles.
6. `pmesh convert out.pocketmesh out.glb` produces a file the Khronos glTF-Validator accepts with
   zero errors; reading the bytes back in the test shows magic `0x46546C67`, version 2, one JSON
   and one BIN chunk, 4-byte alignment, 12 triangles, positions in metres with Y up (cube spans
   0..0.02 in y).
7. Binary STL export is exactly 84 + 50 * 12 bytes and reports 12 triangles.
8. JSON writer: 10 000 random doubles round-trip bit for bit.

**M1. Acceptance (Linux)**

1. Each Euler operator has an inverse test (apply, undo by inverse operator, structure equal) and
   keeps `validate()` green on manifold, boundary and non-manifold fixtures.
2. Extrude one face of the 20 mm cube by 10: 12 vertices, 20 edges, 10 faces, closed, volume
   12 000. Inset the top face by 2: 12 vertices, 20 edges, 10 faces, volume unchanged. Loop cut once
   around the cube: 12 vertices, 20 edges, 10 faces. Delete one face: one boundary loop of 4
   edges. Merge two adjacent corners at centre: closed, 7 vertices.
3. Property tests: random sequences of 200 operators on random selections never break `validate()`
   and never change the Euler characteristic except by the operator's documented amount.
4. Undo then redo over 100 random steps restores value-equal documents; memory for history stays
   under the budget.
5. Ray picks against analytic cases (ray through cube centre hits the expected face at the expected
   distance); BVH result equals brute force on 1 000 random rays.
6. Scripted `PointerEvent` sequences produce the expected commands: one-finger drag gives orbit,
   two-finger drag gives pan, pinch gives zoom by the finger-distance ratio, tap within the slop
   radius gives select, pencil drag never gives orbit when Pencil mode is on.
7. `pmesh bench` prints the section 11 numbers; they are recorded as the baseline.

**M2. Acceptance (needs macOS CI and a device)**

1. `xcodebuild build` and `xcodebuild test` for an iOS Simulator destination succeed in CI.
2. The same core test suite passes on macOS.
3. UI test in the Simulator: create a document, add a cube, extrude a face by a typed value, undo,
   save, reopen; the reopened file passes M0 checks when pulled out of the Simulator container.
4. Manual checklist on one iPhone and one iPad, recorded with device model and OS version: every
   gesture in section 7, Pencil versus finger, rotation of the device, backgrounding and return,
   opening a file from the Files app, frame rate at the target mesh size.

**M3. Acceptance**: shared-format level 1 conformance fixtures pass (mirror, array, triangulate,
subdivide); Catmull-Clark of the unit cube gives 26 vertices, 48 edges, 24 quads with the positions
in SHARED.md section 9; modifier cache test shows editing stage k does not re-run earlier stages;
OBJ round-trip keeps face sizes; GLB import of our own exports recovers volume within 1e-6 relative
(float32 positions).

**M4. Acceptance**: every file in the CAD `fixtures/` folder imports closed, with volume and
bounding box within 1e-3 relative of the CAD expected values; cube minus cube and cube union sphere
match analytic volumes within 1e-3 (sphere within its faceting error, computed analytically for the
segment count); a non-manifold operand yields the documented error and pass-through; bevel of one
cube edge with 1 segment gives 10 vertices, 15 edges, 7 faces and stays closed.

**M5. Acceptance**: brush maths tested on Linux with scripted strokes (a grab stroke moves vertices
inside the radius by the falloff curve and none outside; smooth reduces a measured roughness
metric); USDA output parsed back by a small test reader has the same `faceVertexCounts` as the
mesh; USDZ opens in Quick Look on a device (manual).

## 13. Licences

Project code: **Apache-2.0** (permissive, explicit patent grant, same as Manifold). Shared format
text CC0 and fixtures Apache-2.0, as proposed by mesh-node. No GPL or LGPL code is to be linked or
copied: the FSF's published position is that GPL terms conflict with App Store terms, and iOS apps
link statically. This is our reading of primary sources, not legal advice.

| Dependency | Used by | Licence | Verified |
|---|---|---|---|
| Swift toolchain, standard library | everything | Apache-2.0 with Runtime Library Exception | not opened today |
| Swift Testing | tests | Apache-2.0 with Runtime Library Exception | subagent read the README |
| swift-corelibs-foundation | `pmesh`, tests (Linux) | Apache-2.0 with Runtime Library Exception | not opened today |
| manifold-swift | `PMBoolean` | MIT | LICENSE read |
| Manifold | via manifold-swift | Apache-2.0 | LICENSE read |
| Clipper2 | via manifold-swift | Boost Software License 1.0 | LICENSE read |
| oneTBB | via manifold-swift | Apache-2.0 | LICENSE read |
| glTF-Validator | test tool only, not shipped | Apache-2.0 | subagent read the LICENSE |
| Apple SDK frameworks (Metal, MetalKit, UIKit, SwiftUI) | app | Apple SDK terms, part of the OS | not opened |
| Test fixtures | tests | our own, generated; no third-party models | n/a |

Not dependencies, reference only: Blender (GPL; behaviour and public design documents only),
Euclid (MIT), SculptGL (MIT), earcut.hpp (ISC; the ear-clipping method is reimplemented, not ported
line by line), OpenSubdiv (Apache-2.0 variant; documentation only).

## 14. What is unverified, and until when

Until a Swift toolchain is installed on the Linux machine (owner approval needed; not done in this
task):

- That anything here compiles. Package layout, tools version and the pure-Swift claim are plans.
- Every performance target in section 11 marked Linux.
- That manifold-swift builds on Ubuntu 26.04 with Swift 6.4.

Until a Mac or macOS CI is available:

- The whole `App/` layer: SwiftUI, UIKit and Metal code, shaders, the Xcode project, signing.
- That the core compiles for iOS (expected, since it is plain Swift, but unproven).
- That manifold-swift builds for iOS in our configuration.
- Simulator behaviour. Even then, Apple states the Simulator does not match device GPUs.

Until a physical iPhone and iPad are available:

- Frame rate, tool latency, memory ceiling, thermal behaviour, and therefore the mesh-size limits.
- All touch and Pencil feel: slop radius, pick radius, gesture conflicts, palm rejection, hover.
- Files app integration and Quick Look of exported USDZ.

Until submission is attempted:

- App Store review outcome, and the practical licence position.

Never verified by this track (taken on trust or left open): Catmull-Clark rules against the original
paper; competitor gesture conventions; Model I/O behaviour; iOS memory limits.

## 15. Risks

| Risk | Effect | Mitigation |
|---|---|---|
| No Mac for a long time | M2 onward cannot start; UI design drifts untested | Push as much as possible into the Linux-testable core (gesture logic, picking, render buffers). Free macOS runners exist for public repositories, but need a published repo and an account: owner decision |
| Index-based kernel is slower or more awkward in Swift than assumed | M1 slips | Benchmark early in M1; exclusivity and bounds checks can be tuned; worst case switch hot loops to unsafe buffers |
| Copy-on-write surprises (accidental full copies on every edit) | Editing stalls on large meshes | Tests that count array storage identity before and after operators; keep one owner of the live mesh |
| Bevel and knife are hard to make robust | M4 slips | They are last in M4; ship M4 without them if needed |
| Manifold will not build for iOS through SwiftPM | No booleans, no full CAD import | Separate product; XCFramework of the C bindings; Euclid fallback |
| Shared format changes during reconciliation | Rework in `PMDocument` | Loader and saver isolated in one module; fixtures drive it |
| Touch precision too poor for vertex work on a phone | Edit mode frustrating on iPhone | Numeric entry everywhere, zoom-to-selection, adjustable pick radius; accept that iPad plus Pencil is the primary precision device |
| App Store rejects or licence questions arise | No distribution | Permissive licences only; sideloading with 7-day provisioning is a fallback for the owner's own devices |
| JSON too slow or large for big meshes | Poor load times | Measure at M0 with the 98 304-quad fixture; bring the v2 binary container forward |
| Scope: a "Blender-style" modeler is unbounded | Never finishes | Milestones are small and each ends in something usable; non-goals are explicit |

## 16. Open questions

1. May a Swift toolchain be installed on the Linux machine (swiftly with `SWIFTLY_HOME_DIR` on
   /data, or a Docker image), so M0 can be built at all?
2. Is there, or will there be, a Mac, or is a public repository with GitHub's free macOS runners
   acceptable as the only iOS build path? That also means no on-device testing.
3. Which devices are the reference iPhone and iPad, and what is the minimum iOS version (floor 16)?
4. Is Apache-2.0 acceptable for this track, and should all eight tracks share one licence?
5. Is App Store distribution a goal (paid developer membership needed) or is sideloading enough?
6. Is iPhone a first-class target for Edit mode, or is iPad primary and iPhone "view and light edit"?
7. Does the owner accept conformance levels in the shared format (booleans optional), as proposed
   in SHARED.md?
8. Should mesh-swift depend on a future cad-swift core for CAD import, or keep its own evaluator?
9. Sculpting (M5): wanted at all in v1, or should that effort go to UVs and textures instead?
10. App and bundle name: "pocketcad mesh", "pocketmesh", or something else?
