import SwiftUI
import AVFoundation

/// UIKit wrapper for camera preview layer
struct CameraPreviewView: UIViewRepresentable {
    @EnvironmentObject var cameraManager: CameraManager

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {
        // Update preview if needed
    }
}

class PreviewView: UIView {
    private var previewLayer: AVCaptureVideoPreviewLayer?

    override class var layerClass: AnyClass {
        AVCaptureVideoPreviewLayer.self
    }

    var videoPreviewLayer: AVCaptureVideoPreviewLayer {
        layer as! AVCaptureVideoPreviewLayer
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupPreview()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupPreview()
    }

    private func setupPreview() {
        backgroundColor = .black
        videoPreviewLayer.videoGravity = .resizeAspectFill

        // Setup capture session
        let session = AVCaptureSession()

        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device) else {
            return
        }

        if session.canAddInput(input) {
            session.addInput(input)
        }

        videoPreviewLayer.session = session

        Task.detached {
            session.startRunning()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        videoPreviewLayer.frame = bounds
    }
}
