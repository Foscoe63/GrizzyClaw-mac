import Foundation
import GrizzyClawCore

/// Lists Hugging Face repo ids found under the MLX download root (delegates to ``CachedMLXHubRepoIds`` in GrizzyClawCore).
public enum MLXHubInstalledModels {
    /// Returns sorted unique repo ids for model folders under ``downloadRoot`` (Swift `models/…` and/or Python `hub/` cache).
    public static func listRepoIds(downloadRoot: URL) -> [String] {
        CachedMLXHubRepoIds.listRepoIds(downloadRoot: downloadRoot)
    }
}

/// Prefetches MLX weights via the same path as chat (``MLXModelCache``); useful for explicit downloads from Preferences.
public enum MLXModelPrefetch {
    public static func prefetch(
        downloadBase: URL,
        modelId: String,
        revision: String,
        progressHandler: @Sendable @escaping (Progress) -> Void = { _ in }
    ) async throws {
        _ = try await MLXModelCache.shared.container(
            downloadBase: downloadBase,
            modelId: modelId,
            revision: revision,
            progressHandler: progressHandler
        )
    }
}
