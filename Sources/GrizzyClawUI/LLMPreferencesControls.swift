import GrizzyClawCore
import SwiftUI

// MARK: - Workspace API key providers (comma-separated YAML ↔ checkboxes, parity with Python)

@MainActor
extension ConfigYamlDocument {
    fileprivate func workspaceProviderTokens() -> Set<String> {
        string("workspace_api_key_providers", default: "")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .reduce(into: Set<String>()) { $0.insert($1) }
    }

    fileprivate func setWorkspaceProviderTokens(_ tokens: Set<String>) {
        let sorted = tokens.filter { !$0.isEmpty }.sorted()
        set("workspace_api_key_providers", value: sorted.joined(separator: ","))
    }

    /// Toggle a single provider id in `workspace_api_key_providers`.
    func setWorkspaceProviderEnabled(id: String, enabled: Bool) {
        var s = workspaceProviderTokens()
        if enabled {
            s.insert(id)
        } else {
            s.remove(id)
        }
        setWorkspaceProviderTokens(s)
    }

    func isWorkspaceProviderEnabled(id: String) -> Bool {
        workspaceProviderTokens().contains(id)
    }

    /// Custom checkbox: on if list contains `custom` **or** the current custom display name (Python `LLMTab`).
    func isCustomWorkspaceProviderEnabled() -> Bool {
        let wap = workspaceProviderTokens()
        let name = string("custom_provider_name", default: "custom").trimmingCharacters(in: .whitespacesAndNewlines)
        let effective = name.isEmpty ? "custom" : name
        return wap.contains("custom") || wap.contains(effective)
    }

    func setCustomWorkspaceProviderEnabled(_ enabled: Bool) {
        var s = workspaceProviderTokens()
        let name = string("custom_provider_name", default: "custom").trimmingCharacters(in: .whitespacesAndNewlines)
        let effective = name.isEmpty ? "custom" : name
        s.remove("custom")
        s.remove(effective)
        if enabled {
            s.insert(effective)
        }
        setWorkspaceProviderTokens(s)
    }

    func disabledLlmProviderTokens() -> Set<String> {
        let fromList = Set(stringArray(LLMProviderAvailability.yamlKey).map(LLMProviderAvailability.canonicalize))
        if !fromList.isEmpty { return fromList }
        return LLMProviderAvailability.parseDisabled(optionalString(LLMProviderAvailability.yamlKey))
    }

    func isLlmProviderEnabled(id: String) -> Bool {
        LLMProviderAvailability.isEnabled(
            id,
            disabled: disabledLlmProviderTokens(),
            lmstudioV1LegacyEnabled: bool("lmstudio_v1_enabled", default: false),
            customProviderName: string("custom_provider_name", default: "custom")
        )
    }

    func setLlmProviderEnabled(id: String, enabled: Bool) {
        var disabled = disabledLlmProviderTokens()
        let canon = LLMProviderAvailability.canonicalize(id)
        let customName = LLMProviderAvailability.canonicalize(
            string("custom_provider_name", default: "custom")
        )
        let keys: [String] = {
            if canon == "custom" || canon == customName {
                return ["custom", customName].filter { !$0.isEmpty }
            }
            return [canon]
        }()
        if enabled {
            for k in keys { disabled.remove(k) }
        } else {
            for k in keys { disabled.insert(k) }
        }
        if canon == "lmstudio_v1" {
            set("lmstudio_v1_enabled", value: enabled)
        }
        set(LLMProviderAvailability.yamlKey, value: disabled.sorted())
    }

    func llmProviderEnabledBinding(id: String) -> Binding<Bool> {
        Binding(
            get: { self.isLlmProviderEnabled(id: id) },
            set: { self.setLlmProviderEnabled(id: id, enabled: $0) }
        )
    }
}

/// Collapsible LLM provider block: click the name to expand settings; switch hides it from the chat model picker.
struct LLMProviderSettingsGroup<Content: View>: View {
    @ObservedObject var doc: ConfigYamlDocument
    @Binding var expandedIds: Set<String>
    let id: String
    let title: String
    @ViewBuilder var content: () -> Content

    private var isExpanded: Bool { expandedIds.contains(id) }

    var body: some View {
        Section {
            HStack(alignment: .center, spacing: 10) {
                Button {
                    if isExpanded {
                        expandedIds.remove(id)
                    } else {
                        expandedIds.insert(id)
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 14, alignment: .center)
                        Text(title)
                            .font(.headline)
                            .foregroundStyle(.primary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Show or hide this provider’s settings")

                Spacer(minLength: 8)

                Toggle(
                    doc.isLlmProviderEnabled(id: id) ? "Enabled" : "Disabled",
                    isOn: doc.llmProviderEnabledBinding(id: id)
                )
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .help("When off, this provider does not appear in the chat model selector.")
            }

            if isExpanded {
                content()
            }
        }
    }
}

// MARK: - Model row: editable field + quick-pick menu + refresh (Qt editable `QComboBox` parity)

struct LLMModelField: View {
    @ObservedObject var doc: ConfigYamlDocument
    let modelKey: String
    let defaultModel: String
    let seeds: [String]
    /// `nil` → menu shows `seeds` + current model; non-`nil` → last refresh result (may be empty — parent shows alert).
    @Binding var fetched: [String]?
    @Binding var isRefreshing: Bool
    let refresh: () async -> [String]

    private var modelBinding: Binding<String> {
        doc.bindingString(modelKey, default: defaultModel)
    }

    private var menuOptions: [String] {
        let base: [String]
        if let fetched {
            base = fetched
        } else {
            base = seeds
        }
        let cur = modelBinding.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if cur.isEmpty { return base }
        if base.contains(cur) { return base }
        return [cur] + base
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            TextField("Model", text: modelBinding)
            Menu {
                ForEach(menuOptions, id: \.self) { opt in
                    Button(opt) {
                        doc.set(modelKey, value: opt)
                    }
                }
            } label: {
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            Button("↻") {
                Task {
                    await MainActor.run { isRefreshing = true }
                    let result = await refresh()
                    await MainActor.run {
                        isRefreshing = false
                        fetched = result
                    }
                }
            }
            .disabled(isRefreshing)
            .help("Refresh available models")
        }
    }
}
