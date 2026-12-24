import MetalKit

final class Renderer {
    static let pixelFormat = MTLPixelFormat.bgra8Unorm
    static let loopSeconds = 3600.0
    let device: MTLDevice
    let queue: MTLCommandQueue
    private let pipelines: [Scene: MTLRenderPipelineState]

    private struct Uniforms { var size: SIMD2<Float>; var t: Float }

    init() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { throw CocoaError(.featureUnsupported) }
        self.device = device
        self.queue = queue
        let library = try device.makeLibrary(source: shaderSource, options: nil)
        pipelines = try Dictionary(uniqueKeysWithValues: Scene.allCases.map { scene in
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "fullScreen")
            descriptor.fragmentFunction = library.makeFunction(name: scene.rawValue)
            descriptor.colorAttachments[0].pixelFormat = Self.pixelFormat
            return (scene, try device.makeRenderPipelineState(descriptor: descriptor))
        })
    }

    func encode(_ scene: Scene, seconds: Double, size: CGSize, pass: MTLRenderPassDescriptor, into buffer: MTLCommandBuffer) {
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        var uniforms = Uniforms(size: [Float(size.width), Float(size.height)],
                                t: Float(seconds.truncatingRemainder(dividingBy: Self.loopSeconds) / Self.loopSeconds))
        encoder.setRenderPipelineState(pipelines[scene]!)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }
}
