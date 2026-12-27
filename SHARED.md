> **Superseded.** This is the track's original proposal, kept for the record.
> The settled format is [../MESH-FORMAT.md](https://github.com/verdantbloom/pocketcad/blob/main/MESH-FORMAT.md).

# Shared mesh document format: proposal from the mesh-swift track

Status: PROPOSAL, for reconciliation with mesh-node, mesh-rust and mesh-kotlin. Not binding.
Sources and verification status are in RESEARCH.md (same folder).

When this was written, `mesh-node/SHARED.md` ("pocketmesh draft 0") already existed. It was read,
not edited. The two proposals agree on almost everything, so this document **adopts mesh-node's
field names and structure as the baseline** and spends its length on the reasons, on the points
where the Swift track wants a change, and on what the Swift track can and cannot implement. Section
8 lists the differences in one table.

## 1. Two formats, two jobs

| | Native document | Interchange |
|---|---|---|
| Name | `pocketmesh` JSON, extension `.pocketmesh` | glTF 2.0 binary, `.glb` |
| Purpose | Editing. Opens identically in all four mesh apps | Getting models in and out of other software |
| Polygons | Triangles, quads, n-gons, loose edges and vertices | Triangles only |
| Modifiers | Stored as a stack, unevaluated | Baked in on export, absent on import |
| Materials | glTF metallic-roughness factors | The same, field for field |
| Loss | None | By design |

Why glTF cannot be the native file: its primitive modes are points, lines and triangles only
(verified in the specification), and no n-gon extension exists in the Khronos repository. Every
editable property would sit in a private extension that other tools are free to drop.

Why not USD as the native file: `UsdGeomMesh` has the right shape (`faceVertexCounts`,
`faceVertexIndices`, a `catmullClark` subdivision scheme), and this proposal copies that shape, but
the OpenUSD library is far too large for four small apps and none of the tracks could read arbitrary
USD without it.

## 2. Conventions

Identical to the CAD format in the top-level SPEC.md, so a CAD result needs no conversion:

- Millimetres, degrees, right-handed, Z up. Faces wind counter-clockwise seen from outside.
- Numbers are finite IEEE-754 doubles. A writer must emit digits that parse back to the same double.
- Indices are 0-based integers below 2^31.
- Colours are linear RGB(A), 0..1.
- Optional `displayUnit` (`"mm"`, `"cm"`, `"m"`, `"in"`) is a UI hint. Stored numbers stay in mm.

## 3. Document

```json
{
  "format": "pocketmesh",
  "version": 1,
  "name": "chair",
  "displayUnit": "mm",
  "materials": [ { "id": "mat1", "name": "red", "baseColor": [0.8,0.1,0.1,1],
                   "metallic": 0, "roughness": 0.5, "emissive": [0,0,0],
                   "alphaMode": "OPAQUE", "alphaCutoff": 0.5, "doubleSided": false } ],
  "meshes": [ {
      "id": "m1",
      "positions":  [0,0,0, 10,0,0, 10,10,0, 0,10,0],
      "faceSizes":  [4],
      "corners":    [0,1,2,3],
      "faceMaterial": [0],
      "faceSmooth":   [0],
      "looseEdges": [],
      "edgeAttrs":   { "edges": [0,1], "crease": [1], "sharp": [1], "seam": [0] },
      "cornerAttrs": { "uv0": [0,0, 1,0, 1,1, 0,1] }
  } ],
  "objects": [ { "id": "o1", "name": "Seat", "parent": null, "mesh": "m1",
                 "translate": [0,0,0], "rotate": [0,0,0], "scale": [1,1,1],
                 "visible": true, "materialSlots": ["mat1"],
                 "modifiers": [ { "id": "mod1", "type": "mirror", "enabled": true,
                                  "params": { "axes": [true,false,false], "merge": true,
                                              "mergeDistance": 0.001 } } ] } ],
  "extras": {}
}
```

Rules, as in the mesh-node draft:

- `faceSizes[f] >= 3`; `corners` is every face's vertex indices concatenated in winding order.
- Edges are implied by consecutive corners and identified by their unordered vertex pair.
  `looseEdges` holds wire edges. Unreferenced vertices are legal loose vertices.
- `faceMaterial` indexes the object's `materialSlots`. `faceSmooth` is 0 or 1.
- `edgeAttrs` is sparse; `cornerAttrs` has one entry per corner. UV origin is bottom-left.
- Normals are derived, never stored.
- Material defaults are glTF's (baseColor 1,1,1,1; metallic 1; roughness 1). No textures in v1.
- `parent` and a boolean modifier's `operand` must name an **earlier** object, so evaluation is one
  in-order pass and cycles are impossible, exactly as in the CAD format.
- Local transform: scale, rotate X then Y then Z (degrees), translate.
- Unknown keys and every `extras` value are preserved on load and written back. An unknown modifier
  `type` is kept, shown as unsupported, and skipped with a warning.
- A reader refuses a `version` it does not know.
- Rejected with a readable error: index out of range, face with fewer than 3 corners, face repeating
  a vertex, length mismatches, non-finite numbers, duplicate ids, missing or later references.
- Accepted: non-manifold edges, open boundaries, inconsistent winding, degenerate or non-planar
  faces. A modeler has to hold unfinished work.

Modifier set for v1 (definitions as in the mesh-node draft, sections 3.4, 4 and 5): `mirror`,
`array`, `triangulate`, `subdivide` (`catmull-clark` or `simple`), `solidify`, `boolean`.

## 4. Changes the Swift track asks for

1. **Conformance levels for modifiers.** Make `boolean` (and later anything else that needs a
   native library) a *level 2* feature. Level 1 = load, save, preserve, and evaluate `mirror`,
   `array`, `triangulate`, `subdivide`. Level 2 adds `solidify` and `boolean`. A track states its
   level. Reason: on Swift the only realistic boolean is Manifold (C++, Apache-2.0) through the
   manifold-swift package; whether that builds for an iOS device is unverified until a Mac exists.
   Every track can reach level 1 with no native dependency. A level 1 app that meets a `boolean`
   modifier treats it as an unknown type: keeps it, skips it, warns.
2. **A written rule for a boolean modifier's output.** Manifold returns triangles. Rule proposed:
   the output of `boolean` is a closed triangle mesh; apps *may* then merge coplanar triangles
   (section 6, step 3), and fixtures compare only volume, bounding box and closedness.
3. **Stable element ids are not stored.** The file identifies vertices, faces and corners by array
   position only. In-memory handles (the Swift core uses 32-bit slot indices with a free list) are
   compacted on save. Stating this in the shared text stops any track from leaking its handles.
4. **Canonical edge order when writing `edgeAttrs`.** Pairs written smaller index first and sorted
   by (first, second), so that "load, save, load" comparisons and diffs are stable across tracks.
5. **A size rule instead of a guess.** JSON number arrays are kept for v1, but the limit should be
   set by measurement: each track reports load and save time for a generated 100 000-face fixture,
   and the v2 binary container is scheduled from those numbers.
6. **Selection is not document state.** Selection, the active tool, camera and viewport settings are
   per-app and must not be written to the shared keys. An app may keep them under
   `extras["<track name>"]`, which other apps preserve and ignore.
7. **Crease values are stored now, evaluated later.** Agreed with the mesh-node draft that v1
   subdivision ignores `crease`. Proposal: when semi-sharp rules are adopted, define `crease` 0..1
   as a fraction of a named maximum sharpness, and write the formula into the shared text with a
   worked fixture, because OpenSubdiv's exact rule has not been checked against its documentation.

## 5. Answers to the mesh-node draft's questions

1. Millimetres and Z up in the file: **agree.** It makes CAD import free of conversions.
2. Euler XYZ degrees: **agree for v1**, matching the CAD format. Apps convert to quaternions
   internally. Gimbal lock affects editing, not storage.
3. JSON only for v1: **agree**, subject to change 5.
4. Which modifiers: see change 1. Swift can do mirror, array, triangulate and subdivide in pure
   Swift; solidify once its vertex-normal rule is fixed; boolean only through Manifold.
5. Edge identity beyond a vertex pair: **not needed.** Doubled edges stay illegal.
6. CC0 for the text, Apache-2.0 for fixtures and schemas: **agree.**

## 6. Importing a CAD document

A mesh app opens a `pocketcad` file (top-level SPEC.md, `"format": "pocketcad"`) as follows.

1. Evaluate the feature list to the `root` solid as the CAD spec defines. The result is a closed
   triangle mesh in mm, Z up, counter-clockwise: already in this format's conventions.
2. Weld vertices whose coordinates agree within 1e-6 mm.
3. Optionally merge coplanar neighbouring triangles into quads and n-gons (dissolve an edge shared
   by exactly two faces whose normals differ by less than 0.01 degrees, if the merged face is a
   simple polygon without holes). The result is implementation-defined; tests check invariants.
4. Create one object with identity transform, no modifiers, and provenance:
   `"source": { "kind": "pocketcad", "document": { ...original CAD document, verbatim... } }`.

The import is one-way. The original CAD document rides along in `source` so nothing is lost and a
CAD app can be handed the design back.

Two practical notes from the Swift side:

- A mesh track needs a CAD evaluator to do step 1. Primitives, `extrude` and `transform` are easy
  to evaluate in any language; `union`, `subtract` and `intersect` need the same boolean engine as
  the `boolean` modifier. So a level 1 mesh app can import only CAD documents that contain no
  boolean features, and must say so in its error message. Level 2 apps import everything.
- On iOS the natural source of the evaluator is the sibling cad-swift core, as a Swift package
  dependency. If that track's core is not ready, mesh-swift writes the small evaluator itself and
  runs the CAD `fixtures/` against it (closed, volume and bounding box within 1e-3 relative).

Gap in the CAD spec, flagged for its owner and also noted by mesh-node: `sphere` has `segments` but
no rule for rings or pole placement, so evaluators can disagree.

## 7. glTF mapping

Verified against the glTF 2.0 specification: right-handed, +Y up, metres, radians; GLB magic
`0x46546C67`, JSON chunk `0x4E4F534A`, BIN chunk `0x004E4942`, 4-byte chunk alignment; UV origin
upper-left; metallic and roughness default 1.

- Export: evaluate modifiers, triangulate, map position (x, y, z) mm to (x, z, -y) * 0.001 m. That
  matrix has determinant +1, so winding is preserved. One node per object, one primitive per
  material slot in use, vertices split where corner attributes differ, v flipped (v' = 1 - v).
- Import: (x, y, z) m becomes (x, -z, y) * 1000 mm; triangles only; identical positions welded;
  normals discarded; anything not representable is dropped with a listed warning.
- Addition proposed by Swift: exporters write `asset.extras.pocketmesh = { "version": 1 }` and
  nothing else. It marks origin for bug reports and is not a back door for editable data.
- Every track's exporter is checked with the Khronos glTF-Validator (Apache-2.0): zero errors.

Other exports: binary STL and OBJ as in the mesh-node draft. Swift adds USDA text (and later USDZ)
for iOS Quick Look, because `UsdGeomMesh` can carry quads and n-gons; this is a per-track extra, not
part of the shared conformance.

## 8. Differences from mesh-node draft 0, at a glance

| Topic | mesh-node draft 0 | mesh-swift proposal |
|---|---|---|
| Field names, conventions, materials, object tree | as written | adopted unchanged |
| Modifier conformance | one flat v1 set | level 1 (pure code) and level 2 (solidify, boolean) |
| Boolean output | implementation-defined | closed triangle mesh, optional coplanar merge |
| Element ids in file | not stated | explicitly positional only |
| `edgeAttrs` ordering | smaller index first | also sorted, for stable round-trips |
| Size limit of JSON | "roughly 10^5 faces", unmeasured | measured by each track on a shared fixture |
| App state (selection, camera) | not stated | never in shared keys; `extras[track]` only |
| CAD import without booleans | not stated | level 1 imports boolean-free CAD documents only |
| glTF marker | nothing in `extras` | `asset.extras.pocketmesh.version` only |

## 9. Conformance

Agree with the mesh-node draft's section 9: shared fixtures in one folder (`pocketcad/mesh-fixtures/`
proposed), expected values derived analytically, exact counts where stated, Euler characteristic,
closedness, area, volume and bounding box within 1e-3 relative, and value-equal round-trips that
include unknown keys.

Additions proposed:

- Each fixture's `expected.json` carries a `level` (1 or 2), so a level 1 track knows which to skip.
- One generated large fixture (a subdivided cube with 98 304 quads, which is a cube at subdivision
  level 7 under the `simple` scheme: 6 * 4^7) for the timing report in change 5. It is produced by a
  script, not checked in.
- The Catmull-Clark cube example (26 vertices, 48 edges, 24 quads; face points at distance 1, edge
  points at (±0.75, ±0.75, 0) and permutations, corners at ±5/9) was re-derived by hand on the
  Swift side from the stated rules and agrees. The rules themselves are still unverified against the
  original paper.

## 10. Open points for all four tracks

1. Do all tracks accept conformance levels, or must boolean be mandatory?
2. Who owns `mesh-fixtures/` and the script that derives expected values?
3. Solidify: which vertex-normal rule (area-weighted or angle-weighted), and what happens at
   non-manifold vertices?
4. Should faces with holes ever be representable? Today no; a hole needs a bridging edge.
5. When textures arrive, is the v2 container a GLB-style chunk file (mesh-node's suggestion, no
   inflate code needed) or a zip? Swift has no preference; a chunk file is less code.
