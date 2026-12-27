# mesh-swift: research findings

Date of all checks: 2026-12-26. Four research subagents ran in parallel (Blender feature inventory
and touch subset; mesh data structures and algorithms; Apple rendering and input stacks; prior art,
licences, formats and testing). Their reports were thin in places, so the track lead re-fetched the
primary sources for every claim the design rests on.

Marking used below:

- **[V]** the track lead opened the primary source at the URL given and read the quoted fact.
- **[S]** a subagent reported opening the source; the lead did not re-open it.
- **[U]** UNVERIFIED: nobody opened a primary source. Treat as a hypothesis.

Nothing here was measured. No Swift toolchain exists on the machine, so no code was compiled.

## 1. Toolchain and testing on Linux

- [V] The current Swift release listed by swift.org's release feed is 6.4.4, dated 2026-12-14, and
  its platform list includes Ubuntu 22.04, 24.04 and **26.04**, plus Debian 12/13, Fedora 41,
  Amazon Linux 2023, UBI 9/10, Windows 10, a Static SDK, a Wasm SDK and an Android SDK.
  https://www.swift.org/api/v1/install/releases.json
- [V] swift.org's Linux install page recommends the `swiftly` installer, and its install snippet
  honours a `SWIFTLY_HOME_DIR` variable (default `~/.local/share/swiftly`). This matters because
  /home is 95% full: the toolchain can be placed on /data. https://www.swift.org/install/linux/
- [V] Minimum deployment versions for Swift applications: iOS 16.0, macOS 13.0, Ubuntu 22.04.
  https://www.swift.org/platform-support/
- [V] Swift Testing "is included in officially-supported Swift toolchains, including those for
  Apple platforms, Linux, and Windows" and "is included with the Swift 6 toolchain and Xcode 16";
  no package dependency is needed. Licence Apache-2.0 with Runtime Library Exception [S].
  https://raw.githubusercontent.com/swiftlang/swift-testing/main/README.md
- [V] The swift.org server testing guide says SwiftPM is integrated with XCTest.
  https://www.swift.org/documentation/server/guides/testing.html
- [V] C++ interoperability arrived in Swift 5.9 and is described as still evolving [S for the
  wording]. https://www.swift.org/documentation/cxx-interop/
- [U] Whether the `simd` module exists in Swift on Linux. The design does not depend on the answer:
  the core defines its own vector types.
- [U] Whether `Double.description` in Swift always prints the shortest string that round-trips.
  The JSON writer test in M0 checks round-tripping directly, so the spec does not rely on it.
- [U] That official Swift Docker images exist for 6.4.x on Ubuntu 26.04 (not looked up).

## 2. Apple rendering stacks

- [V] SceneKit is marked deprecated at 26.0 on iOS, iPadOS, macOS, tvOS, watchOS, visionOS and Mac
  Catalyst. Apple's deprecation summary reads: "SceneKit is deprecated, use RealityKit instead. For
  more information, see WWDC25 session 288".
  https://developer.apple.com/tutorials/data/documentation/scenekit.json
- [V] RealityKit `LowLevelMesh` (custom vertex formats, updatable buffers) is introduced at iOS and
  iPadOS 18.0. https://developer.apple.com/tutorials/data/documentation/realitykit/lowlevelmesh.json
- [S] RealityKit `MeshDescriptor` is available from iOS 15.0.
  https://developer.apple.com/tutorials/data/documentation/realitykit/meshdescriptor.json
- [V] Metal is available from iOS 8.0.
  https://developer.apple.com/tutorials/data/documentation/metal.json
- [V] Metal runs in the iOS Simulator, translated to the host Mac's GPU. Apple says the Simulator
  "doesn't try to exactly simulate the GPU", may support fewer features or different limits, offers
  capabilities similar to an Apple family 2 GPU, and that real devices are needed for performance
  tuning.
  https://developer.apple.com/tutorials/data/documentation/metal/developing-metal-apps-that-run-in-simulator.json
- [S] `MDLAsset` (Model I/O) exists from iOS 9.0. [V] the lead could not find, in its documentation
  JSON, any statement about OBJ/USD support or polygon preservation.
  https://developer.apple.com/tutorials/data/documentation/modelio/mdlasset.json
