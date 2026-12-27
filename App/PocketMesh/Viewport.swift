import MetalKit
import PocketMeshCore
import SwiftUI

/// The 3D view. One finger orbits or drives the running tool, two move and zoom, a tap selects or confirms. Two
/// fingers tapping undo or cancel, three redo. Everything has a button as well.
struct Viewport: UIViewRepresentable {
    let store: EditorStore
    /// Changes of these two make SwiftUI call `updateUIView`.
    let revision: Int
    let fitRequests: Int

    func makeUIView(context: Context) -> ViewportView { ViewportView(store: store) }

    func updateUIView(_ view: ViewportView, context: Context) { view.update(revision: revision, fitRequests: fitRequests) }
}

final class ViewportView: MTKView, MTKViewDelegate, DrawsItself {
    private let store: EditorStore
    private var renderer: Renderer?
    private var revision = -1
    private var fitRequests = -1
    private var camera = OrbitCamera()
    private var touches = TouchTracker()
    /// The size the camera was last set up for.
    private var knownSize = Vec2.zero

    init(store: EditorStore) {
        self.store = store
        super.init(frame: .zero, device: nil)
        colorPixelFormat = Renderer.colorFormat
        depthStencilPixelFormat = Renderer.depthFormat
        sampleCount = Renderer.sampleCount
        clearColor = Renderer.background
        // Draw only when something changed.
        isPaused = true
        enableSetNeedsDisplay = true
        isMultipleTouchEnabled = true
        do {
            let renderer = try Renderer()
            device = renderer.device
            delegate = self
            self.renderer = renderer
        } catch {
            show(message: (error as? Renderer.Failure)?.message ?? error.localizedDescription)
        }
        isAccessibilityElement = true
        accessibilityIdentifier = "viewport"
        accessibilityLabel = "3D view"
        accessibilityHint = "Tap to select. Drag to turn. Use two fingers to move and zoom."
        accessibilityTraits = [.image, .allowsDirectInteraction]
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("not used") }

    func update(revision: Int, fitRequests: Int) {
        if revision != self.revision {
            self.revision = revision
            do {
                try renderer?.load(RenderBuffers(store.editor))
            } catch {
                show(message: (error as? Renderer.Failure)?.message ?? error.localizedDescription)
            }
        }
        if fitRequests != self.fitRequests {
            self.fitRequests = fitRequests
            fit()
        }
        setNeedsDisplay()
    }

    private func show(message: String) {
        let label = UILabel()
        label.text = message
        label.textColor = .white
        label.textAlignment = .center
        label.numberOfLines = 0
        label.frame = bounds
        label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(label)
    }

    // MARK: Camera

    private var viewSize: Vec2 { Vec2(Double(bounds.width), Double(bounds.height)) }

    private func fit() {
        guard viewSize.min() > 0 else { return }
        camera.fit(store.editor.scene.bounds ?? Bounds(min: .zero, max: Vec3(20, 20, 20)), viewSize: viewSize)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard viewSize != knownSize, viewSize.min() > 0 else { return }
        if knownSize == .zero { fit() } else { camera.resize(from: knownSize, to: viewSize) }
        knownSize = viewSize
        setNeedsDisplay()
    }

    override var accessibilityValue: String? {
        get {
            let yaw = Int((camera.yaw + 360).truncatingRemainder(dividingBy: 360).rounded())
            let width = camera.halfHeight * 2 * viewSize.x / viewSize.y
            return "Seen from \(yaw) degrees around, \(Int(camera.pitch.rounded())) degrees up, "
                + "\(width.formatted(.number.precision(.significantDigits(1...3)))) millimetres wide"
        }
        set {}
    }

    // MARK: Touches

    private func id(_ touch: UITouch) -> Int { ObjectIdentifier(touch).hashValue }

    private func place(_ touch: UITouch) -> Vec2 {
        let p = touch.location(in: self)
        return Vec2(Double(p.x), Double(p.y))
    }

    override func touchesBegan(_ new: Set<UITouch>, with event: UIEvent?) {
        for touch in new { touches.began(id(touch), at: place(touch), time: touch.timestamp) }
    }

    override func touchesMoved(_ moved: Set<UITouch>, with event: UIEvent?) {
        let places = Dictionary(uniqueKeysWithValues: moved.map { (id($0), place($0)) })
        perform(touches.moved(places))
    }

    override func touchesEnded(_ gone: Set<UITouch>, with event: UIEvent?) {
        for touch in gone { perform(touches.ended(id(touch), time: touch.timestamp)) }
    }

    override func touchesCancelled(_ gone: Set<UITouch>, with event: UIEvent?) { touches.cancelled() }

    private func perform(_ gesture: TouchTracker.Gesture?) {
        let isToolRunning = store.editor.tool != nil
        let camera = camera, size = viewSize
        switch gesture {
        case nil: break
        case .drag(let old, let new) where new.count == 1 && isToolRunning:
            store.edit { $0.dragTool(from: old[0], to: new[0], camera: camera, viewSize: size) }
        case .drag(let old, let new):
            self.camera.drag(from: old, to: new, viewSize: size)
            setNeedsDisplay()
        case .tap(1, let place):
            store.edit { isToolRunning ? $0.confirmTool() : $0.tap(at: place, camera: camera, viewSize: size) }
        case .tap(2, _): store.edit { isToolRunning ? $0.cancelTool() : $0.undo() }
        case .tap(3, _): store.edit { $0.redo() }
        case .tap: break
        }
    }

    // MARK: Drawing

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { setNeedsDisplay() }

    func draw(in view: MTKView) {
        guard let renderer, let pass = currentRenderPassDescriptor, let drawable = currentDrawable else { return }
        renderer.draw(
            camera: camera, size: Vec2(Double(drawableSize.width), Double(drawableSize.height)),
            scale: Float(contentScaleFactor), to: pass
        ) { $0.present(drawable) }
    }

    func still() -> UIImage? {
        renderer?.image(
            camera: camera, size: Vec2(Double(drawableSize.width), Double(drawableSize.height)),
            scale: Float(contentScaleFactor)
        ).map { UIImage(cgImage: $0) }
    }
}
