import AVFoundation
import CoreImage
import Metal
import MetalKit

/// Engine for bulb-style capture with frame accumulation
final class BulbCaptureEngine {

    // MARK: - Properties

    private let device: AVCaptureDevice
    private var blendMode: BlendMode

    // Metal
    private var metalDevice: MTLDevice?
    private var commandQueue: MTLCommandQueue?
    private var computePipeline: MTLComputePipelineState?
    private var textureCache: CVMetalTextureCache?

    // Accumulation buffer (float for HDR accumulation)
    private var accumulationTexture: MTLTexture?
    private var frameCount: Int = 0
    private var textureWidth: Int = 0
    private var textureHeight: Int = 0

    // Thread safety
    private let processingQueue = DispatchQueue(label: "com.torchslit.accumulation", qos: .userInitiated)
    private var isAccumulating = false

    // MARK: - Init

    init(device: AVCaptureDevice, blendMode: BlendMode) {
        self.device = device
        self.blendMode = blendMode
        setupMetal()
    }

    // MARK: - Metal Setup

    private func setupMetal() {
        guard let mtlDevice = MTLCreateSystemDefaultDevice() else {
            print("Metal not available")
            return
        }

        metalDevice = mtlDevice
        commandQueue = mtlDevice.makeCommandQueue()

        // Reusable CVPixelBuffer→MTLTexture cache. Built once here — creating a
        // new cache every frame (as before) leaks and stalls the pipeline.
        CVMetalTextureCacheCreate(nil, nil, mtlDevice, nil, &textureCache)

        // Load compute shader
        guard let library = mtlDevice.makeDefaultLibrary() else {
            print("Failed to load Metal library")
            return
        }

        let functionName: String
        switch blendMode {
        case .max: functionName = "accumulateMax"
        case .additive: functionName = "accumulateAdd"
        case .average: functionName = "accumulateAverage"
        }

        guard let function = library.makeFunction(name: functionName) else {
            print("Failed to find function: \(functionName)")
            return
        }

        do {
            computePipeline = try mtlDevice.makeComputePipelineState(function: function)
        } catch {
            print("Failed to create compute pipeline: \(error)")
        }
    }

    private func createAccumulationTexture(width: Int, height: Int) {
        guard let device = metalDevice else { return }

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba32Float, // High precision for accumulation
            width: width,
            height: height,
            mipmapped: false
        )
        descriptor.usage = [.shaderRead, .shaderWrite]
        // .shared (not .private): the CPU must read this back in textureToImage()
        // via getBytes(), which a private texture cannot do, and clear it via
        // replace(region:). On iOS this is CPU+GPU accessible.
        descriptor.storageMode = .shared

        accumulationTexture = device.makeTexture(descriptor: descriptor)
        textureWidth = width
        textureHeight = height