- [U] Whether Model I/O keeps quads and n-gons on import or export. The design avoids Model I/O.
- [U] MTKView details, index buffer formats, how well `UIViewRepresentable` hosts an MTKView.
  Standard practice, but not read today.
- [U] Any documented iOS per-app memory limit. Apple publishes no fixed number that we found.

## 3. Touch and Apple Pencil input

- [V] `UITouch.TouchType` has cases `direct` (finger on screen), `indirect`, `indirectPointer`,
  `pencil` ("A touch from Apple Pencil") and a `stylus` entry.
  https://developer.apple.com/tutorials/data/documentation/uikit/uitouch/touchtype.json
- [V] `UITouch.force` exists from iOS 9.0; 1.0 represents the force of an average touch.
  https://developer.apple.com/tutorials/data/documentation/uikit/uitouch/force.json
- [V] `UIPencilInteraction` (iOS 12.1+) "tells your app when a person double-taps or squeezes
  Apple Pencil". https://developer.apple.com/tutorials/data/documentation/uikit/uipencilinteraction.json
- [S] `UIHoverGestureRecognizer` exists from iOS 13.0.
  https://developer.apple.com/tutorials/data/documentation/uikit/uihovergesturerecognizer.json
- [V] `UIDocument` exists from iOS 5.0; SwiftUI `DocumentGroup` from iOS 14.0.
  https://developer.apple.com/tutorials/data/documentation/uikit/uidocument.json
  https://developer.apple.com/tutorials/data/documentation/swiftui/documentgroup.json
- [U] Which iPads support Pencil hover; Pencil Pro barrel roll; tilt and azimuth API details; palm
  rejection behaviour; custom UTType declaration details.

## 4. How other touch modelers behave

- [V] Blender announced tablet work in "Beyond Mouse & Keyboard" (code.blender.org, 24 July 2025):
  the aim is "the full power of Blender" on tablets, with "more task-oriented user interfaces with
  reduced information density", a "single area" layout with floating regions, and the first test
  platform is "the Apple iPad Pro with Apple Pencil", Android and others later. No iPhone target is
  mentioned in the text read. https://code.blender.org/2025/07/beyond-mouse-keyboard/
- [U] Whether a Blender iPad build has shipped since. Not looked up.
- [S] Shapr3D runs on iPad and iPhone, supports Apple Pencil, and uses the Siemens Parasolid kernel
  (it is CAD, not a polygon modeler). https://www.shapr3d.com/
- [S] Nomad Sculpt describes itself as "a sculpting and painting application".
  https://nomadsculpt.com/
