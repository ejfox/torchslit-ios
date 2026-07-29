import AVFoundation
import UIKit

/// Engine for controlling torch timing and patterns
final class LightScriptEngine {

    // MARK: - Properties

    private let device: AVCaptureDevice
    private var intervalTimer: Timer?
    private var burstTimer: Timer?
    private var strobeTimer: DispatchSourceTimer?
    private let strobeQueue = DispatchQueue(label: "com.torchslit.strobe", qos: .userInteractive)
    private var currentScript: LightScript?

    // Event log for recipe export
    private var eventLog: [TorchEvent] = []
    private var scriptStartTime: Date?

    // Safety
    private var consecutiveBurstCount = 0
    private let maxConsecutiveBursts = 10
    private var lastBurstEnd: Date?
    private let minCooldown: TimeInterval = 0.1

    // MARK: - Init

    init(device: AVCaptureDevice) {
        self.device = device
    }

    deinit {
        torchOff()
        stopIntervalBursts()
        strobeTimer?.cancel()
    }

    // MARK: - Basic Torch Control

    func torchOn(intensity: Float) {
        guard device.hasTorch, device.isTorchAvailable else { return }

        do {
            try device.lockForConfiguration()
            try device.setTorchModeOn(level: intensity)
            device.unlockForConfiguration()

            logEvent(.on, intensity: intensity)
        } catch {
            print("Failed to turn torch on: \(error)")
        }
    }

    func torchOff() {
        guard device.hasTorch else { return }

        do {
            try device.lockForConfiguration()
            device.torchMode = .off
            device.unlockForConfiguration()

            logEvent(.off, intensity: 0)
        } catch {
            print("Failed to turn torch off: \(error)")
        }
    }

    // MARK: - Burst Control

    func burst(duration: TimeInterval, intensity: Float, completion: (() -> Void)? = nil) {
        // Safety: check cooldown
        if let lastEnd = lastBurstEnd {
            let elapsed = Date().timeIntervalSince(lastEnd)
            if elapsed < minCooldown {
                completion?()
                return
            }
        }

        // Safety: limit consecutive bursts
        consecutiveBurstCount += 1
        if consecutiveBurstCount > maxConsecutiveBursts {
            print("Too many consecutive bursts, cooling down")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.consecutiveBurstCount = 0
            }
            completion?()
            return
        }

        // Turn on
        torchOn(intensity: intensity)

        // Haptic feedback
        let generator = UIImpactFeedbackGenerator(style: .rigid)
        generator.impactOccurred()

        // Schedule off
        burstTimer?.invalidate()
        burstTimer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
            self?.torchOff()
            self?.lastBurstEnd = Date()
            completion?()
        }
    }

    // MARK: - Interval Bursts

    func startIntervalBursts(interval: TimeInterval, duration: TimeInterval, intensity: Float) {
        stopIntervalBursts()

        // Immediate first burst
        burst(duration: duration, intensity: intensity)

        // Schedule repeating
        intervalTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.burst(duration: duration, intensity: intensity)
        }
    }

    func stopIntervalBursts() {
        intervalTimer?.invalidate()
        intervalTimer = nil
        burstTimer?.invalidate()
        burstTimer = nil
        torchOff()
    }

    // MARK: - Fast Strobe

    /// Reliable strobe range. The torch is toggled via AVCaptureDevice
    /// reconfiguration, which has real per-toggle latency — above ~20 Hz the LED
    /// can't fully switch off between flashes, so gaps stop being clean. We cap
    /// there and stay honest rather than promise disco rates the hardware fakes.
    static let maxStrobeHz: Double = 25
    static let minStrobeHz: Double = 0.5

    /// Continuous strobe at `frequency` Hz, 50% duty. Toggles the torch directly
    /// on a high-priority timer — deliberately bypassing burst()'s manual-use
    /// cooldown/consecutive limits (which would cap it at ~10 Hz), but still
    /// aborting if the device overheats. This is what turns a waved phone into a
    /// dotted/dashed light trail.
    func startStrobe(frequency: Double, intensity: Float) {
        stopStrobe()
        guard device.hasTorch, device.isTorchAvailable else { return }

        let f = min(max(frequency, Self.minStrobeHz), Self.maxStrobeHz)
        let halfPeriod = 1.0 / (f * 2.0)   // one toggle per half-cycle = 50% duty

        var isOn = false
        let timer = DispatchSource.makeTimerSource(queue: strobeQueue)
        timer.schedule(deadline: .now(), repeating: halfPeriod, leeway: .milliseconds(1))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            // Thermal guard: fast strobing heats the LED quickly.
            if !self.checkThermalState() {
                self.stopStrobe()
                return
            }
            isOn.toggle()
            self.setTorchRaw(on: isOn, intensity: intensity)
        }
        strobeTimer = timer
        timer.resume()
    }

    func stopStrobe() {
        strobeTimer?.cancel()
        strobeTimer = nil
        torchOff()
    }

    /// Minimal, fast torch toggle for the strobe hot path — no logging, no safety
    /// bookkeeping, no completion. Just flip the hardware as quickly as it allows.
    private func setTorchRaw(on: Bool, intensity: Float) {
        guard device.hasTorch, device.isTorchAvailable else { return }
        do {
            try device.lockForConfiguration()
            if on {
                try device.setTorchModeOn(level: min(max(intensity, 0.01), 1.0))
            } else {
                device.torchMode = .off
            }
            device.unlockForConfiguration()
        } catch {
            // Ignore transient lock failures — the next toggle recovers.
        }
    }

    // MARK: - Light Script Playback

    func playScript(_ script: LightScript, startTime: Date = Date()) {
        stopScript()

        currentScript = script
        scriptStartTime = startTime
        eventLog = []

        // Schedule each event
        for event in script.events {
            let fireTime = startTime.addingTimeInterval(event.startTime)
            let delay = fireTime.timeIntervalSinceNow

            if delay > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    self?.executeScriptEvent(event)
                }
            }
        }
    }

    private func executeScriptEvent(_ event: LightScriptEvent) {
        burst(duration: event.duration, intensity: event.intensity)
    }

    func stopScript() {
        currentScript = nil
        scriptStartTime = nil
        torchOff()
    }

    // MARK: - Event Logging

    private func logEvent(_ type: TorchEventType, intensity: Float) {
        guard let start = scriptStartTime else { return }

        let event = TorchEvent(
            timestamp: Date().timeIntervalSince(start),
            type: type,
            intensity: intensity
        )
        eventLog.append(event)
    }

    func getEventLog() -> [TorchEvent] {
        return eventLog
    }

    func clearEventLog() {
        eventLog = []
    }

    // MARK: - Safety

    func checkThermalState() -> Bool {
        let state = ProcessInfo.processInfo.thermalState
        switch state {
        case .critical, .serious:
            print("Thermal state too high for torch: \(state)")
            return false
        default:
            return true
        }
    }
}

// MARK: - Supporting Types

struct TorchEvent: Codable {
    let timestamp: TimeInterval
    let type: TorchEventType
    let intensity: Float
}

enum TorchEventType: String, Codable {
    case on
    case off
}
