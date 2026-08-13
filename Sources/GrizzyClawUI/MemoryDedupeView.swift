import GrizzyClawCore
import SwiftUI

struct MemoryDedupeView: View {
    var dbURL: URL?
    var userId: String
    var palette: (bg: Color, fg: Color, summaryBg: Color, border: Color, accent: Color)
    var onChanged: () -> Void

    @State private var clusters: [MemoryDedupeCluster] = []
    @State private var info = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Near-duplicate hybrid memories")
                    .font(.headline)
                    .foregroundStyle(palette.fg)
                Spacer()
                Button("Scan") { scan() }
            }
            if !info.isEmpty {
                Text(info).font(.caption).foregroundStyle(palette.fg.opacity(0.7))
            }
            if clusters.isEmpty {
                Text("No near-duplicates found. Pin/add hybrid facts, then Scan.")
                    .font(.caption)
                    .foregroundStyle(palette.fg.opacity(0.6))
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(clusters) { cluster in
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Keep · \(Int(cluster.similarity * 100))% similar")
                                .font(.caption)
                                .foregroundStyle(palette.accent)
                            Text(cluster.keep.content)
                                .font(.system(size: 13))
                                .foregroundStyle(palette.fg)
                            ForEach(cluster.duplicates) { dup in
                                Text("Duplicate: \(dup.content)")
                                    .font(.caption)
                                    .foregroundStyle(palette.fg.opacity(0.7))
                            }
                            HStack {
                                Button("Merge") { merge(cluster) }
                                Button("Skip") {
                                    clusters.removeAll { $0.id == cluster.id }
                                }
                            }
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(palette.summaryBg)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
        }
        .onAppear { scan() }
    }

    private func scan() {
        guard let dbURL else {
            info = "Select a workspace first."
            clusters = []
            return
        }
        do {
            let facts = try HybridMemoryStore.listFacts(userId: userId, dbURL: dbURL, limit: 400)
            clusters = MemoryDedupe.clusters(from: facts)
            info = clusters.isEmpty ? "No duplicates above 82% similarity." : "\(clusters.count) cluster(s)."
        } catch {
            info = error.localizedDescription
            clusters = []
        }
    }

    private func merge(_ cluster: MemoryDedupeCluster) {
        guard let dbURL else { return }
        do {
            try MemoryDedupe.merge(cluster: cluster, dbURL: dbURL)
            clusters.removeAll { $0.id == cluster.id }
            onChanged()
            info = "Merged \(cluster.duplicates.count + 1) facts."
        } catch {
            info = error.localizedDescription
        }
    }
}