- [U] **All gesture conventions of Nomad Sculpt, Valence 3D, Forger, Shapr3D, Feather and uMake.**
  The Nomad manual (https://nomadsculpt.com/manual/) is rendered by JavaScript and could not be read
  with curl; Valence's site blocked the fetch. The gesture map in SPEC.md is therefore our own
  proposal, informed by general familiarity only, and must be validated with users on a device.

## 5. Blender behaviour (studied, not copied)

- [V] Blender "uses the GNU General Public License"; "Apart from the GNU GPL, Blender is not
  available under other licenses". Its `doc/license/` folder holds both a GPL (version 2) text and
  a GPL3 text. https://raw.githubusercontent.com/blender/blender/main/COPYING
  https://raw.githubusercontent.com/blender/blender/main/doc/license/GPL-license.txt
- [U] The exact "GPL-3.0-or-later for Blender as a whole" wording: blender.org/about/license
  returned HTTP 403 to our fetch.
- [V] BMesh, from Blender's public developer documentation (design description only, no code read):
  "a non-manifold boundary representation", comparable to the radial-edge structure, with persistent
  adjacency, locally modifiable topology, "Faces of arbitrary length (N-Gons)", and it "trivially
  represents any non-manifold condition including wire edges". Entities are vertices, edges, loops
  and faces; connectivity is three cycles: the disk cycle (edges around a vertex), the loop cycle
  (face edges around a polygon) and the radial cycle (faces around an edge). Editing is built from
  Euler operators. The page lists "Holes in Faces" under future work.
  https://developer.blender.org/docs/features/objects/mesh/bmesh/
- [V] Modifiers are non-destructive, form a stack, new ones are added at the bottom ("will be
  applied last"), and can be applied to make them permanent.
  https://docs.blender.org/manual/en/latest/modeling/modifiers/introduction.html
- [V] Blender's Subdivision Surface modifier offers Catmull-Clark, uses OpenSubdiv as backend, and
  supports weighted edge creases.
  https://docs.blender.org/manual/en/latest/modeling/modifiers/generate/subdivision_surface.html
- [S] Edit Mode has vertex, edge and face select modes; X-Ray allows selecting occluded geometry;
  box, circle and lasso select exist.
  https://docs.blender.org/manual/en/latest/modeling/meshes/selecting/introduction.html
- [S] Generate modifiers listed in the manual (labelled 5.3 at fetch time) include Array, Bevel,
  Boolean, Decimate, Edge Split, Mirror, Multiresolution, Remesh, Screw, Skin, Solidify, Subdivision
  Surface, Triangulate, Weld, Wireframe. https://docs.blender.org/manual/en/latest/modeling/modifiers/
- [S] Blender's glTF exporter converts quads and n-gons to triangles, and core glTF covers base
  colour, metallic, roughness, baked AO, normal map and emissive.
  https://docs.blender.org/manual/en/latest/addons/import_export/scene_gltf2.html
- [U] Per-tool details of extrude, inset, bevel, loop cut, knife, bridge, proportional editing and
  the sculpt brush list: those manual pages timed out or returned 404. Tool names in SPEC.md are
  generic modelling terms; behaviour will be specified by us, per tool, at its milestone.
- [U] Which modifiers are "most used". The priority order in SPEC.md is our judgement.

## 6. Mesh algorithms and libraries

- [V] Manifold is Apache-2.0, "dedicated to creating and operating on manifold triangle meshes",
  with "guaranteed manifold output". Input must be manifold: "you'll get an error status if the
  imported mesh isn't manifold". The README states it "no longer has any required dependencies";
  oneTBB is optional (parallelism, `MANIFOLD_PAR`, default OFF). It needs C++17. C bindings are
  built by default (`MANIFOLD_CBIND` ON). The master branch identifies itself as 4.1.0-alpha.0.
  https://raw.githubusercontent.com/elalish/manifold/master/README.md
  https://raw.githubusercontent.com/elalish/manifold/master/LICENSE
  https://raw.githubusercontent.com/elalish/manifold/master/CMakeLists.txt
- [V] The Manifold README lists a Swift binding, **manifold-swift** (tomasf), MIT, copyright 2024
  Tomas Franzén. Its Package.swift (tools version 6.0) declares iOS 16 and macOS 13 minimums, lists
  Linux among its threaded platforms, and vendors Manifold, Clipper2 and oneTBB as git submodules.
  Its CI workflow has jobs on macos-15, ubuntu-latest and windows-2022 and an "ios-simulator-build"
  job using xcodebuild. The README example pins `from: "1.1.0"`.
  https://raw.githubusercontent.com/tomasf/manifold-swift/main/Package.swift
  https://raw.githubusercontent.com/tomasf/manifold-swift/main/README.md
  https://raw.githubusercontent.com/tomasf/manifold-swift/main/LICENSE
- [V] Clipper2 is under the Boost Software License 1.0; oneTBB is Apache-2.0.
  https://raw.githubusercontent.com/AngusJohnson/Clipper2/main/LICENSE
  https://raw.githubusercontent.com/uxlfoundation/oneTBB/master/LICENSE.txt
- [U] That manifold-swift builds and passes on Ubuntu 26.04 with Swift 6.4, or on an iOS device
  (its CI builds for the simulator only, as far as the workflow file shows).
- [V] glTF extension `EXT_mesh_manifold` (status "Complete") defines manifold as an oriented
  2-manifold triangle mesh: each halfedge has exactly one opposite. Same test as the CAD spec's
  "closed" rule.
  https://raw.githubusercontent.com/KhronosGroup/glTF/main/extensions/2.0/Vendor/EXT_mesh_manifold/README.md
- [V] OpenSubdiv and OpenUSD use the "Tomorrow Open Source Technology License 1.0" (Apache-2.0 with
  a modified trademark section) [S for OpenUSD].
  https://raw.githubusercontent.com/PixarAnimationStudios/OpenSubdiv/release/LICENSE.txt
- [V] OpenSubdiv documents boundary interpolation rules and semi-sharp creases (sharpness weights on
  edges and vertices). https://opensubdiv.org/docs/subdivision_surfaces.html
- [U] The exact Catmull-Clark rules as printed in the 1978 paper, and OpenSubdiv's exact semi-sharp
  crease formula. The rules in SHARED.md are the textbook ones; the lead re-derived the cube worked
  example by hand (face points at distance 1, edge points 0.75, corners 5/9) and it is consistent,
  but that checks arithmetic, not the source.
- [V] Euclid (nicklockwood) is MIT, a Swift mesh and CSG library using a BSP algorithm, requires
  Swift 5.10+, and "also supports Linux and WebAssembly".
  https://raw.githubusercontent.com/nicklockwood/Euclid/main/README.md
  https://raw.githubusercontent.com/nicklockwood/Euclid/main/LICENSE.md
- [V] mapbox/earcut.hpp is ISC licensed. https://raw.githubusercontent.com/mapbox/earcut.hpp/master/LICENSE
- [S] SculptGL is MIT. https://raw.githubusercontent.com/stephomi/sculptgl/master/LICENSE
- [S] geometry-central is MIT. https://raw.githubusercontent.com/nmwsharp/geometry-central/master/LICENSE
- [U] Any published Swift performance numbers for struct-of-arrays versus class graphs. None found.
  The storage choice in SPEC.md is reasoned, not measured; M1 includes the measurement.
- [U] Documentation of OpenMesh, CGAL Surface_mesh and winged-edge structures (not opened).

## 7. File formats

glTF 2.0, all [V] from https://registry.khronos.org/glTF/specs/2.0/glTF-2.0.html :

- Right-handed, +Y up, +Z forward; "The units for all linear distances are meters"; angles in
  radians.
- `mesh.primitive.mode` allowed values: 0 POINTS, 1 LINES, 2 LINE_LOOP, 3 LINE_STRIP, 4 TRIANGLES
  (default), 5 TRIANGLE_STRIP, 6 TRIANGLE_FAN. **There is no quad or polygon mode.**
- GLB: 12-byte header (magic `0x46546C67`, version 2, length), then chunks of `chunkLength`,
  `chunkType`, data; JSON chunk `0x4E4F534A` (exactly one), BIN chunk `0x004E4942` (zero or one);
  chunks are aligned to 4 bytes.
- `pbrMetallicRoughness`: `metallicFactor` default 1, `roughnessFactor` default 1, both 0..1;
  `baseColorFactor` is 4 numbers in 0..1.
- `doubleSided` false means back-face culling is enabled.
- `extras` is "Application-specific data" and SHOULD be a JSON object.
- UV (0,0) is the upper-left of the image.
- `UNSIGNED_INT` components may only be used for indices; vertex attribute elements must be aligned
  to 4-byte boundaries.
- The specification may be used and reproduced "without fee or royalty".

Other formats:

- [S] No `FB_ngon_encoding` folder exists in the Khronos glTF repository's Vendor extensions
  (path returns 404; folder listing shows only `FB_geometry_metadata` under FB_).
  https://api.github.com/repos/KhronosGroup/glTF/contents/extensions/2.0/Vendor
- [V] USD: `UsdGeomMesh` has `faceVertexCounts` ("the number of vertices in each face") and
  `faceVertexIndices`; `subdivisionScheme` is one of `catmullClark` (default), `loop`, `bilinear`,
  `none`. https://openusd.org/release/api/class_usd_geom_mesh.html
- [V] "A usdz package is a zero compression, unencrypted zip archive" that may contain usda, usdc,
  usd, usdz, png, jpeg, exr, avif and audio files. https://openusd.org/release/spec_usdz.html
- [U] The 64-byte alignment rule for files inside a usdz, and whether Apple's Quick Look accepts a
  usdz whose only layer is text `.usda`. Both matter for the USDZ export milestone.
- [V] Binary STL: 80-byte header, uint32 triangle count, then per triangle a normal, three vertices
  (float32) and a uint16 attribute count. Secondary source: https://docs.fileformat.com/3d/stl/
- [V] OBJ files describe polygonal faces with `v` and `f` records (Library of Congress format
  description). https://www.loc.gov/preservation/digital/formats/fdd/fdd000507.shtml
- [S] GLTFKit2 is MIT but ships as a prebuilt xcframework for Apple platforms only;
  GLTFSceneKit is MIT and (by its name) depends on SceneKit. Neither can be used in a Linux-built core.
  https://raw.githubusercontent.com/warrenm/GLTFKit2/master/Package.swift
- [U] Whether a maintained pure-Swift glTF library with Linux support exists. Not searched in
  depth; the spec plans a small own reader and writer.
- [S] glTF-Validator is Apache-2.0. https://raw.githubusercontent.com/KhronosGroup/glTF-Validator/main/LICENSE
- [U] The exact glTF-Validator command line and how it is installed on Linux.
- [V] glTF-Sample-Assets models carry individual licences; the Box model is CC BY 4.0 (Cesium).
  https://raw.githubusercontent.com/KhronosGroup/glTF-Sample-Assets/main/Models/Box/README.md

## 8. Licences and distribution

- [V] FSF, May 2010: the conflict is between GPLv2 section 6 ("You may not impose any further
  restrictions on the recipients' exercise of the rights granted herein") and the App Store Terms of
  Service "Usage Rules"; FSF says the analysis "would apply to all versions of the GNU GPL and AGPL".
  Apple removed GNU Go from the store rather than change the terms.
  https://www.fsf.org/blogs/licensing/more-about-the-app-store-gpl-enforcement
  https://www.fsf.org/news/2010-05-app-store-compliance
- [V] Apple's current standard EULA still grants only "a nontransferable license to use the
  Licensed Application on any Apple-branded products that you own or control and as permitted by
  the Usage Rules", with an exception "to the extent as may be permitted by the licensing terms
  governing use of any open-sourced components included".
  https://www.apple.com/legal/internet-services/itunes/dev/stdeula/
- [V] VideoLAN relicensed the VLC engine from GPLv2-or-later to LGPLv2.1-or-later (press release,
  21 December 2011). https://www.videolan.org/press/lgpl-libvlc.html
- [U] The 2011 removal of VLC from the App Store and its cause (not opened). [U] Any statement that
  MIT, BSD, Apache-2.0 or MPL-2.0 are "App Store safe": common understanding, and the EULA exception
  above points that way, but we found no authoritative primary source and this is not legal advice.
- [V] Without a paid membership, Xcode can install to a personal device, but App IDs and device
  registrations "expire after 7 days" (up to 10 App IDs, 3 devices).
  https://developer.apple.com/support/compare-memberships/
- [U] The Apple Developer Program price (the page did not yield a number to our text scrape) and
  everything about AltStore or EU alternative marketplaces.
- [V] GitHub Actions: "The use of standard GitHub-hosted runners is free: In public repositories".
  Standard macOS runner labels listed include `macos-15`, `macos-26` and `macos-latest`.
  https://docs.github.com/en/billing/concepts/product-billing/github-actions
  https://docs.github.com/en/actions/reference/runners/github-hosted-runners
- [U] Which Xcode and iOS Simulator versions those runner images carry; Xcode Cloud terms.
- [U] Licences of Wings 3D, Dust3D, MeshLab and Bforartists; existence of any open-source Swift
  mesh modeler for iOS. Not needed by the design (no code is taken from any of them).

## 9. What the subagents could not deliver

For honesty about coverage: the Apple-stack agent verified only six documentation endpoints and
did no WWDC, competitor or CI research; the formats agent verified licences but none of the spec
text; the Blender agent could not open the tool pages. The lead closed the gaps that the design
depends on (sections 1, 2, 6, 7, 8) and left the rest marked [U] above. The largest remaining
blind spot is section 4: we have no primary-source knowledge of competitor gesture conventions.
