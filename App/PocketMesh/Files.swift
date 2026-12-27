import Foundation
import PocketMeshCore
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// Declared in Info.plist.
    static let pocketmesh = UTType(exportedAs: "bar.verdantbloom.pocketmesh")
}

/// Reads and writes files of other apps and of iCloud, which need permission and may have to be downloaded first.
enum FileAccess {
    private struct TooLarge: LocalizedError {
        var errorDescription: String? { "This file is larger than 64 MB, which is too large to open." }
    }

    static func read(_ url: URL) throws -> [UInt8] {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var problem: NSError?
        var result: Result<[UInt8], Error> = .failure(CocoaError(.fileReadUnknown))
        NSFileCoordinator().coordinate(readingItemAt: url, error: &problem) { url in
            result = Result {
                if let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 64 << 20 { throw TooLarge() }
                return Array(try Data(contentsOf: url))
            }
        }
        if let problem { throw problem }
        return try result.get()
    }

    static func write(_ data: Data, to url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var problem: NSError?
        var result: Result<Void, Error> = .failure(CocoaError(.fileWriteUnknown))
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &problem) { url in
            result = Result { try data.write(to: url, options: .atomic) }
        }
        if let problem { throw problem }
        try result.get()
    }
}

/// The document as the system's "save" window wants it.
struct MeshFile: FileDocument {
    static let readableContentTypes: [UTType] = [.pocketmesh]
    let document: Document
    let step: Int

    init(_ editor: Editor) {
        document = editor.document
        step = editor.step
    }

    /// Never used: files are opened by `EditorStore`, which explains what is wrong with them.
    init(configuration: ReadConfiguration) throws { throw CocoaError(.featureUnsupported) }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(document.text().utf8))
    }
}

/// A file made for sharing.
struct ExportedFile: Identifiable {
    let url: URL
    var id: URL { url }

    private static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Export")

    init(name: String, bytes: [UInt8]) throws {
        // A folder of its own, because an earlier file may still be on its way somewhere.
        let folder = ExportedFile.folder.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // A document's name may hold characters that a file's name cannot.
        let safe = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        url = folder.appendingPathComponent(safe.hasPrefix(".") ? "Untitled" + safe : safe)
        try Data(bytes).write(to: url, options: .atomic)
    }

    /// Removes the files of earlier runs.
    static func cleanUp() { try? FileManager.default.removeItem(at: folder) }
}

/// The system's share sheet.
struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
