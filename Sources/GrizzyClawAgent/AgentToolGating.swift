import Foundation
import GrizzyClawCore

/// Tool enablement and discovery for shared agent turns (implemented by ``GuiChatPrefsStore`` in UI).
@MainActor
public protocol AgentToolGating: AnyObject {
    func isToolOn(server: String, tool: String) -> Bool
    func resolvedMcpToolPair(modelMcp: String, modelTool: String) -> (String, String)
    var lastDiscovery: MCPToolsDiscoveryResult? { get }
    func applyDiscovery(_ discovery: MCPToolsDiscoveryResult)
}

public struct AgentTurnOptions {
    public var maxToolRounds: Int
    public var extraSystemPromptSuffix: String?
    public var toolGating: AgentToolGating?

    public init(
        maxToolRounds: Int = 12,
        extraSystemPromptSuffix: String? = nil,
        toolGating: AgentToolGating? = nil
    ) {
        self.maxToolRounds = maxToolRounds
        self.extraSystemPromptSuffix = extraSystemPromptSuffix
        self.toolGating = toolGating
    }
}
