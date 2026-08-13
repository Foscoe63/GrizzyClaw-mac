import GrizzyClawAgent
import SwiftUI

struct A2UICardStack: View {
    let json: String

    var body: some View {
        let nodes = A2UIDocument.parse(json)
        if nodes.isEmpty {
            ScrollView {
                Text(json)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(nodes) { node in
                        A2UINodeView(node: node)
                    }
                }
                .padding(4)
            }
        }
    }
}

struct A2UINodeView: View {
    let node: A2UINode

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title = node.title, !title.isEmpty {
                Text(title).font(.headline)
            }
            if let body = node.body, !body.isEmpty {
                Text(body).font(.subheadline).foregroundStyle(.secondary)
            }
            content
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder
    private var content: some View {
        switch node.kind {
        case .table:
            if !node.columns.isEmpty || !node.rows.isEmpty {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                    if !node.columns.isEmpty {
                        GridRow {
                            ForEach(Array(node.columns.enumerated()), id: \.offset) { _, col in
                                Text(col).font(.caption.weight(.semibold))
                            }
                        }
                        Divider()
                    }
                    ForEach(Array(node.rows.enumerated()), id: \.offset) { _, row in
                        GridRow {
                            ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                                Text(cell).font(.caption)
                            }
                        }
                    }
                }
            }
        case .list:
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(node.items.enumerated()), id: \.offset) { _, item in
                    Label(item, systemImage: "circle.fill")
                        .labelStyle(.titleAndIcon)
                        .font(.subheadline)
                }
            }
        case .metric:
            HStack(spacing: 16) {
                ForEach(Array(node.metrics.enumerated()), id: \.offset) { _, metric in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(metric.label).font(.caption).foregroundStyle(.secondary)
                        Text(metric.value).font(.title3.weight(.semibold))
                    }
                }
            }
        case .chart:
            A2UIBarChart(values: node.chartValues)
                .frame(height: 80)
        case .grid:
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 8)], spacing: 8) {
                ForEach(node.children) { child in
                    A2UINodeView(node: child)
                }
            }
        case .card, .text, .unknown:
            EmptyView()
        }
    }
}

private struct A2UIBarChart: View {
    let values: [Double]

    var body: some View {
        let maxValue = max(values.max() ?? 1, 1)
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(Array(values.enumerated()), id: \.offset) { _, value in
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.accentColor)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .overlay(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color.accentColor)
                            .frame(height: max(4, CGFloat(value / maxValue) * 80))
                    }
            }
        }
    }
}
