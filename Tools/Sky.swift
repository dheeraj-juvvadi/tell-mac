// Regenerate a still for the welcome scene. No graphics work runs at app startup.
import AppKit
import Metal

let width = Int(CommandLine.arguments[1])!
let height = width * 5 / 8
let device = MTLCreateSystemDefaultDevice()!
let library = try device.makeLibrary(
  source: String(contentsOfFile: "Tools/Sky.metal", encoding: .utf8), options: nil)
let pipe = try device.makeComputePipelineState(function: library.makeFunction(name: "sky")!)
let desc = MTLTextureDescriptor.texture2DDescriptor(
  pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
desc.usage = .shaderWrite
desc.storageMode = .shared
let image = device.makeTexture(descriptor: desc)!
let queue = device.makeCommandQueue()!
for start in stride(from: 0, to: height, by: 96) {
  autoreleasepool {
    let buffer = queue.makeCommandBuffer()!
    let encoder = buffer.makeComputeCommandEncoder()!
    encoder.setComputePipelineState(pipe)
    encoder.setTexture(image, index: 0)
    var offset = UInt32(start)
    encoder.setBytes(&offset, length: 4, index: 0)
    encoder.dispatchThreads(
      MTLSize(width: width, height: min(96, height - start), depth: 1),
      threadsPerThreadgroup: MTLSize(width: 16, height: 8, depth: 1))
    encoder.endEncoding()
    buffer.commit()
    buffer.waitUntilCompleted()
    precondition(buffer.status == .completed)
  }
}
let rep = NSBitmapImageRep(
  bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
  samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
  bytesPerRow: width * 4, bitsPerPixel: 32)!
image.getBytes(
  rep.bitmapData!, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height),
  mipmapLevel: 0)
let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.965])!
try jpeg.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
