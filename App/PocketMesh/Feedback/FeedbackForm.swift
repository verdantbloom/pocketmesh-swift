import Feedback
import Observation
import SwiftUI
import UIKit

/// A view that UIKit cannot copy into a picture, because the graphics processor draws it.
@MainActor
protocol DrawsItself: UIView {
    /// What the view shows now.
    func still() -> UIImage?
}

/// Takes a picture of the app's own window, and then opens the feedback form.
@MainActor
@Observable
final class FeedbackForm {
    struct Draft: Identifiable {
        let id = UUID()
        /// A JPEG.
        let picture: Data?
        let viewport: String
        let state: [String: FeedbackReport.Fact]
    }

    /// While this is true, the app must not show names of documents.
    private(set) var isTakingPicture = false
    fileprivate(set) var draft: Draft?
    /// Any view in the window.
    @ObservationIgnored fileprivate weak var anchor: UIView?

    func open(state: [String: FeedbackReport.Fact]) {
        if isTakingPicture || draft != nil { return }
        isTakingPicture = true
        Task {
            // Time for the menu to close and for the names to go.
            try? await Task.sleep(for: .milliseconds(600))
            let window = anchor?.window
            let size = window?.bounds.size ?? .zero
            let scale = window?.screen.scale ?? 1
            draft = Draft(
                picture: window.flatMap { FeedbackForm.picture(of: $0) },
                viewport: "\(Int(size.width))x\(Int(size.height)) @\(Int(scale))",
                state: state)
            isTakingPicture = false
        }
    }

    static func picture(of window: UIWindow) -> Data? {
        // A picture on top of each view that draws itself, just for a moment.
        let stills = drawing(in: window).compactMap { view -> UIView? in
            guard let image = view.still() else { return nil }
            let still = UIImageView(image: image)
            still.frame = view.bounds
            view.addSubview(still)
            return still
        }
        defer { stills.forEach { $0.removeFromSuperview() } }

        let format = UIGraphicsImageRendererFormat()
        format.scale = min(2, window.screen.scale, 1170 / max(1, window.bounds.width))
        format.opaque = true
        format.preferredRange = .standard
        var isDrawn = false
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            isDrawn = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        return isDrawn ? FeedbackReport.smallEnough { image.jpegData(compressionQuality: $0) } : nil
    }

    private static func drawing(in view: UIView) -> [any DrawsItself] {
        if let view = view as? any DrawsItself { return [view] }
        return view.subviews.flatMap { drawing(in: $0) }
    }
}

extension View {
    /// Shows the form when it is opened, and sends what is still waiting whenever the app is opened.
    func feedback(_ form: FeedbackForm) -> some View { modifier(FeedbackSheet(form: form)) }
}

private struct FeedbackSheet: ViewModifier {
    @Bindable var form: FeedbackForm
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        content
            .background { Anchor(form: form).accessibilityHidden(true) }
            .sheet(item: $form.draft) { FeedbackView(draft: $0) }
            .onChange(of: phase, initial: true) {
                if phase == .active { Task { await AppFeedback.sender.sendWaiting() } }
            }
    }
}

/// Tells the form which window it is in.
private struct Anchor: UIViewRepresentable {
    let form: FeedbackForm

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        form.anchor = view
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {}
}
