import Foundation

/// Resolves oMLX / vMLX (and similar) OpenAI-compat base URLs from workspace + global config.
///
/// Default workspaces ship with `http://localhost:8000/v1` in `workspaces.json`. Users often set a LAN URL
/// only in `~/.grizzyclaw/config.yaml`. Model refresh in Preferences uses global; chat used workspace-first
/// and kept hitting localhost. Treat the template default as "inherit global" when global differs.
public enum OpenAICompatBaseURLResolution {
    public static let defaultOmlxVmlxBase = "http://localhost:8000/v1"
    public static let defaultLmStudioOpenAICompatBase = "http://localhost:1234/v1"
    public static let defaultLmStudioV1Base = "http://localhost:1234"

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

        if wsNorm == defNorm, wsNorm != globNorm {
            return effectiveGlobal
        }
        return wsRaw
    }

    /// LM Studio OpenAI-compat (`lmstudio_url`, includes `/v1`).
    public static func resolveLmStudioOpenAICompat(workspace: String?, global: String) -> String {
        resolve(workspace: workspace, global: global, defaultBase: defaultLmStudioOpenAICompatBase)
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
