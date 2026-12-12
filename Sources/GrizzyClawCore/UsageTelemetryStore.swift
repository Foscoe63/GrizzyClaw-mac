import Foundation

public struct UsageTelemetryEvent: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var timestamp: Date
    public var providerId: String
    public var model: String
    public var workspaceId: String?
    public var promptTokens: Int
    public var completionTokens: Int
    public var totalTokens: Int
    public var estimatedCostUSD: Double?

    public init(
        id: String = UUID().uuidString,
        timestamp: Date = Date(),
        providerId: String,
        model: String,
        workspaceId: String? = nil,
        promptTokens: Int,
        completionTokens: Int,
        totalTokens: Int,
        estimatedCostUSD: Double? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.providerId = providerId
        self.model = model
        self.workspaceId = workspaceId
        self.promptTokens = promptTokens
        self.completionTokens = completionTokens
        self.totalTokens = totalTokens
        self.estimatedCostUSD = estimatedCostUSD
    }
}

public struct UsageProviderBreakdown: Identifiable, Equatable, Sendable {
    public var providerId: String
    public var model: String
    public var events: Int
    public var promptTokens: Int
    public var completionTokens: Int
    public var totalTokens: Int
    public var estimatedCostUSD: Double

    public var id: String { "\(providerId)|\(model)" }
}

public enum UsageTelemetryStore {
    public static func append(_ event: UsageTelemetryEvent, url: URL = GrizzyClawPaths.usageJSONL) {
        do {
            try GrizzyClawPaths.ensureUserDataDirectoryExists()
            let enc = JSONEncoder()
            enc.dateEncodingStrategy = .iso8601
            var data = try enc.encode(event)
            data.append(contentsOf: "\n".utf8)
            if FileManager.default.fileExists(atPath: url.path) {
                let handle = try FileHandle(forWritingTo: url)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: data)
            } else {
                try data.write(to: url, options: .atomic)
            }
        } catch {
            GrizzyClawLog.error("usage telemetry write failed: \(error.localizedDescription)")
        }
    }

    public static func loadRecent(limit: Int = 500, url: URL = GrizzyClawPaths.usageJSONL) -> [UsageTelemetryEvent] {
        guard FileManager.default.fileExists(atPath: url.path),
              let text = try? String(contentsOf: url, encoding: .utf8)
        else { return [] }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        var events: [UsageTelemetryEvent] = []
        for line in text.split(separator: "\n") {
            let raw = String(line).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty, let data = raw.data(using: .utf8),
                  let event = try? dec.decode(UsageTelemetryEvent.self, from: data)
            else { continue }
            events.append(event)
        }
        if events.count > limit {
            return Array(events.suffix(limit))
        }
        return events
    }

    public static func breakdown(events: [UsageTelemetryEvent]) -> [UsageProviderBreakdown] {
        var buckets: [String: UsageProviderBreakdown] = [:]
        for e in events {
            let key = "\(e.providerId.lowercased())|\(e.model)"
            var row = buckets[key] ?? UsageProviderBreakdown(
                providerId: e.providerId,
                model: e.model,
                events: 0,
                promptTokens: 0,
                completionTokens: 0,
                totalTokens: 0,
                estimatedCostUSD: 0
            )
            row.events += 1
            row.promptTokens += e.promptTokens
            row.completionTokens += e.completionTokens
            row.totalTokens += e.totalTokens
            row.estimatedCostUSD += e.estimatedCostUSD ?? 0
            buckets[key] = row
        }
        return buckets.values.sorted {
            if $0.totalTokens != $1.totalTokens { return $0.totalTokens > $1.totalTokens }
            return $0.providerId.localizedCaseInsensitiveCompare($1.providerId) == .orderedAscending
        }
    }
}
