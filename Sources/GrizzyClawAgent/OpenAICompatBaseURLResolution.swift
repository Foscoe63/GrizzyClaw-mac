import Foundation
import GrizzyClawCore

/// Resolves oMLX / vMLX (and similar) OpenAI-compat base URLs from workspace + global config.
///
/// Default workspaces ship with `http://localhost:8000/v1` in `workspaces.json`. Users often set a LAN URL
/// only in `~/.grizzyclaw/config.yaml`. Model refresh in Preferences uses global; chat used workspace-first
/// and kept hitting localhost. Treat the template default as "inherit global" when global differs.
///
/// Once a workspace has been saved with a non-default LAN URL (often copied from an earlier global), later
/// Preferences URL changes must propagate — otherwise chat/workspace refresh keep probing the stale host.
public enum OpenAICompatBaseURLResolution {
    public static let defaultOmlxVmlxBase = "http://localhost:8000/v1"
    public static let defaultLmStudioOpenAICompatBase = "http://localhost:1234/v1"
    public static let defaultLmStudioV1Base = "http://localhost:1234"
    public static let defaultOllamaBase = "http://localhost:11434"

    /// Workspace override when set; otherwise global. Template-default loopback in the workspace yields to a non-default global URL.
    public static func resolve(
        workspace: String?,
        global: String,
        defaultBase: String = defaultOmlxVmlxBase
    ) -> String {
        let globalTrimmed = global.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveGlobal = globalTrimmed.isEmpty ? defaultBase : globalTrimmed

        guard let wsRaw = workspace?.trimmingCharacters(in: .whitespacesAndNewlines), !wsRaw.isEmpty else {
            return effectiveGlobal
        }

        guard
            let wsNorm = ModelListFetch.normalizeLmStudioOpenAICompatBaseForModelsList(wsRaw),
            let defNorm = ModelListFetch.normalizeLmStudioOpenAICompatBaseForModelsList(defaultBase),
            let globNorm = ModelListFetch.normalizeLmStudioOpenAICompatBaseForModelsList(effectiveGlobal)
        else {
            return wsRaw
        }

        if (wsNorm == defNorm || wsNorm == defaultLmStudioOpenAICompatBase || wsNorm == defaultOmlxVmlxBase), wsNorm != globNorm {
            return effectiveGlobal
        }
        return wsRaw
    }

    /// LM Studio OpenAI-compat (`lmstudio_url`, includes `/v1`).
    public static func resolveLmStudioOpenAICompat(workspace: String?, global: String) -> String {
        resolve(workspace: workspace, global: global, defaultBase: defaultLmStudioOpenAICompatBase)
    }

    /// LM Studio OpenAI-compat with a user-configurable default base (e.g. `lmstudio_url_default`).
    /// Pass the user's configured default so workspaces inherit it instead of the built-in localhost.
    public static func resolveLmStudioOpenAICompat(
        workspace: String?,
        global: String,
        defaultBase: String
    ) -> String {
        resolve(workspace: workspace, global: global, defaultBase: defaultBase)
    }

