import Foundation

/// A recorded light-painting sequence — the torch-event timeline for one session,
/// exportable as JSON so a lighting setup can be reproduced exactly. (This app is
/// the light; the image itself lives on your separate camera.)
struct LightRecipe: Codable {
    let id: UUID
    let recordedAt: Date

    let totalDuration: TimeInterval
    let torchEvents: [TorchEvent]

    init(duration: TimeInterval, torchEvents: [TorchEvent]) {
        self.id = UUID()
        self.recordedAt = Date()
        self.totalDuration = duration
        self.torchEvents = torchEvents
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

        return "\(durationStr) • \(burstCount) bursts"
    }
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

extension LightRecipe {
    var timelineItems: [RecipeTimelineItem] {
        var items: [RecipeTimelineItem] = []
        items.append(RecipeTimelineItem(time: 0, label: "Start", type: .start))

        for event in torchEvents where event.type == .on {
            items.append(RecipeTimelineItem(
                time: event.timestamp,
                label: "Burst \(Int(event.intensity * 100))%",
                type: .burst
            ))
        }

        items.append(RecipeTimelineItem(time: totalDuration, label: "End", type: .end))
        return items.sorted { $0.time < $1.time }
    }
}
