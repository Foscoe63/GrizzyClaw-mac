import Foundation

public enum AgentToolGatingMessages {
    public static let disabledInSession = "**⏸ Tool disabled in the Tools menu for this chat session.**"

    public static func disabledToolResult(canonMcp: String, canonTool: String) -> String {
        "[Tool result \(canonMcp).\(canonTool)]\n\(disabledInSession)"
    }
}
