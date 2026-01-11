import Foundation

/// Metadata for a captured long exposure
struct CaptureRecipe: Codable {
    let id: UUID
    let capturedAt: Date

    // Exposure info
    let totalDuration: TimeInterval
    let frameCount: Int
    let blendMode: String

    // Torch events timeline
    let torchEvents: [TorchEvent]

    // Camera settings (locked values)
    let iso: Float?
    let exposureDuration: Double?
    let whiteBalance: WhiteBalanceValues?

    init(
        duration: TimeInterval,
        frameCount: Int,
        blendMode: BlendMode,
        torchEvents: [TorchEvent],
        iso: Float? = nil,
        exposureDuration: Double? = nil,
        whiteBalance: WhiteBalanceValues? = nil
    ) {
        self.id = UUID()
        self.capturedAt = Date()
        self.totalDuration = duration
        self.frameCount = frameCount
        self.blendMode = blendMode.rawValue
        self.torchEvents = torchEvents
        self.iso = iso
        self.exposureDuration = exposureDuration
        self.whiteBalance = whiteBalance
    }

    // MARK: - Export

    func toJSON() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(self)
    }

    func toJSONString() -> String? {
        guard let data = toJSON() else { return nil }
        return String(data: data, encoding: .utf8)
    }

    // MARK: - Summary

    var summary: String {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.minute, .second]
        formatter.unitsStyle = .abbreviated

        let durationStr = formatter.string(from: totalDuration) ?? "\(Int(totalDuration))s"
        let burstCount = torchEvents.filter { $0.type == .on }.count

        return "\(durationStr) • \(frameCount) frames • \(burstCount) bursts"
    }
}

struct WhiteBalanceValues: Codable {
    let temperature: Float
    let tint: Float
}

// MARK: - Recipe Timeline View Model

struct RecipeTimelineItem: Identifiable {
    let id = UUID()
    let time: TimeInterval
    let label: String
    let type: RecipeEventType
}

enum RecipeEventType {
    case start
    case burst
    case end
}

extension CaptureRecipe {
    var timelineItems: [RecipeTimelineItem] {
        var items: [RecipeTimelineItem] = []

        // Start
        items.append(RecipeTimelineItem(time: 0, label: "Start", type: .start))

        // Torch events
        for event in torchEvents where event.type == .on {
            items.append(RecipeTimelineItem(
                time: event.timestamp,
                label: "Burst \(Int(event.intensity * 100))%",
                type: .burst
            ))
        }

        // End
        items.append(RecipeTimelineItem(
            time: totalDuration,
            label: "End",
            type: .end
        ))

        return items.sorted { $0.time < $1.time }
    }
}
