import GrizzyClawAgent
import SwiftUI

/// Modal approval prompt before executing gated tools (e.g. mac-shell).
struct ToolApprovalSheet: View {
    let request: ToolApprovalRequest
    let onDecision: (ToolApprovalDecision) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Approve tool call?")
                .font(.headline)
            Text("\(request.server).\(request.tool)")
                .font(.subheadline.weight(.semibold))
            Text(request.summary)
                .font(.body)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            if request.risk == .high {
                Label("This action can modify your system.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.caption)
            }
            HStack {
                Button("Deny") {
                    onDecision(.deny(reason: "User denied in approval prompt."))
                }
                .keyboardShortcut(.escape)
                Spacer()
                Button("Always allow") {
                    onDecision(.alwaysAllow)
                }
                Button("Approve") {
                    onDecision(.approve)
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(minWidth: 420)
    }
}
