import Foundation

/// System prompt suffix for automated scheduled task runs.
public enum ScheduledTaskPromptAugmentor {
    public static func suffix() -> String {
        """
        This message is from an automated scheduled task in GrizzyClaw. Execute the user's instructions directly without asking for confirmation. Complete the task using available tools when needed, then provide a concise summary of what was done.
        """
    }
}
