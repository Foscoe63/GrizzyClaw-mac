import Foundation
import GrizzyClawCore
import HuggingFace
import MLXHuggingFace
import MLXLLM
import MLXLMCommon
import Tokenizers

/// Builds Hugging Face Hub download clients pointed at GrizzyClaw's MLX download root.
enum MLXHubBridge {
    /// Python-compatible hub cache under ``downloadBase``/hub (shared with ``CachedMLXHubRepoIds``).
    static func hubClient(downloadBase: URL) -> HubClient {
        let cacheRoot = downloadBase.appendingPathComponent("hub", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheRoot, withIntermediateDirectories: true)
        return HubClient(cache: HubCache(cacheDirectory: cacheRoot))
    }

    static func downloader(downloadBase: URL) -> any Downloader {
        #hubDownloader(hubClient(downloadBase: downloadBase))
    }

    static func tokenizerLoader() -> any TokenizerLoader {
        #huggingFaceTokenizerLoader()
    }
}

/// Caches loaded ``ModelContainer`` instances by Hugging Face id + revision (weights are large; reload is expensive).
actor MLXModelCache {
    static let shared = MLXModelCache()

    private var containers: [String: ModelContainer] = [:]

    private func cacheKey(modelId: String, revision: String) -> String {
        "\(modelId)@\(revision)"
    }

    func container(
        downloadBase: URL,
        modelId: String,
        revision: String,
        progressHandler: @Sendable @escaping (Progress) -> Void
    ) async throws -> ModelContainer {
        let key = cacheKey(modelId: modelId, revision: revision)
        if let existing = containers[key] {
            return existing
        }

        let tokenizerLoader = MLXHubBridge.tokenizerLoader()
        let loaded: ModelContainer
        if let localDir = CachedMLXHubRepoIds.localModelDirectory(
            downloadRoot: downloadBase,
            repoId: modelId,
            revision: revision
        ) {
            let validation = CachedMLXHubRepoIds.validateModelFolder(directory: localDir)
            if validation.isLoadable {
                do {
                    loaded = try await LLMModelFactory.shared.loadContainer(
                        from: localDir,
                        using: tokenizerLoader
                    )
                } catch {
                    loaded = try await loadViaHubAfterLocalFailure(
                        error: error,
                        downloadBase: downloadBase,
                        modelId: modelId,
                        revision: revision,
                        localDirectory: localDir,
                        tokenizerLoader: tokenizerLoader,
                        progressHandler: progressHandler
                    )
                }
            } else if let hubId = CachedMLXHubRepoIds.hubRepoIdForDownload(
                repoId: modelId,
                localDirectory: localDir
            ) {
                let downloader = MLXHubBridge.downloader(downloadBase: downloadBase)
                loaded = try await LLMModelFactory.shared.loadContainer(
                    from: downloader,
                    using: tokenizerLoader,
                    configuration: ModelConfiguration(id: hubId, revision: revision),
                    progressHandler: progressHandler
                )
            } else {
                throw MLXLoadError.invalidLocalModelFolder(
                    path: localDir.path,
                    validation: validation
                )
            }
        } else {
            let downloader = MLXHubBridge.downloader(downloadBase: downloadBase)
            loaded = try await LLMModelFactory.shared.loadContainer(
                from: downloader,
                using: tokenizerLoader,
                configuration: ModelConfiguration(id: modelId, revision: revision),
                progressHandler: progressHandler
            )
        }
        containers[key] = loaded
        return loaded
    }

    private func loadViaHubAfterLocalFailure(
        error: Error,
        downloadBase: URL,
        modelId: String,
        revision: String,
        localDirectory: URL,
        tokenizerLoader: any TokenizerLoader,
        progressHandler: @Sendable @escaping (Progress) -> Void
    ) async throws -> ModelContainer {
        guard let hubId = CachedMLXHubRepoIds.hubRepoIdForDownload(
            repoId: modelId,
            localDirectory: localDirectory
        ) else {
            throw MLXLoadError.localLoadFailed(
                path: localDirectory.path,
                underlying: error
            )
        }
        let downloader = MLXHubBridge.downloader(downloadBase: downloadBase)
        do {
            return try await LLMModelFactory.shared.loadContainer(
                from: downloader,
                using: tokenizerLoader,
                configuration: ModelConfiguration(id: hubId, revision: revision),
                progressHandler: progressHandler
            )
        } catch let hubError {
            throw MLXLoadError.localAndHubLoadFailed(
                path: localDirectory.path,
                hubId: hubId,
                localError: error,
                hubError: hubError
            )
        }
    }

    /// Drops cached containers (e.g. after a failed generation). Next request reloads from disk / hub.
    func clear() {
        containers.removeAll()
    }
}
