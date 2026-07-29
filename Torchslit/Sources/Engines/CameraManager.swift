import SwiftUI
import AVFoundation
import Combine

/// Central manager for camera, torch, and capture state
@MainActor
final class CameraManager: ObservableObject {

    // MARK: - Published State

    @Published var isCapturing = false
    @Published var isTorchActive = false
    @Published var torchAvailable = false
    @Published var thermalState: ProcessInfo.ThermalState = .nominal

    @Published var torchIntensity: Float = 0.8
    @Published var burstDuration: BurstDuration = .half
    @Published var captureMode: CaptureMode = .manualBurst
    @Published var blendMode: BlendMode = .max

    @Published var elapsedTime: TimeInterval = 0
    @Published var frameCount: Int = 0

    // MARK: - Engines

    private var bulbEngine: BulbCaptureEngine?
    private var lightEngine: LightScriptEngine?
    private var captureSession: AVCaptureSession?

    // MARK: - Private State

    private var captureStartTime: Date?
    private var timerCancellable: AnyCancellable?
    private var thermalObserver: NSObjectProtocol?
    private let frameQueue = DispatchQueue(label: "com.torchslit.frames", qos: .userInitiated)
    private var frameForwarder: FrameForwarder?

    // MARK: - Computed

    var formattedDuration: String {
        let minutes = Int(elapsedTime) / 60
        let seconds = Int(elapsedTime) % 60
        let tenths = Int((elapsedTime.truncatingRemainder(dividingBy: 1)) * 10)
        return String(format: "%02d:%02d.%d", minutes, seconds, tenths)
    }

    // MARK: - Init

    init() {
        setupThermalObserver()
        Task {
            await setupCamera()
        }
    }

    deinit {
        if let observer = thermalObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    // MARK: - Setup

    private func setupCamera() async {
        // Request camera permission
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        if status == .notDetermined {
            await AVCaptureDevice.requestAccess(for: .video)
        }

        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            print("No camera available")
            return
        }

        torchAvailable = device.hasTorch

        // Initialize engines
        bulbEngine = BulbCaptureEngine(device: device, blendMode: blendMode)
        lightEngine = LightScriptEngine(device: device)

        // Setup capture session
        let session = AVCaptureSession()
        session.sessionPreset = .hd1920x1080

        do {
            let input = try AVCaptureDeviceInput(device: device)
            if session.canAddInput(input) {
                session.addInput(input)
            }

            // Video output for frame capture
            let videoOutput = AVCaptureVideoDataOutput()
            videoOutput.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ]
            videoOutput.alwaysDiscardsLateVideoFrames = false

            // Deliver frames to the accumulation engine. Without a sample-buffer
            // delegate the output is added but never fires — the root cause of
            // "never captures a frame." Runs on a dedicated serial queue, off-main;
            // the engine gates on its own isAccumulating flag, so frames outside a
            // capture are ignored.
            let engine = bulbEngine
            let forwarder = FrameForwarder { [weak self] pixelBuffer in
                engine?.accumulateFrame(pixelBuffer)
                guard let self else { return }
                Task { @MainActor in
                    guard self.isCapturing else { return }
                    self.frameCount += 1
                }
            }
            videoOutput.setSampleBufferDelegate(forwarder, queue: frameQueue)
            frameForwarder = forwarder

            if session.canAddOutput(videoOutput) {
                session.addOutput(videoOutput)
            }

            captureSession = session

            // Start session on background thread
            Task.detached(priority: .userInitiated) {
                session.startRunning()
            }
        } catch {
            print("Failed to setup camera: \(error)")
        }
    }

    private func setupThermalObserver() {
        thermalObserver = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.thermalState = ProcessInfo.processInfo.thermalState
        }
    }

    // MARK: - Capture Controls

    func startCapture() {
        guard !isCapturing else { return }

        isCapturing = true
        captureStartTime = Date()
        frameCount = 0
        elapsedTime = 0

        // Lock exposure settings
        bulbEngine?.lockExposure()

        // Start frame accumulation
        bulbEngine?.startAccumulation()

        // Start timer
        timerCancellable = Timer.publish(every: 0.1, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                guard let self, let start = captureStartTime else { return }
                elapsedTime = Date().timeIntervalSince(start)
            }

        // Start interval bursts if in that mode
        if captureMode == .intervalBurst {
            lightEngine?.startIntervalBursts(
                interval: 3.0,
                duration: burstDuration.seconds,
                intensity: torchIntensity
            )
        }

        // Haptic feedback
        let generator = UIImpactFeedbackGenerator(style: .heavy)
        generator.impactOccurred()
    }

    func stopCapture() {
        guard isCapturing else { return }

        isCapturing = false
        timerCancellable?.cancel()

        // Stop interval bursts
        lightEngine?.stopIntervalBursts()

        // Finalize and save
        Task {
            if let image = await bulbEngine?.finalizeCapture() {
                await saveToPhotos(image)
            }
        }

        // Haptic feedback
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(.success)
    }

    // MARK: - Torch Controls

    func triggerBurst() {
        guard isCapturing, torchAvailable else { return }

        isTorchActive = true

        lightEngine?.burst(
            duration: burstDuration.seconds,
            intensity: torchIntensity
        ) { [weak self] in
            Task { @MainActor in
                self?.isTorchActive = false
            }
        }
    }

    func setTorchOn(_ on: Bool) {
        guard torchAvailable else { return }

        if on {
            lightEngine?.torchOn(intensity: torchIntensity)
        } else {
            lightEngine?.torchOff()
        }
        isTorchActive = on
    }

    // MARK: - Save

    private func saveToPhotos(_ image: CGImage) async {
        // TODO: Save to Photos library with metadata
        print("Saving image: \(image.width)x\(image.height), \(frameCount) frames, \(formattedDuration)")
    }
}

// MARK: - Frame Forwarder

/// Bridges `AVCaptureVideoDataOutput`'s delegate callback (which fires on a
/// background queue) to the accumulation engine. Kept as a separate NSObject so
/// the `@MainActor` CameraManager doesn't have to be the delegate.
private final class FrameForwarder: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    private let onFrame: (CVPixelBuffer) -> Void
    init(onFrame: @escaping (CVPixelBuffer) -> Void) { self.onFrame = onFrame }

    func captureOutput(_ output: AVCaptureOutput,
                       didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        onFrame(pixelBuffer)
    }
}

// MARK: - Enums

enum CaptureMode: String, CaseIterable {
    case manualBurst = "Manual"
    case intervalBurst = "Interval"
    case liveTouch = "Live"

    var icon: String {
        switch self {
        case .manualBurst: return "hand.tap"
        case .intervalBurst: return "timer"
        case .liveTouch: return "hand.draw"
        }
    }
}

enum BurstDuration: Double, CaseIterable {
    case quarter = 0.25
    case half = 0.5
    case one = 1.0
    case two = 2.0
    case five = 5.0

    var seconds: TimeInterval { rawValue }

    var label: String {
        switch self {
        case .quarter: return "0.25s"
        case .half: return "0.5s"
        case .one: return "1s"
        case .two: return "2s"
        case .five: return "5s"
        }
    }
}

enum BlendMode: String, CaseIterable {
    case max = "Max"
    case additive = "Add"
    case average = "Avg"
}
