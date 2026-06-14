import Foundation
import GrizzyClawAgent

/// Shared runtime hooks for headless agent paths (scheduled, watchers, gateway).
@MainActor
public enum GrizzyClawAgentRuntime {
    public static weak var sharedToolGating: AgentToolGating?
}
