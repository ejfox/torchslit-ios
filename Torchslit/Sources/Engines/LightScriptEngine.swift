import AVFoundation
import UIKit

/// Engine for controlling torch timing and patterns
final class LightScriptEngine {

    // MARK: - Properties

    private let device: AVCaptureDevice
    private var intervalTimer: Timer?
    private var burstTimer: Timer?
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
