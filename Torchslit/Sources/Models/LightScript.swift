import Foundation

/// A replayable lighting pattern
struct LightScript: Codable, Identifiable {
    let id: UUID
    var name: String
    var events: [LightScriptEvent]
    var createdAt: Date
    var updatedAt: Date

    init(name: String, events: [LightScriptEvent] = []) {
        self.id = UUID()
        self.name = name
        self.events = events
        self.createdAt = Date()
        self.updatedAt = Date()
    }

    var totalDuration: TimeInterval {
        events.map { $0.startTime + $0.duration }.max() ?? 0
    }

    mutating func addEvent(_ event: LightScriptEvent) {
        events.append(event)
        events.sort { $0.startTime < $1.startTime }
        updatedAt = Date()
    }

    mutating func removeEvent(at index: Int) {
        guard events.indices.contains(index) else { return }
        events.remove(at: index)
        updatedAt = Date()
    }
}

/// A single torch event in a script
struct LightScriptEvent: Codable, Identifiable {
    let id: UUID
    var startTime: TimeInterval   // Offset from script start
    var duration: TimeInterval    // How long torch stays on
    var intensity: Float          // 0.0 - 1.0

    init(startTime: TimeInterval, duration: TimeInterval, intensity: Float = 1.0) {
        self.id = UUID()
        self.startTime = startTime
        self.duration = duration
        self.intensity = min(max(intensity, 0), 1)
    }

    var endTime: TimeInterval {
        startTime + duration
    }
}

// MARK: - Preset Scripts

extension LightScript {
    static let presets: [LightScript] = [
        .singleBurst,
        .doubleTap,
        .strobe,
        .fadePattern,
    ]

    static var singleBurst: LightScript {
        LightScript(name: "Single Burst", events: [
            LightScriptEvent(startTime: 0, duration: 0.5, intensity: 1.0)
        ])
    }

    static var doubleTap: LightScript {
        LightScript(name: "Double Tap", events: [
            LightScriptEvent(startTime: 0, duration: 0.2, intensity: 1.0),
            LightScriptEvent(startTime: 0.4, duration: 0.2, intensity: 1.0)
        ])
    }

    static var strobe: LightScript {
        var events: [LightScriptEvent] = []
        for i in 0..<5 {
            events.append(LightScriptEvent(
                startTime: Double(i) * 0.3,
                duration: 0.1,
                intensity: 1.0
            ))
        }
        return LightScript(name: "Strobe x5", events: events)
    }

    static var fadePattern: LightScript {
        LightScript(name: "Fade Pattern", events: [
            LightScriptEvent(startTime: 0, duration: 0.5, intensity: 0.3),
            LightScriptEvent(startTime: 1.0, duration: 0.5, intensity: 0.6),
            LightScriptEvent(startTime: 2.0, duration: 0.5, intensity: 1.0),
        ])
    }
}

// MARK: - Storage

@MainActor
final class LightScriptStore: ObservableObject {
    @Published var scripts: [LightScript] = LightScript.presets

    private let storageKey = "com.torchslit.scripts"

    init() {
        load()
    }

    func save(_ script: LightScript) {
        if let index = scripts.firstIndex(where: { $0.id == script.id }) {
            scripts[index] = script
        } else {
            scripts.append(script)
        }
        persist()
    }

    func delete(_ script: LightScript) {
        scripts.removeAll { $0.id == script.id }
        persist()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([LightScript].self, from: data) else {
            return
        }
        scripts = decoded
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(scripts) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }
}
