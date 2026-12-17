import SwiftUI
import MetalKit
import CoreImage

final class MetalVideoRenderer: NSObject, MTKViewDelegate {
    private let ciContext: CIContext
    private let commandQueue: MTLCommandQueue?
    private var currentImage: CIImage?
    private let lock = NSLock()

    init(device: MTLDevice, ciContext: CIContext) {
        self.ciContext = ciContext
        self.commandQueue = device.makeCommandQueue()
        super.init()
    }

    func update(image: CIImage?) {
        lock.lock()
        currentImage = image
        lock.unlock()
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        lock.lock()
        let image = currentImage
        lock.unlock()

        guard let commandBuffer = commandQueue?.makeCommandBuffer(),
              let drawable = view.currentDrawable else {
            return
        }

        let drawableSize = view.drawableSize
        guard drawableSize.width > 0, drawableSize.height > 0 else {
            commandBuffer.commit()
            return
        }

        let destinationBounds = CGRect(origin: .zero, size: drawableSize)

        if let image, image.extent.width > 0, image.extent.height > 0 {
            let scaleX = drawableSize.width / image.extent.width
            let scaleY = drawableSize.height / image.extent.height
            let scale = min(scaleX, scaleY)

            let scaledWidth = image.extent.width * scale
            let scaledHeight = image.extent.height * scale
            let offsetX = (drawableSize.width - scaledWidth) * 0.5
            let offsetY = (drawableSize.height - scaledHeight) * 0.5

            let transform = CGAffineTransform(translationX: -image.extent.origin.x, y: -image.extent.origin.y)
                .scaledBy(x: scale, y: scale)
                .translatedBy(x: offsetX / scale, y: offsetY / scale)

            let positioned = image.transformed(by: transform)
            let background = CIImage(color: CIColor(red: 0.04, green: 0.04, blue: 0.04, alpha: 1.0))
                .cropped(to: destinationBounds)
            let composited = positioned.composited(over: background)

            let destination = CIRenderDestination(
                width: Int(drawableSize.width),
                height: Int(drawableSize.height),
                pixelFormat: view.colorPixelFormat,
                commandBuffer: commandBuffer,
                mtlTextureProvider: { drawable.texture }
            )
            destination.isFlipped = false

            do {
                try ciContext.startTask(toRender: composited, from: destinationBounds, to: destination, at: .zero)
            } catch {
                // Fallback direct render if CIRenderDestination fails
                let colorSpace = CGColorSpace(name: CGColorSpace.itur_709) ?? CGColorSpaceCreateDeviceRGB()
                ciContext.render(composited, to: drawable.texture, commandBuffer: commandBuffer, bounds: destinationBounds, colorSpace: colorSpace)
            }
        } else {
            let background = CIImage(color: CIColor(red: 0.05, green: 0.05, blue: 0.05, alpha: 1.0))
                .cropped(to: destinationBounds)
            let colorSpace = CGColorSpace(name: CGColorSpace.itur_709) ?? CGColorSpaceCreateDeviceRGB()
            ciContext.render(background, to: drawable.texture, commandBuffer: commandBuffer, bounds: destinationBounds, colorSpace: colorSpace)
        }

        commandBuffer.present(drawable)
        commandBuffer.commit()
    }
}

struct MetalVideoView: UIViewRepresentable {
    @ObservedObject var playerController: VideoPlayerController

    func makeCoordinator() -> MetalVideoRenderer {
        MetalVideoRenderer(
            device: playerController.pipeline.metalDevice,
            ciContext: playerController.pipeline.ciContext
        )
    }

    func makeUIView(context: Context) -> MTKView {
        let mtkView = MTKView()
        mtkView.device = playerController.pipeline.metalDevice
        mtkView.delegate = context.coordinator
        mtkView.framebufferOnly = false
        mtkView.enableSetNeedsDisplay = true
        mtkView.isPaused = true
        mtkView.colorPixelFormat = .bgra8Unorm
        mtkView.clearColor = MTLClearColor(red: 0.04, green: 0.04, blue: 0.04, alpha: 1.0)
        mtkView.contentMode = .scaleAspectFit
        playerController.attach(metalView: mtkView, renderer: context.coordinator)
        return mtkView
    }

    func updateUIView(_ uiView: MTKView, context: Context) {
        playerController.attach(metalView: uiView, renderer: context.coordinator)
    }
}
