# pocketmesh-swift

3D mesh modeler (Blender-style): Swift for iPhone and iPad. Part of [pocketcad](https://github.com/verdantbloom/pocketcad).

Status: first version. Object and Edit mode; select vertices, edges and faces by tapping; move, with a lock to one axis
and typed distances; extrude faces; undo and redo; open and save `.pmesh`; export GLB. Mirror, array, triangulate and
subdivide modifiers in a file are shown and exported, but cannot be edited yet.

- [SPEC.md](SPEC.md): what gets built, milestone by milestone
- [RESEARCH.md](RESEARCH.md): sources, and what was not verified
- [Shared file format](https://github.com/verdantbloom/pocketcad/blob/main/MESH-FORMAT.md), which overrides this repo's SPEC.md where they differ
- [Shared test fixtures](https://github.com/verdantbloom/pocketcad/tree/main/fixtures/mesh)
- SHARED.md: this track's original format proposal, superseded

## Touch

| Fingers | Without a tool | While moving or extruding |
|---|---|---|
| tap | select; beside everything: select nothing | done |
| drag | turn the view | move the selection |
| two fingers drag, pinch | move and zoom the view | the same |
| two fingers tap | undo | cancel |
| three fingers tap | redo | |

Done, cancel, undo, redo, all and none have buttons too.

## Build and test

The core needs Swift 6.3 or newer, on Linux or macOS. There is nothing else to install.

```sh
swift test --disable-xctest        # all core tests
swift run pmesh conformance        # the shared fixtures
swift run pmesh conformance Fixtures
swift run pmesh new cube --size 20 cube.pmesh
swift run pmesh info cube.pmesh
swift run pmesh convert cube.pmesh cube.glb
```

The shared fixtures are read from `../fixtures/mesh`, which is where they are when this repo is checked out inside
[pocketcad](https://github.com/verdantbloom/pocketcad). Anywhere else, set `POCKETCAD_MESH_FIXTURES` to that folder.

To check a GLB with the Khronos validator, which needs Node.js and is not part of the app:

```sh
npm install --no-save gltf-validator@2.0.0-dev.3.10
node scripts/validate-glb.mjs cube.glb
```

The app needs a Mac with Xcode 26 or newer. Open `App/PocketMesh.xcodeproj` and run the `PocketMesh` scheme. For a real
device, pick your own team under Signing. CI builds the app without signing, uses it on a simulated iPhone, and keeps
the screenshots as an artifact of the run.

Not proven yet: picking a file in the "Open" window. In the Simulator, iOS mostly keeps that window open and never hands
the file to the app; the UI test marks this as an expected failure. Saving through the window, and opening a file by its
path, are tested. Nothing has been tried on a real iPhone or iPad.

## Layout

- `Sources/PocketMeshCore`: documents, checks, modifiers, editing, undo, picking, gestures, camera, GLB and STL. Pure
  Swift, no Apple frameworks and no Foundation
- `Sources/PocketMeshConformance`, `Sources/pmesh`: fixture runner and command line tool
- `App`: the iOS app and its tests

## Licence

0BSD. The app contains no third-party code.
