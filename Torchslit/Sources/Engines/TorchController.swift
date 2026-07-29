import SwiftUI
import AVFoundation
import Combine

/// Drives the device torch (LED flash) as a programmable light source for
/// light-painting into a SEPARATE long-exposure camera.
///
/// Torchslit is the LIGHT, not the camera. There is no capture, preview, or
/// accumulation here — only torch control. (iOS exposes the torch only through
/// `AVCaptureDevice`, so we hold a device reference, but never run a capture
/// session or read frames.)
@MainActor
final class TorchController: ObservableObject {

    // MARK: - Published State

    @Published var isRunning = false        // a light session is active (shutter open)
    @Published var isTorchActive = false
    @Published var torchAvailable = false
    @Published var thermalState: ProcessInfo.ThermalState = .nominal

    @Published var torchIntensity: Float = 0.8
    @Published var burstDuration: BurstDuration = .half
    @Published var lightMode: LightMode = .manual
    @Published var strobeHz: Double = 10   // flashes/sec in .strobe mode

    @Published var elapsedTime: TimeInterval = 0
    @Published var burstCount: Int = 0

    // MARK: - Private

    private var lightEngine: LightScriptEngine?
    private var device: AVCaptureDevice?

    private var sessionStartTime: Date?
    private var timerCancellable: AnyCancellable?
    private var thermalObserver: NSObjectProtocol?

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
        setupTorch()
    }

    deinit {
        if let observer = thermalObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    // MARK: - Setup

    private func setupTorch() {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            print("No torch-capable device")
            return
        }
        self.device = device
        torchAvailable = device.hasTorch
        // The torch is controllable via the device alone — no capture session.
        lightEngine = LightScriptEngine(device: device)
    }

    private func setupThermalObserver() {
        thermalState = ProcessInfo.processInfo.thermalState
        thermalObserver = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.thermalState = ProcessInfo.processInfo.thermalState
            }
        }
    }

    // MARK: - Light Session

    /// Begin a light session — the window during which your camera's shutter is
    /// open and you're painting. In `.strobe` mode the torch auto-pulses; in
    /// `.manual` mode you fire bursts yourself; `.hold` keeps it on while pressed.
    func startSession() {
        guard !isRunning else { return }

        isRunning = true
        sessionStartTime = Date()
        elapsedTime = 0
        burstCount = 0

        timerCancellable = Timer.publish(every: 0.1, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                guard let self, let start = sessionStartTime else { return }
                elapsedTime = Date().timeIntervalSince(start)
            }

        if lightMode == .strobe {
            lightEngine?.startStrobe(frequency: strobeHz, intensity: torchIntensity)
        }

        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
    }

    func stopSession() {
        guard isRunning else { return }

        isRunning = false
        timerCancellable?.cancel()
        lightEngine?.stopStrobe()
        lightEngine?.stopIntervalBursts()
        setTorchOn(false)

        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    // MARK: - Torch

    /// Fire a single timed flash — the core paint stroke. Works any time, so you
    /// can test-flash and aim before opening the shutter.
    func triggerBurst() {
        guard torchAvailable else { return }

        isTorchActive = true
        burstCount += 1

        lightEngine?.burst(
            duration: burstDuration.seconds,
            intensity: torchIntensity
        ) { [weak self] in
            Task { @MainActor in self?.isTorchActive = false }
        }
    }

    /// Live-apply a new strobe rate mid-session so dragging the slider is
    /// immediately visible (startStrobe restarts cleanly).
    func applyStrobeRate() {
        guard isRunning, lightMode == .strobe else { return }
        lightEngine?.startStrobe(frequency: strobeHz, intensity: torchIntensity)
    }

    /// Hold-to-light: torch stays on until turned off.
    func setTorchOn(_ on: Bool) {
        guard torchAvailable else { return }
        if on {
            lightEngine?.torchOn(intensity: torchIntensity)
        } else {
            lightEngine?.torchOff()
        }
        isTorchActive = on
    }
}

// MARK: - Enums

enum LightMode: String, CaseIterable {
    case manual = "Manual"   // tap to flash
    case strobe = "Strobe"   // auto-repeating pulses
    case hold   = "Hold"     // torch on while held

    var icon: String {
        switch self {
        case .manual: return "hand.tap"
        case .strobe: return "timer"
        case .hold:   return "hand.raised.fill"
        }
    }

    var hint: String {
        switch self {
        case .manual: return "Tap the bolt to paint one flash at a time."
        case .strobe: return "Torch pulses at the set rate while running — wave the phone to draw a dotted trail."
        case .hold:   return "Hold the bolt to keep the torch on."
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
