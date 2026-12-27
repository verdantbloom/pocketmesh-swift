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

The two tests that save and open through the Files window use a build with an ad-hoc signature, which needs no Apple
account. Nothing has been tried on a real iPhone or iPad yet.

## Feedback and the network

The app uses the network for one thing: *File > Send feedback*. What you write there becomes a **public** issue in this
repository, through the service at `mesh.verdantbloom.bar`. Nothing is sent before you tap Send.

- Sent: your words, the kind you picked, the versions of the app and the system, the device model, the window size, the
  time, the number of objects, vertices, edges and faces, and the error on screen without names of files or of things in
  the document.
- Sent only while the switch is on: a picture of the app's own window. The title and the names of files and objects are
  hidden in it, but the model itself is visible.
- Never sent: the document, its name, or anything that identifies the device.
- Without a connection the report waits in the app's private storage, outside backups, and goes when the app is next
  opened. At most 10 reports and 4 MB wait; the oldest pictures and reports make room.

`App/PocketMesh/PrivacyInfo.xcprivacy` declares this, and the use of `UserDefaults` for launch arguments. Apple asks for
both: see [data use](https://developer.apple.com/documentation/bundleresources/describing-data-use-in-privacy-manifests)
and [required reason API](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api).

Tests must never reach the real service. Debug builds send to this machine instead when started with
`-feedbackPort <port>`, and every UI test does that. The form is a copy of the one in
[pocketcad-swift](https://github.com/verdantbloom/pocketcad-swift): only `AppFeedback.swift` differs, so change the rest
there first.

## Layout

- `Sources/PocketMeshCore`: documents, checks, modifiers, editing, undo, picking, gestures, camera, GLB and STL. Pure
  Swift, no Apple frameworks and no Foundation
- `Sources/PocketMeshConformance`, `Sources/pmesh`: fixture runner and command line tool
- `Sources/Feedback`: what the feedback form sends, and the queue of what still has to go. Knows nothing about meshes
- `App`: the iOS app and its tests

## Licence

0BSD. The app contains no third-party code.
