import Foundation
import Observation
import OSLog
import PocketMeshCore

/// The open document and everything the interface does with it: editing, files, export and recovery.
@MainActor
@Observable
final class EditorStore {
    private(set) var editor = Editor()
    /// Counts up whenever the 3D view has something new to draw.
    private(set) var revision = 0
    /// Counts up whenever the whole scene should be shown.
    private(set) var fitRequests = 0

    struct Message: Equatable {
        let text: String
        /// Errors stopped something. Other messages only inform.
        let isError: Bool
    }
    private(set) var message: Message?
    private(set) var isBusy = false

    /// The file that "Save" writes to. Nil until the document has one.
    private(set) var file: URL?
    /// A finished export that waits to be shared.
    var export: ExportedFile?

    /// Things that would lose unsaved changes wait here until the user has agreed.
    enum Replacement { case new, pick, open(URL) }
    var waiting: Replacement?
    var isPickingFile = false
    var isPickingPlace = false

    private var recovery: Task<Void, Never>?
    /// Says what became of files. Names and contents stay private.
    private let log = Logger(subsystem: "bar.verdantbloom.mesh", category: "files")

    var title: String { file?.deletingPathExtension().lastPathComponent ?? editor.document.name ?? "Untitled" }

    /// Every change of the editor goes through here. `change` must not read the store: Swift stops the app when
    /// something is read while it is being changed.
    func edit(_ change: (inout Editor) -> Void) {
        let before = editor.step
        change(&editor)
        revision += 1
        if editor.step != before { saveForRecovery(after: .seconds(1)) }
    }

    func showAll() { fitRequests += 1 }
    func dismissMessage() { message = nil }
    func report(_ error: Error) {
        log.error("\(String(describing: type(of: error)), privacy: .public) \((error as NSError).code)")
        message = Message(text: EditorStore.describe(error), isError: true)
    }

    // MARK: Opening

    /// Asks first when there is something to lose.
    func replace(with next: Replacement) {
        if editor.hasChanges { waiting = next } else { goOn(with: next) }
    }

    func goOn(with next: Replacement) {
        waiting = nil
        switch next {
        case .new: show(Editor(), from: nil)
        case .pick: isPickingFile = true
        case .open(let url): open(url)
        }
    }

    func open(_ url: URL) {
        log.notice("opening a file")
        isBusy = true
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { Editor(try Document(parsing: try FileAccess.read(url))) }
            }.value
            isBusy = false
            switch result {
            case .success(let editor):
                log.notice("opened a file")
                show(editor, from: url)
            // What was open stays open.
            case .failure(let error): report(error)
            }
        }
    }

    private func show(_ editor: Editor, from url: URL?) {
        self.editor = editor
        file = url
        revision += 1
        message = editor.scene.issues.isEmpty ? nil : Message(text: editor.scene.issues.joined(separator: "\n"), isError: false)
        saveForRecovery(after: .zero)
        showAll()
    }

    // MARK: Saving

    func save() {
        guard let file else { return isPickingPlace = true }
        let document = editor.document, step = editor.step
        isBusy = true
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { try FileAccess.write(Data(document.text().utf8), to: file) }
            }.value
            isBusy = false
            switch result {
            case .success: finishSaving(step, to: file)
            case .failure(let error): report(error)
            }
        }
    }

    /// The system has written the file that `MeshFile` made of the current document.
    func finishSaving(_ step: Int, to url: URL) {
        file = url
        editor.markSaved(step)
        message = nil
        saveForRecovery(after: .zero)
    }

    // MARK: Exporting

    func exportGLB() {
        let document = editor.document, name = title
        isBusy = true
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { try ExportedFile(name: name + ".glb", bytes: try document.glb()) }
            }.value
            isBusy = false
            switch result {
            case .success(let file): export = file
            case .failure(let error): report(error)
            }
        }
    }

    // MARK: Recovery

    nonisolated private static let recoveryFile = URL.applicationSupportDirectory.appendingPathComponent("Recovered.pmesh")

    /// Unsaved work is kept in the app, in case the system closes it. Saved work needs no copy.
    private func saveForRecovery(after delay: Duration) {
        let earlier = recovery
        earlier?.cancel()
        recovery = Task {
            // Two of them must never write at the same time.
            await earlier?.value
            try? await Task.sleep(for: delay)
            if Task.isCancelled { return }
            let document = editor.hasChanges ? editor.document : nil
            await Task.detached { EditorStore.keep(document) }.value
        }
    }

    /// The same at once, for when the app may be stopped any moment.
    func saveForRecoveryNow() {
        recovery?.cancel()
        EditorStore.keep(editor.hasChanges ? editor.document : nil)
    }

    nonisolated private static func keep(_ document: Document?) {
        guard let document else {
            try? FileManager.default.removeItem(at: recoveryFile)
            return
        }
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        try? Data(document.text().utf8).write(to: recoveryFile, options: .atomic)
    }

    /// Brings back work that was not saved when the app was last closed.
    func recover() {
        guard let data = try? Data(contentsOf: EditorStore.recoveryFile),
            let document = try? Document(parsing: Array(data))
        else { return }
        editor = Editor(document, isSaved: false)
        revision += 1
        message = Message(text: "This is unsaved work from last time.", isError: false)
        showAll()
    }

    func forgetRecovery() { try? FileManager.default.removeItem(at: EditorStore.recoveryFile) }

    // MARK: Messages

    private static func describe(_ error: Error) -> String {
        switch error {
        case let error as InvalidDocument:
            let more = error.problems.count - 1
            return error.problems[0] + (more == 0 ? "" : more == 1 ? "\nThere is 1 more problem." : "\nThere are \(more) more problems.")
        case let error as ExportError: return error.message
        default: return error.localizedDescription
        }
    }
}
