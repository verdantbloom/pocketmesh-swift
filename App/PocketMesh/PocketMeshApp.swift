import SwiftUI

@main
struct PocketMeshApp: App {
    @State private var store: EditorStore
    @Environment(\.scenePhase) private var phase

    init() {
        ExportedFile.cleanUp()
        let store = EditorStore()
        // Before the system can hand over a file to open, so that opening it asks about unsaved work.
        PocketMeshApp.start(store)
        _store = State(initialValue: store)
    }

    var body: some Scene {
        WindowGroup {
            ContentView(store: store)
                // The viewport has one, dark, set of colours.
                .preferredColorScheme(.dark)
                .onOpenURL { store.replace(with: .open($0)) }
        }
        .onChange(of: phase) {
            if phase == .background { store.saveForRecoveryNow() }
        }
    }

    /// Debug builds understand the launch arguments `-fresh YES`, which forgets unsaved work, and
    /// `-open /path/to/file.pmesh`.
    private static func start(_ store: EditorStore) {
        #if DEBUG
            let arguments = UserDefaults.standard
            if arguments.bool(forKey: "fresh") { store.forgetRecovery() }
            if let path = arguments.string(forKey: "open") { return store.open(URL(fileURLWithPath: path)) }
        #endif
        store.recover()
    }
}