        // Clear to black
        clearAccumulationBuffer()
    }

    private func clearAccumulationBuffer() {
        guard let texture = accumulationTexture else { return }
        let w = texture.width, h = texture.height
        // Zero the accumulator so the first frame blends against black, not
        // uninitialized GPU memory. .shared storage makes this CPU write valid.
        let zeros = [Float](repeating: 0, count: w * h * 4)
        zeros.withUnsafeBytes { raw in
            texture.replace(region: MTLRegionMake2D(0, 0, w, h),
                            mipmapLevel: 0,
                            withBytes: raw.baseAddress!,
                            bytesPerRow: w * 16)   // rgba32Float = 16 bytes/px
        }
    }

    // MARK: - Capture Control

    func lockExposure() {
        guard device.isExposureModeSupported(.locked) else { return }

        do {
            try device.lockForConfiguration()

            // Lock current exposure
            device.exposureMode = .locked

            // Lock white balance too
            if device.isWhiteBalanceModeSupported(.locked) {
                device.whiteBalanceMode = .locked
            }

            device.unlockForConfiguration()
        } catch {
            print("Failed to lock exposure: \(error)")
        }
    }

    func unlockExposure() {
        do {
            try device.lockForConfiguration()
            device.exposureMode = .continuousAutoExposure
            device.unlockForConfiguration()
        } catch {
            print("Failed to unlock exposure: \(error)")
        }
    }

    func startAccumulation() {
        processingQueue.async { [weak self] in
            self?.frameCount = 0
            self?.isAccumulating = true
        }
    }

    func accumulateFrame(_ pixelBuffer: CVPixelBuffer) {
        processingQueue.async { [weak self] in
            self?.processFrame(pixelBuffer)
        }
    }

    private func processFrame(_ pixelBuffer: CVPixelBuffer) {
        guard isAccumulating,
              let device = metalDevice,
              let commandQueue = commandQueue,
              let pipeline = computePipeline else { return }

        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)

        // Create accumulation texture if needed
        if accumulationTexture == nil || textureWidth != width || textureHeight != height {
            createAccumulationTexture(width: width, height: height)
        }

        guard let accTexture = accumulationTexture else { return }

        // Convert CVPixelBuffer to MTLTexture via the reusable cache built once
        // in setupMetal().
        guard let cache = textureCache else { return }

        var cvTexture: CVMetalTexture?
        let status = CVMetalTextureCacheCreateTextureFromImage(
            nil, cache, pixelBuffer, nil,
            .bgra8Unorm, width, height, 0,
            &cvTexture
        )

        guard status == kCVReturnSuccess,
              let cvTex = cvTexture,
              let inputTexture = CVMetalTextureGetTexture(cvTex) else { return }

        // Create command buffer and encoder
        guard let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeComputeCommandEncoder() else { return }

        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(inputTexture, index: 0)
        encoder.setTexture(accTexture, index: 1)

        // Pass frame count for averaging
        var count = UInt32(frameCount)
        encoder.setBytes(&count, length: MemoryLayout<UInt32>.size, index: 0)

        // Dispatch
        let threadGroupSize = MTLSize(width: 16, height: 16, depth: 1)
        let threadGroups = MTLSize(
            width: (width + 15) / 16,
            height: (height + 15) / 16,
            depth: 1
        )
        encoder.dispatchThreadgroups(threadGroups, threadsPerThreadgroup: threadGroupSize)
        encoder.endEncoding()

        commandBuffer.commit()

        frameCount += 1
    }

    func finalizeCapture() async -> CGImage? {
        return await withCheckedContinuation { continuation in
            processingQueue.async { [weak self] in
                guard let self else {
                    continuation.resume(returning: nil)
                    return
                }

                isAccumulating = false
                unlockExposure()

                // Convert accumulation texture to CGImage
                let image = self.textureToImage()
                continuation.resume(returning: image)
            }
        }
    }

    private func textureToImage() -> CGImage? {
        guard let texture = accumulationTexture,
              let device = metalDevice else { return nil }

        // Flush: accumulation command buffers are committed but not waited on, so
        // block until all queued GPU work has finished before reading the texture
        // back — otherwise getBytes() sees a partially-written frame.
        if let flush = commandQueue?.makeCommandBuffer() {
            flush.commit()
            flush.waitUntilCompleted()
        }
        _ = device

        let width = texture.width
        let height = texture.height
        let bytesPerPixel = 16 // RGBA32Float
        let bytesPerRow = width * bytesPerPixel

        var pixelData = [Float](repeating: 0, count: width * height * 4)

        // Read texture data
        texture.getBytes(
            &pixelData,
            bytesPerRow: bytesPerRow,
            from: MTLRegion(origin: MTLOrigin(x: 0, y: 0, z: 0),
                           size: MTLSize(width: width, height: height, depth: 1)),
            mipmapLevel: 0
        )

        // Convert float to 8-bit with tone mapping
        var rgbaData = [UInt8](repeating: 0, count: width * height * 4)

        for i in 0..<(width * height) {
            let baseIndex = i * 4
            for c in 0..<4 {
                // Simple gamma tone mapping
                let value = pixelData[baseIndex + c]
                let mapped = pow(min(max(value, 0), 1), 1.0 / 2.2)
                rgbaData[baseIndex + c] = UInt8(mapped * 255)
            }
        }

        // Create CGImage
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: &rgbaData,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        return context.makeImage()
    }
}
