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

extension Renderer {
    func image(of scene: Scene, seconds: Double, size: CGSize) -> CGImage? {
        let width = Int(size.width), height = Int(size.height), row = width * 4
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.pixelFormat, width: width, height: height, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor), let buffer = queue.makeCommandBuffer() else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].storeAction = .store
        encode(scene, seconds: seconds, size: size, pass: pass, into: buffer)
        buffer.commit()
        buffer.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: row * height)
        texture.getBytes(&bytes, bytesPerRow: row, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        guard let provider = CGDataProvider(data: Data(bytes) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue).union(.byteOrder32Little)
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: row, space: space, bitmapInfo: info,
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
