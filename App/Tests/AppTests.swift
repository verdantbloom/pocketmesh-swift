import PocketMeshCore
import XCTest

@testable import PocketMesh

/// Runs inside the app. The core has its own tests in the package.
@MainActor
final class AppTests: XCTestCase {
    /// Draws an image and returns its pixels as blue, green, red, alpha.
    private func render(_ editor: Editor, size: Int = 400) throws -> [SIMD4<UInt8>] {
        let renderer = try Renderer()
        try renderer.load(RenderBuffers(editor))
        var camera = OrbitCamera()
        let view = Vec2(Double(size), Double(size))
        camera.fit(try XCTUnwrap(editor.scene.bounds), viewSize: view)
        let image = try XCTUnwrap(renderer.image(camera: camera, size: view, scale: 1))
        XCTAssertEqual(image.bytesPerRow, size * 4)
        let bytes = try XCTUnwrap(image.dataProvider?.data)
        var pixels = [SIMD4<UInt8>](repeating: .zero, count: size * size)
        _ = pixels.withUnsafeMutableBytes { (bytes as Data).copyBytes(to: $0) }
        return pixels
    }

    /// The colour of what is selected.
    private func isOrange(_ p: SIMD4<UInt8>) -> Bool { Int(p.z) > 90 && Int(p.z) > Int(p.x) * 2 && p.z > p.y && p.y > p.x }

    func testDrawsTheCubeAndWhatIsSelected() throws {
        var editor = Editor()
        let plain = try render(editor)
        XCTAssertFalse(plain.contains(where: isOrange))
        // The grey of the cube, in three shades.
        let grey = plain.filter { $0.z > 60 && abs(Int($0.x) - Int($0.z)) < 30 && $0.x > 60 }
        XCTAssertGreaterThan(Double(grey.count) / Double(plain.count), 0.1)

        editor.selectAll()
        let outlined = try render(editor).filter(isOrange).count
        XCTAssertGreaterThan(outlined, 200)
        editor.setEditing(true)
        editor.selectAll()
        XCTAssertGreaterThan(try render(editor).filter(isOrange).count, outlined * 3, "whole faces are coloured")
    }

    private func wait(for store: EditorStore) async throws {
        for _ in 0..<200 where store.isBusy { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertFalse(store.isBusy)
    }

    func testOpensEditsAndSavesAFile() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("Test \(UUID().uuidString).pmesh")
        defer { try? FileManager.default.removeItem(at: file) }
        let text = Document.cube().text().replacingOccurrences(of: #""version": 1"#, with: #""version": 1, "later": {"a": [1.50]}"#)
        XCTAssertTrue(text.contains("later"))
        try Data(text.utf8).write(to: file)
        let store = EditorStore()
        store.open(file)
        try await wait(for: store)
        XCTAssertNil(store.message)
        XCTAssertEqual(store.title, file.deletingPathExtension().lastPathComponent)

        store.edit { $0.addCube() }
        XCTAssertTrue(store.editor.hasChanges)
        store.replace(with: .new)
        XCTAssertNotNil(store.waiting, "it asks before it throws work away")
        store.waiting = nil
        store.save()
        try await wait(for: store)
        XCTAssertFalse(store.editor.hasChanges)
        let saved = Array(try Data(contentsOf: file))
        XCTAssertEqual(try Document(parsing: saved), store.editor.document)
        XCTAssertTrue(String(decoding: saved, as: UTF8.self).contains("1.50"))

        store.exportGLB()
        try await wait(for: store)
        let export = try XCTUnwrap(store.export)
        XCTAssertEqual(export.url.pathExtension, "glb")
        XCTAssertEqual(Array(try Data(contentsOf: export.url)), try store.editor.document.glb())
        ExportedFile.cleanUp()
        XCTAssertFalse(FileManager.default.fileExists(atPath: export.url.path))
    }

    func testUnsavedWorkComesBack() {
        let store = EditorStore()
        store.edit { $0.addCube() }
        store.saveForRecoveryNow()
        let next = EditorStore()
        next.recover()
        XCTAssertEqual(next.editor.document, store.editor.document)
        XCTAssertTrue(next.editor.hasChanges)
        store.edit { $0.undo() }
        store.saveForRecoveryNow()
        let last = EditorStore()
        last.recover()
        XCTAssertNil(last.message, "there is nothing to bring back")
    }

    func testThePrivacyManifestIsInTheApp() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
        let manifest = try PropertyListSerialization.propertyList(from: try Data(contentsOf: url), format: nil)
        let entries = try XCTUnwrap(manifest as? [String: Any])
        XCTAssertEqual(entries["NSPrivacyTracking"] as? Bool, false)
        XCTAssertEqual((entries["NSPrivacyCollectedDataTypes"] as? [Any])?.count, 2)
    }
}
