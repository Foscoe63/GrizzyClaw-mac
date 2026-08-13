import GrizzyClawCore
import SwiftUI

struct CrossWorkspaceMemoryView: View {
    @ObservedObject var workspaceStore: WorkspaceStore
    var userId: String
    var palette: (bg: Color, fg: Color, summaryBg: Color, border: Color, accent: Color)

    @State private var query = ""
    @State private var hits: [CrossWorkspaceMemoryHit] = []
    @State private var errorText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("Search all workspaces…", text: $query)
                    .textFieldStyle(.roundedBorder)
                Button("Search") { reload() }
                Button("Refresh") { reload() }
            }
            if !errorText.isEmpty {
                Text(errorText).font(.caption).foregroundStyle(.red)
            }
            Text("\(hits.count) memories across \(workspaceStore.index?.workspaces.count ?? 0) workspaces")
                .font(.caption)
                .foregroundStyle(palette.fg.opacity(0.7))
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(hits.enumerated()), id: \.element.id) { idx, hit in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(hit.workspaceName)
                                    .font(.caption)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(palette.accent.opacity(0.15))
                                    .clipShape(Capsule())
                                if let layer = hit.layer {
                                    Text(layer.displayName).font(.caption2).foregroundStyle(palette.fg.opacity(0.7))
                                }
                                Text(hit.item.category).font(.caption2).foregroundStyle(palette.fg.opacity(0.6))
                                Spacer()
                            }
                            Text(hit.item.content)
                                .font(.system(size: 13))
                                .foregroundStyle(palette.fg)
                                .lineLimit(4)
                        }
                        .padding(.vertical, 8)
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(idx.isMultiple(of: 2) ? palette.summaryBg : palette.bg)
                    }
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.border, lineWidth: 1))
        }
        .onAppear { reload() }
        .onChange(of: workspaceStore.index?.workspaces.count) { _, _ in reload() }
    }

    private func reload() {
        let workspaces = (workspaceStore.index?.workspaces ?? []).map {
            (id: $0.id, name: $0.name, dbURL: $0.memoryDatabaseURL())
        }
        do {
            hits = try CrossWorkspaceMemoryIndex.browse(
                workspaces: workspaces,
                userId: userId,
                query: query,
                limitPerWorkspace: 40
            )
            errorText = ""
        } catch {
            errorText = error.localizedDescription
            hits = []
        }
    }
}