    /// User-configurable fallback for LM Studio OpenAI-compat (`lmstudio_url_default` in `config.yaml`).
    /// Empty / whitespace → built-in `defaultLmStudioOpenAICompatBase`.
    public static func effectiveLmStudioOpenAICompatDefault(_ userDefault: String?) -> String {
        guard let raw = userDefault?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return defaultLmStudioOpenAICompatBase
        }
        return raw
    }

    /// LM Studio native v1 REST base (no `/v1` suffix). When v1 global is still the template default but OpenAI-compat global points at LAN, inherit that host.
    public static func resolveLmStudioV1Base(
        workspace: String?,
        global: String,
        globalOpenAICompat: String? = nil
    ) -> String {
        let globalTrimmed = global.trimmingCharacters(in: .whitespacesAndNewlines)
        var effectiveGlobal = globalTrimmed.isEmpty ? defaultLmStudioV1Base : globalTrimmed

        if let openAI = globalOpenAICompat?.trimmingCharacters(in: .whitespacesAndNewlines), !openAI.isEmpty,
           let v1Norm = normalizedOpenAICompatBase(effectiveGlobal),
           let defV1Norm = normalizedOpenAICompatBase(defaultLmStudioV1Base),
           let openAINorm = normalizedOpenAICompatBase(openAI),
           v1Norm == defV1Norm, openAINorm != defV1Norm
        {
            effectiveGlobal = stripOpenAICompatV1Suffix(openAI)
        }

        return resolve(workspace: workspace, global: effectiveGlobal, defaultBase: defaultLmStudioV1Base)
    }

    /// True when the workspace URL should follow global (empty, template default, or equal to `comparedTo`).
    public static func isInheritableWorkspaceURL(
        workspace: String?,
        comparedTo: String,
        defaultBase: String
    ) -> Bool {
        let ws = workspace?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if ws.isEmpty { return true }
        guard
            let wsNorm = ModelListFetch.normalizeLmStudioOpenAICompatBaseForModelsList(ws),
            let defNorm = ModelListFetch.normalizeLmStudioOpenAICompatBaseForModelsList(defaultBase)
        else {
            return false
        }
        if wsNorm == defNorm { return true }
        let compared = comparedTo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !compared.isEmpty,
              let cmpNorm = ModelListFetch.normalizeLmStudioOpenAICompatBaseForModelsList(compared)
        else {
            return false
        }
        return wsNorm == cmpNorm
    }

    /// One URL key change to push into workspaces that were inheriting the previous global/template value.
    public struct ProviderURLChange: Sendable {
        public let configKey: String
        public let previous: String
        public let current: String
        public let defaultBase: String

        public init(configKey: String, previous: String, current: String, defaultBase: String) {
            self.configKey = configKey
            self.previous = previous
            self.current = current
            self.defaultBase = defaultBase
        }
    }

    /// Clears inheritable provider URL keys from `workspaces.json` so they pick up the new global on resolve.
    /// Returns the number of workspace config keys removed.
    @discardableResult
    public static func propagateGlobalProviderURLChanges(
        _ changes: [ProviderURLChange],
        workspacesURL: URL = GrizzyClawPaths.workspacesJSON
    ) throws -> Int {
        let meaningful = changes.filter {
            normalizeForCompare($0.previous) != normalizeForCompare($0.current)
        }
        guard !meaningful.isEmpty else { return 0 }
        guard FileManager.default.fileExists(atPath: workspacesURL.path) else { return 0 }

        var file = try WorkspaceIndexLoader.loadFile(from: workspacesURL)
        var removed = 0
        for i in file.workspaces.indices {
            guard case .object(var dict) = file.workspaces[i].config else { continue }
            var changed = false
            for change in meaningful {
                let wsVal = dict[change.configKey].flatMap { v -> String? in
                    if case .string(let s) = v { return s }
                    return nil
                }
                guard isInheritableWorkspaceURL(
                    workspace: wsVal,
                    comparedTo: change.previous,
                    defaultBase: change.defaultBase
                ) else { continue }
                if dict.removeValue(forKey: change.configKey) != nil {
                    removed += 1
                    changed = true
                }
            }
            if changed {
                let old = file.workspaces[i]
                file.workspaces[i] = old.updatingEditor(
                    name: old.name,
                    description: old.description,
                    icon: old.icon ?? "🤖",
                    color: old.color ?? "#007AFF",
                    order: old.order ?? i,
                    avatarPath: old.avatarPath,
                    config: .object(dict)
                )
            }
        }
        if removed > 0 {
            try WorkspaceIndexLoader.save(file, to: workspacesURL)
        }
        return removed
    }

    /// Clears all stored workspace overrides for the given provider URL keys so Preferences wins.
    @discardableResult
    public static func forceClearWorkspaceProviderURLsDifferingFromGlobal(
        _ keys: [(configKey: String, global: String, defaultBase: String)],
        workspacesURL: URL = GrizzyClawPaths.workspacesJSON
    ) throws -> Int {
        guard FileManager.default.fileExists(atPath: workspacesURL.path) else { return 0 }
        var file = try WorkspaceIndexLoader.loadFile(from: workspacesURL)
        var removed = 0
        for i in file.workspaces.indices {
            guard case .object(var dict) = file.workspaces[i].config else { continue }
            var changed = false
            for entry in keys {
                if dict.removeValue(forKey: entry.configKey) != nil {
                    removed += 1
                    changed = true
                }
            }
            if changed {
                let old = file.workspaces[i]
                file.workspaces[i] = old.updatingEditor(
                    name: old.name,
                    description: old.description,
                    icon: old.icon ?? "🤖",
                    color: old.color ?? "#007AFF",
                    order: old.order ?? i,
                    avatarPath: old.avatarPath,
                    config: .object(dict)
                )
            }
        }
        if removed > 0 {
            try WorkspaceIndexLoader.save(file, to: workspacesURL)
        }
        return removed
    }

    /// Case/slash-insensitive compare for provider base URLs.
    public static func normalizedEquals(_ a: String, _ b: String) -> Bool {
        normalizeForCompare(a) == normalizeForCompare(b)
    }

    private static func normalizeForCompare(_ raw: String) -> String {
        ModelListFetch.normalizeLmStudioOpenAICompatBaseForModelsList(
            raw.trimmingCharacters(in: .whitespacesAndNewlines)
        ) ?? raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func normalizedOpenAICompatBase(_ raw: String) -> String? {
        ModelListFetch.normalizeLmStudioOpenAICompatBaseForModelsList(raw)
    }

    private static func stripOpenAICompatV1Suffix(_ raw: String) -> String {
        guard let norm = normalizedOpenAICompatBase(raw) else { return raw }
        if norm.lowercased().hasSuffix("/v1") {
            return String(norm.dropLast(3))
        }
        return norm
    }
}
