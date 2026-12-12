import GrizzyClawAgent
import SwiftUI

struct A2UICardStack: View {
    let json: String
    var onAction: ((String) -> Void)? = nil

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
                        A2UINodeView(node: node, onAction: onAction)
                    }
                }
                .padding(4)
            }
        }
    }
}

struct A2UINodeView: View {
    let node: A2UINode
    var onAction: ((String) -> Void)? = nil
    @State private var fieldValues: [String: String] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title = node.title, !title.isEmpty {
                Text(title).font(.headline)
            }
            if let body = node.body, !body.isEmpty {
                Text(body).font(.subheadline).foregroundStyle(.secondary)
            }
            content
            if !node.actions.isEmpty || !node.fields.isEmpty {
                interactive
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
        .onAppear {
            if fieldValues.isEmpty {
                fieldValues = Dictionary(uniqueKeysWithValues: node.fields.map { ($0.name, $0.value) })
            }
        }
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
        case .grid, .canvas, .surface:
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 8)], spacing: 8) {
                ForEach(node.children) { child in
                    A2UINodeView(node: child, onAction: onAction)
                }
            }
        case .row:
            HStack(alignment: .top, spacing: 8) {
                ForEach(node.children) { child in
                    A2UINodeView(node: child, onAction: onAction)
                }
            }
        case .column:
            VStack(alignment: .leading, spacing: 8) {
                ForEach(node.children) { child in
                    A2UINodeView(node: child, onAction: onAction)
                }
            }
        case .tabs:
            TabView {
                ForEach(Array(node.children.enumerated()), id: \.element.id) { index, child in
                    A2UINodeView(node: child, onAction: onAction)
                        .tabItem { Text(child.title ?? "Tab \(index + 1)") }
                }
            }
            .frame(minHeight: 180)
        case .image:
            if let raw = node.imageURL, let url = URL(string: raw) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFit().frame(maxHeight: 180)
                    case .failure:
                        Text(raw).font(.caption).foregroundStyle(.secondary)
                    default:
                        ProgressView()
                    }
                }
            }
        case .card, .text, .unknown, .button, .form, .input, .checkbox, .slider, .choice, .datetime:
            EmptyView()
        }
    }

    @ViewBuilder
    private var interactive: some View {
        if !node.fields.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(node.fields, id: \.name) { field in
                    fieldControl(field)
                }
            }
        }
        if !node.actions.isEmpty {
            HStack {
                ForEach(node.actions, id: \.id) { action in
                    Button(action.label) {
                        onAction?(composedPrompt(for: action))
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
    }

    @ViewBuilder
    private func fieldControl(_ field: A2UIField) -> some View {
        switch field.fieldKind {
        case "checkbox", "toggle", "bool":
            Toggle(field.label, isOn: Binding(
                get: { ["1", "true", "yes", "on"].contains((fieldValues[field.name] ?? field.value).lowercased()) },
                set: { fieldValues[field.name] = $0 ? "true" : "false" }
            ))
        case "slider", "range":
            VStack(alignment: .leading, spacing: 4) {
                Text(field.label).font(.caption)
                Slider(
                    value: Binding(
                        get: { Double(fieldValues[field.name] ?? field.value) ?? field.min },
                        set: { fieldValues[field.name] = String($0) }
                    ),
                    in: field.min...max(field.max, field.min + 0.001)
                )
            }
        case "choice", "select", "picker":
            Picker(field.label, selection: binding(for: field.name)) {
                ForEach(field.choices.isEmpty ? [field.value] : field.choices, id: \.self) { choice in
                    Text(choice).tag(choice)
                }
            }
            .pickerStyle(.menu)
        case "datetime", "date":
            TextField(field.placeholder.isEmpty ? "YYYY-MM-DD" : field.placeholder, text: binding(for: field.name))
                .textFieldStyle(.roundedBorder)
        default:
            TextField(field.placeholder.isEmpty ? field.label : field.placeholder, text: binding(for: field.name))
                .textFieldStyle(.roundedBorder)
        }
    }

    private func binding(for name: String) -> Binding<String> {
        Binding(
            get: { fieldValues[name] ?? "" },
            set: { fieldValues[name] = $0 }
        )
    }

    private func composedPrompt(for action: A2UIAction) -> String {
        if node.fields.isEmpty { return action.prompt }
        let filled = node.fields.map { field in
            "\(field.label): \(fieldValues[field.name] ?? field.value)"
        }.joined(separator: "\n")
        return "\(action.prompt)\n\(filled)"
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
