import Foundation

/// Refuse-before-evict RAM check for Orchestrator local-model handoff.
public enum OrchestratorRAMSafety {
    /// Conservative footprint assumed for one on-device MLX chat model (weights + KV).
    public static let estimatedLocalModelBytes: UInt64 = 6 * 1024 * 1024 * 1024

    public struct Decision: Sendable, Equatable {
        public var allowed: Bool
        public var reason: String
        public var physicalMemoryBytes: UInt64
        public var neededBytes: UInt64
    }

    /// When preflight is off, always admits. When on, requires the child
    /// footprint (and an extra parent copy if coexistence is requested).
    public static func preflight(
        configuration: OrchestratorConfiguration = OrchestratorConfigurationStore.load(),
        childCount: Int = 1
    ) -> Decision {
        let physical = ProcessInfo.processInfo.physicalMemory
        let children = max(1, childCount)
        var needed = estimatedLocalModelBytes * UInt64(children)
        if configuration.coexistenceEnabled {
            needed += estimatedLocalModelBytes
        }
        let headroom = physical / 5
        let availableForModels = physical > headroom ? physical - headroom : physical / 2

        if !configuration.ramSafetyPreflightEnabled {
            return Decision(
                allowed: true,
                reason: "RAM-safety preflight is off.",
                physicalMemoryBytes: physical,
                neededBytes: needed
            )
        }
        if needed <= availableForModels {
            return Decision(
                allowed: true,
                reason: "Admitted: need \(gigabytes(needed)) GB, ~\(gigabytes(availableForModels)) GB budgeted.",
                physicalMemoryBytes: physical,
                neededBytes: needed
            )
        }
        return Decision(
            allowed: false,
            reason:
                "Insufficient RAM for \(children) local helper(s): need ~\(gigabytes(needed)) GB, "
                + "budget ~\(gigabytes(availableForModels)) GB of \(gigabytes(physical)) GB. "
                + "Chat model stays loaded. Enable coexistence only on high-RAM Macs, or spawn a cloud specialist.",
            physicalMemoryBytes: physical,
            neededBytes: needed
        )
    }

    private static func gigabytes(_ bytes: UInt64) -> String {
        String(format: "%.0f", Double(bytes) / (1024.0 * 1024.0 * 1024.0))
    }
}
