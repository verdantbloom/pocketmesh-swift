import CoreGraphics
import Metal
import PocketMeshCore
import simd

/// Draws faces, lines and points. All geometry and colours come from `RenderBuffers`.
@MainActor
final class Renderer {
    static let colorFormat = MTLPixelFormat.bgra8Unorm
    static let depthFormat = MTLPixelFormat.depth32Float
    static let sampleCount = 4
    static let background = MTLClearColor(red: 0.10, green: 0.11, blue: 0.13, alpha: 1)

    struct Failure: Error {
        let message: String
    }

    // Must match Shaders.metal.
    private struct Uniforms {
        var clip: simd_float4x4
        /// The camera axes.
        var right: SIMD4<Float>
        var up: SIMD4<Float>
        var viewer: SIMD4<Float>
        var viewport: SIMD2<Float>
        /// Width of lines or points, in pixels.
        var size: Float
        /// How far to bring them forward, in clip space.
        var lift: Float
    }

    /// Nil buffers are empty: Metal has none without bytes.
    private struct Model {
        let triangles: MTLBuffer?
        let vertexCount: Int
        let lines: MTLBuffer?
        let groundCount: Int
        let edgeCount: Int
        let points: MTLBuffer?
        let pointCount: Int
        let origin: Vec3
        let reach: Double
    }

    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let surface: MTLRenderPipelineState
    private let line: MTLRenderPipelineState
    private let point: MTLRenderPipelineState
    private let depth: MTLDepthStencilState
    private var model: Model?

    init() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
            let library = device.makeDefaultLibrary()
        else { throw Failure(message: "This device cannot show 3D graphics.") }
        func pipeline(_ vertex: String, _ fragment: String) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: vertex)
            d.fragmentFunction = library.makeFunction(name: fragment)
            d.colorAttachments[0].pixelFormat = Renderer.colorFormat
            d.depthAttachmentPixelFormat = Renderer.depthFormat
            d.rasterSampleCount = Renderer.sampleCount
            return try device.makeRenderPipelineState(descriptor: d)
        }
        surface = try pipeline("surface_vertex", "surface_fragment")
        line = try pipeline("line_vertex", "flat_fragment")
        point = try pipeline("point_vertex", "flat_fragment")
        let d = MTLDepthStencilDescriptor()
        d.depthCompareFunction = .lessEqual
        d.isDepthWriteEnabled = true
        guard let depth = device.makeDepthStencilState(descriptor: d) else {
            throw Failure(message: "This device cannot show 3D graphics.")
        }
        self.depth = depth
        self.device = device
        self.queue = queue
    }

    func load(_ buffers: RenderBuffers) throws {
        model = nil
        func upload(_ values: [Float]) throws -> MTLBuffer? {
            if values.isEmpty { return nil }
            guard let buffer = device.makeBuffer(bytes: values, length: values.count * MemoryLayout<Float>.stride) else {
                throw Failure(message: "There is not enough graphics memory for this model.")
            }
            return buffer
        }
        model = Model(
            triangles: try upload(buffers.triangles), vertexCount: buffers.triangles.count / 9,
            lines: try upload(buffers.lines), groundCount: buffers.groundLines,
            edgeCount: buffers.lines.count / 12 - buffers.groundLines,
            points: try upload(buffers.points), pointCount: buffers.points.count / 6,
            origin: buffers.origin, reach: buffers.reach)
    }

    /// Draws one frame. `size` is in pixels and `scale` is pixels per point.
    func draw(
        camera: OrbitCamera, size: Vec2, scale: Float, to pass: MTLRenderPassDescriptor,
        then finish: (MTLCommandBuffer) -> Void
    ) {
        guard let commands = queue.makeCommandBuffer(),
            let encoder = commands.makeRenderCommandEncoder(descriptor: pass)
        else { return }
        if let model, size.x > 0, size.y > 0 {
            encode(model, camera: camera, size: size, scale: scale, to: encoder)
        }
        encoder.endEncoding()
        finish(commands)
        commands.commit()
    }

    /// The same frame as an image. What is on screen itself cannot be read back.
    func image(camera: OrbitCamera, size: Vec2, scale: Float) -> CGImage? {
        let width = Int(size.x)
        let height = Int(size.y)
        func texture(_ format: MTLPixelFormat, samples: Int) -> MTLTexture? {
            let d = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: format, width: width, height: height, mipmapped: false)
            d.usage = .renderTarget
            d.sampleCount = samples
            d.textureType = samples > 1 ? .type2DMultisample : .type2D
            d.storageMode = samples > 1 ? .private : .shared
            return device.makeTexture(descriptor: d)
        }
        guard width > 0, height > 0, let target = texture(Renderer.colorFormat, samples: 1),
            let color = texture(Renderer.colorFormat, samples: Renderer.sampleCount),
            let depth = texture(Renderer.depthFormat, samples: Renderer.sampleCount),
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
            let pixels = context.data
        else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = color
        pass.colorAttachments[0].resolveTexture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.colorAttachments[0].clearColor = Renderer.background
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 1

        var commands: MTLCommandBuffer?
        draw(camera: camera, size: size, scale: scale, to: pass) { commands = $0 }
        commands?.waitUntilCompleted()
        guard commands?.status == .completed else { return nil }
        target.getBytes(
            pixels, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        return context.makeImage()
    }

    private func encode(
        _ model: Model, camera: OrbitCamera, size: Vec2, scale: Float, to encoder: MTLRenderCommandEncoder
    ) {
        let range = model.reach + (camera.target - model.origin).length
        let m = camera.clipMatrix(origin: model.origin, depth: range, viewSize: size)
        /// One pixel towards the viewer, in clip space.
        let pixel = Float(camera.halfHeight / size.y / range)
        var uniforms = Uniforms(
            clip: simd_float4x4(m[0], m[1], m[2], m[3]),
            right: SIMD4(SIMD3<Float>(camera.right), 0), up: SIMD4(SIMD3<Float>(camera.up), 0),
            viewer: SIMD4(SIMD3<Float>(camera.toViewer), 0), viewport: SIMD2<Float>(size), size: 0, lift: 0)
        func draw(
            _ pipeline: MTLRenderPipelineState, _ buffer: MTLBuffer?, from start: Int = 0, count: Int, width: Float,
            lift: Float
        ) {
            guard let buffer, count > 0 else { return }
            uniforms.size = width * scale
            // As far forward as it is wide keeps a line or a point on a slope from sinking into the face.
            uniforms.lift = lift * width * scale * pixel
            encoder.setRenderPipelineState(pipeline)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
            encoder.setVertexBuffer(buffer, offset: 0, index: 0)
            if pipeline === surface {
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: count)
            } else {
                encoder.drawPrimitives(
                    type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count, baseInstance: start)
            }
        }
        encoder.setDepthStencilState(depth)
        draw(surface, model.triangles, count: model.vertexCount, width: 0, lift: 0)
        draw(line, model.lines, count: model.groundCount, width: 1, lift: 0)
        draw(line, model.lines, from: model.groundCount, count: model.edgeCount, width: 1.75, lift: 2)
        draw(point, model.points, count: model.pointCount, width: 9, lift: 1)
    }
}
