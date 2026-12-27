import Feedback
import PocketMeshCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Bindable var store: EditorStore

    @State private var feedback = FeedbackForm()
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.verticalSizeClass) private var height

    /// On an iPad, and on an iPhone held sideways, the panel stands beside the 3D view.
    private var isPanelBeside: Bool { width == .regular || height == .compact }

    var body: some View {
        NavigationStack {
            Viewport(store: store, revision: store.revision, fitRequests: store.fitRequests)
                .overlay { if store.isBusy { ProgressView().controlSize(.large) } }
                .overlay(alignment: .topTrailing) {
                    Button("Show all", systemImage: "arrow.up.left.and.arrow.down.right", action: store.showAll)
                        .labelStyle(.iconOnly)
                        .frame(width: 44, height: 44)
                        .background(.bar, in: .circle)
                        .padding(8)
                }
                .safeAreaInset(edge: .top, spacing: 0) {
                    if let message = store.message {
                        MessageBanner(
                            text: feedback.isTakingPicture ? FeedbackReport.withoutNames(message.text) : message.text,
                            isError: message.isError, dismiss: store.dismissMessage)
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if !isPanelBeside { panel.padding().background(.bar) }
                }
                .safeAreaInset(edge: .trailing, spacing: 0) {
                    if isPanelBeside {
                        ScrollView { panel.padding() }
                            .scrollBounceBehavior(.basedOnSize)
                            .frame(width: 320)
                            .background(.bar)
                    }
                }
                .navigationTitle(feedback.isTakingPicture ? "pocketmesh" : store.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(.visible, for: .navigationBar)
                .toolbar { toolbar }
        }
        .fileImporter(isPresented: $store.isPickingFile, allowedContentTypes: [.pocketmesh, .json]) { result in
            switch result {
            case .success(let url): store.open(url)
            case .failure(let error): store.report(error)
            }
        }
        .modifier(SaveWindow(store: store))
        .sheet(item: $store.export) { ShareSheet(url: $0.url).presentationDetents([.medium, .large]) }
        .confirmationDialog(
            "Your changes are not saved.",
            isPresented: Binding(get: { store.waiting != nil }, set: { if !$0 { store.waiting = nil } }),
            titleVisibility: .visible, presenting: store.waiting
        ) { next in
            Button("Discard changes", role: .destructive) { store.goOn(with: next) }
        }
        .feedback(feedback)
    }

    private var panel: some View { EditPanel(store: store, hidesNames: feedback.isTakingPicture) }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        let isToolRunning = store.editor.tool != nil
        ToolbarItem(placement: .topBarLeading) {
            Menu("File", systemImage: "doc") {
                Button("New", systemImage: "plus") { store.replace(with: .new) }
                Button("Open…", systemImage: "folder") { store.replace(with: .pick) }
                Button("Save", systemImage: "square.and.arrow.down") { store.save() }
                    .disabled(store.file != nil && !store.editor.hasChanges)
                Button("Save as…", systemImage: "square.and.arrow.down.on.square") { store.isPickingPlace = true }
                Button("Send feedback", systemImage: "bubble.left") { feedback.open(state: store.feedbackState) }
            }
            .disabled(isToolRunning)
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button("Undo", systemImage: "arrow.uturn.backward") { store.edit { $0.undo() } }
                .disabled(store.editor.undoLabel == nil)
            Button("Redo", systemImage: "arrow.uturn.forward") { store.edit { $0.redo() } }
                .disabled(store.editor.redoLabel == nil)
            Button("Export GLB", systemImage: "square.and.arrow.up", action: store.exportGLB)
                .disabled(isToolRunning || store.isBusy)
        }
    }
}

/// The system's window for choosing where to save. It gets the document only while it is open, so that drawing
/// the interface never makes a copy.
private struct SaveWindow: ViewModifier {
    @Bindable var store: EditorStore

    func body(content: Content) -> some View {
        let file = store.isPickingPlace ? MeshFile(store.editor) : nil
        content.fileExporter(
            isPresented: $store.isPickingPlace, document: file, contentType: .pocketmesh, defaultFilename: store.title
        ) { result in
            switch result {
            case .success(let url): store.finishSaving(store.editor.step, to: url)
            case .failure(let error): store.report(error)
            }
        }
    }
}

private struct MessageBanner: View {
    let text: String
    let isError: Bool
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "info.circle.fill")
                .accessibilityHidden(true)
            Text(text).font(.callout).accessibilityIdentifier(isError ? "error" : "notice")
            Spacer()
            Button("Dismiss", systemImage: "xmark", action: dismiss)
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
        }
        .padding(.leading)
        .padding(.vertical, 8)
        .foregroundStyle(.white)
        .background(isError ? Color(red: 0.55, green: 0.13, blue: 0.13) : Color(red: 0.16, green: 0.27, blue: 0.42))
    }
}
