import Foundation

/// Editorial use case category matching Osaurus.
public enum ModelUseCase: String, Codable, Sendable, CaseIterable {
    case general = "General"
    case vision = "Vision"
    case reasoning = "Reasoning"
    case coding = "Coding"
    case fast = "Fast"

    public var displayName: String { rawValue }

    public var iconName: String {
        switch self {
        case .general: return "text.bubble"
        case .vision: return "eye"
        case .reasoning: return "brain"
        case .coding: return "chevron.left.forwardslash.chevron.right"
        case .fast: return "bolt"
        }
    }
}

/// Hardware compatibility assessment for local MLX models on Apple Silicon.
public enum ModelCompatibility: String, Codable, Sendable, CaseIterable {
    case runsWell = "Runs well"
    case tight = "Memory may be tight"
    case notRecommended = "Not recommended"
    case unknown = "Unknown"

    public var displayName: String { rawValue }

    public var colorName: String {
        switch self {
        case .runsWell: return "green"
        case .tight: return "orange"
        case .notRecommended: return "red"
        case .unknown: return "gray"
        }
    }
}

/// Rich metadata for an MLX-compatible local model (curated catalog or on-device discovered).
public struct LocalMLXModel: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let description: String
    public let sizeBytes: Int64?
    public let parameterCount: String?
    public let quantization: String?
    public let modelType: String?
    public let contextWindow: Int?
    public let isDownloaded: Bool
    public let localDirectory: String?
    public let isVLM: Bool
    public let useCase: ModelUseCase
    public let compatibility: ModelCompatibility
    public let estimatedRAMGB: Double
    public let tags: [String]
    public let isTopPick: Bool
    public let releasedAt: Date?
    public let downloadCount: Int?

    public init(
        id: String,
        name: String,
        description: String,
        sizeBytes: Int64? = nil,
        parameterCount: String? = nil,
        quantization: String? = nil,
        modelType: String? = nil,
        contextWindow: Int? = nil,
        isDownloaded: Bool = false,
        localDirectory: String? = nil,
        isVLM: Bool = false,
        useCase: ModelUseCase = .general,
        compatibility: ModelCompatibility = .runsWell,
        estimatedRAMGB: Double = 4.0,
        tags: [String] = [],
        isTopPick: Bool = false,
        releasedAt: Date? = nil,
        downloadCount: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.sizeBytes = sizeBytes
        self.parameterCount = parameterCount
        self.quantization = quantization
        self.modelType = modelType
        self.contextWindow = contextWindow
        self.isDownloaded = isDownloaded
        self.localDirectory = localDirectory
        self.isVLM = isVLM
        self.useCase = useCase
        self.compatibility = compatibility
        self.estimatedRAMGB = estimatedRAMGB
        self.tags = tags
        self.isTopPick = isTopPick
        self.releasedAt = releasedAt
        self.downloadCount = downloadCount
    }

    /// Formatted download size (e.g. "4.2 GB").
    public var formattedSize: String {
        guard let sizeBytes, sizeBytes > 0 else {
            if estimatedRAMGB > 0 {
                return String(format: "~%.1f GB", estimatedRAMGB * 0.75)
            }
            return "Size unknown"
        }
        let gb = Double(sizeBytes) / (1024 * 1024 * 1024)
        if gb >= 1.0 {
            return String(format: "%.1f GB", gb)
        }
        let mb = Double(sizeBytes) / (1024 * 1024)
        return String(format: "%.0f MB", mb)
    }

    /// Formatted RAM requirement (e.g. "8.5 GB RAM").
    public var formattedRAM: String {
        String(format: "%.1f GB RAM", estimatedRAMGB)
    }

    /// Clean model family name (e.g. "Qwen", "Llama", "Gemma").
    public var familyName: String {
        let lower = id.lowercased()
        if lower.contains("ornith") { return "Ornith" }
        if lower.contains("qwen") { return "Qwen" }
        if lower.contains("gemma") { return "Gemma" }
        if lower.contains("llama") { return "Llama" }
        if lower.contains("deepseek") { return "DeepSeek" }
        if lower.contains("mistral") || lower.contains("ministral") || lower.contains("codestral") || lower.contains("pixtral") { return "Mistral" }
        if lower.contains("phi") { return "Phi" }
        if lower.contains("smollm") { return "SmolLM" }
        if lower.contains("starcoder") { return "StarCoder" }
        if lower.contains("minimax") { return "MiniMax" }
        return "Other"
    }
}

/// Catalog & discovery service for MLX models.
public enum LocalMLXModelCatalog {
    /// Physical RAM on this Mac in gigabytes.
    public static var physicalRAMGB: Double {
        Double(ProcessInfo.processInfo.physicalMemory) / (1024 * 1024 * 1024)
    }

    /// Safe GPU unified memory budget for model weights + activations (usually ~75-80% of RAM on Apple Silicon).
    public static var safeGPUMemoryBudgetGB: Double {
        physicalRAMGB * 0.75
    }

    /// Assesses compatibility of a model requiring `ramGB` against total system physical RAM.
    public static func assessCompatibility(requiredRAMGB: Double, totalRAMGB: Double = physicalRAMGB) -> ModelCompatibility {
        let budget = totalRAMGB * 0.75
        if requiredRAMGB <= budget {
            return .runsWell
        } else if requiredRAMGB <= (totalRAMGB * 0.95) {
            return .tight
        } else {
            return .notRecommended
        }
    }

    /// Curated presets of popular MLX models matching Osaurus and mlx-community catalog.
    public static let curatedModels: [LocalMLXModel] = [
        // Ornith 1.5
        LocalMLXModel(
            id: "mlx-community/Ornith-1.5-35B-A3B-8bit",
            name: "Ornith 1.5 35B (8-bit)",
            description: "High-precision 35B MoE (~3B active) hybrid reasoning model. Excellent coding, tool use, and complex analysis. 256K context.",
            sizeBytes: 37_580_963_840,
            parameterCount: "35B",
            quantization: "8-bit",
            modelType: "qwen3_5_moe",
            contextWindow: 262_144,
            useCase: .reasoning,
            compatibility: assessCompatibility(requiredRAMGB: 38.0),
            estimatedRAMGB: 38.0,
            tags: ["Recommended", "MoE", "Tool Use", "256K Context"],
            isTopPick: true
        ),
        LocalMLXModel(
            id: "mlx-community/Ornith-1.5-35B-A3B-4bit",
            name: "Ornith 1.5 35B (4-bit)",
            description: "Fast 35B MoE (~3B active) hybrid reasoning model. Low memory footprint with strong instruction following. 256K context.",
            sizeBytes: 19_800_000_000,
            parameterCount: "35B",
            quantization: "4-bit",
            modelType: "qwen3_5_moe",
            contextWindow: 262_144,
            useCase: .reasoning,
            compatibility: assessCompatibility(requiredRAMGB: 21.0),
            estimatedRAMGB: 21.0,
            tags: ["MoE", "Fast", "256K Context"],
            isTopPick: true
        ),

        // Qwen 3.6 / 2.5
        LocalMLXModel(
            id: "mlx-community/Qwen2.5-Coder-32B-Instruct-4bit",
            name: "Qwen 2.5 Coder 32B (4-bit)",
            description: "State-of-the-art open-source code generation, repository analysis, and refactoring model. 128K context.",
            sizeBytes: 18_500_000_000,
            parameterCount: "32B",
            quantization: "4-bit",
            modelType: "qwen2",
            contextWindow: 131_072,
            useCase: .coding,
            compatibility: assessCompatibility(requiredRAMGB: 20.0),
            estimatedRAMGB: 20.0,
            tags: ["Coding", "128K Context", "Top Coder"],
            isTopPick: true
        ),
        LocalMLXModel(
            id: "mlx-community/Qwen2.5-Coder-7B-Instruct-4bit",
            name: "Qwen 2.5 Coder 7B (4-bit)",
            description: "Lightweight and incredibly fast coding assistant. Fits on all Macs with 8 GB or 16 GB RAM. 128K context.",
            sizeBytes: 4_400_000_000,
            parameterCount: "7B",
            quantization: "4-bit",
            modelType: "qwen2",
            contextWindow: 131_072,
            useCase: .coding,
            compatibility: assessCompatibility(requiredRAMGB: 5.5),
            estimatedRAMGB: 5.5,
            tags: ["Coding", "Fast", "Low RAM"],
            isTopPick: true
        ),
        LocalMLXModel(
            id: "mlx-community/Qwen2.5-7B-Instruct-4bit",
            name: "Qwen 2.5 7B (4-bit)",
            description: "Versatile general-purpose model with exceptional multilingual knowledge and math reasoning. 128K context.",
            sizeBytes: 4_400_000_000,
            parameterCount: "7B",
            quantization: "4-bit",
            modelType: "qwen2",
            contextWindow: 131_072,
            useCase: .general,
            compatibility: assessCompatibility(requiredRAMGB: 5.5),
            estimatedRAMGB: 5.5,
            tags: ["General", "Fast", "Multilingual"],
            isTopPick: false
        ),
        LocalMLXModel(
            id: "mlx-community/Qwen2.5-14B-Instruct-4bit",
            name: "Qwen 2.5 14B (4-bit)",
            description: "Sweet-spot balance of intelligence, speed, and RAM usage for everyday agentic workflows. 128K context.",
            sizeBytes: 8_900_000_000,
            parameterCount: "14B",
            quantization: "4-bit",
            modelType: "qwen2",
            contextWindow: 131_072,
            useCase: .general,
            compatibility: assessCompatibility(requiredRAMGB: 10.5),
            estimatedRAMGB: 10.5,
            tags: ["General", "Balanced", "128K Context"],
            isTopPick: false
        ),

        // Gemma 4
        LocalMLXModel(
            id: "mlx-community/gemma-4-E4B-it-4bit",
            name: "Gemma 4 E4B (4-bit)",
            description: "Google's lightweight multimodal edge model with native vision and speech capabilities. 128K context.",
            sizeBytes: 3_200_000_000,
            parameterCount: "4B",
            quantization: "4-bit",
            modelType: "gemma4",
            contextWindow: 131_072,
            isVLM: true,
            useCase: .vision,
            compatibility: assessCompatibility(requiredRAMGB: 4.5),
            estimatedRAMGB: 4.5,
            tags: ["Vision", "Google", "Low RAM"],
            isTopPick: true
        ),
        LocalMLXModel(
            id: "mlx-community/gemma-4-12B-it-4bit",
            name: "Gemma 4 12B (4-bit)",
            description: "High-capability multimodal model from Google with vision processing and deep reasoning. 128K context.",
            sizeBytes: 7_800_000_000,
            parameterCount: "12B",
            quantization: "4-bit",
            modelType: "gemma4",
            contextWindow: 131_072,
            isVLM: true,
            useCase: .vision,
            compatibility: assessCompatibility(requiredRAMGB: 9.5),
            estimatedRAMGB: 9.5,
            tags: ["Vision", "Google", "128K Context"],
            isTopPick: false
        ),

        // Llama 3.3 & 3.2
        LocalMLXModel(
            id: "mlx-community/Llama-3.2-3B-Instruct-4bit",
            name: "Llama 3.2 3B (4-bit)",
            description: "Meta's ultra-compact edge model. Instant response times, ideal for local formatting, translation, and fast chats.",
            sizeBytes: 2_100_000_000,
            parameterCount: "3B",
            quantization: "4-bit",
            modelType: "llama",
            contextWindow: 131_072,
            useCase: .fast,
            compatibility: assessCompatibility(requiredRAMGB: 3.0),
            estimatedRAMGB: 3.0,
            tags: ["Meta", "Ultra Fast", "Low RAM"],
            isTopPick: true
        ),
        LocalMLXModel(
            id: "mlx-community/Llama-3.2-11B-Vision-Instruct-4bit",
            name: "Llama 3.2 11B Vision (4-bit)",
            description: "Meta's multimodal vision model for image understanding, chart reading, document analysis, and OCR. 128K context.",
            sizeBytes: 6_900_000_000,
            parameterCount: "11B",
            quantization: "4-bit",
            modelType: "mllama",
            contextWindow: 131_072,
            isVLM: true,
            useCase: .vision,
            compatibility: assessCompatibility(requiredRAMGB: 8.5),
            estimatedRAMGB: 8.5,
            tags: ["Vision", "Meta", "OCR"],
            isTopPick: false
        ),
        LocalMLXModel(
            id: "mlx-community/Llama-3.3-70B-Instruct-4bit",
            name: "Llama 3.3 70B (4-bit)",
            description: "Meta's flagship 70B model. State-of-the-art open intelligence matching frontier models across benchmarks. 128K context.",
            sizeBytes: 40_200_000_000,
            parameterCount: "70B",
            quantization: "4-bit",
            modelType: "llama",
            contextWindow: 131_072,
            useCase: .reasoning,
            compatibility: assessCompatibility(requiredRAMGB: 44.0),
            estimatedRAMGB: 44.0,
            tags: ["Flagship", "Meta", "High RAM"],
            isTopPick: false
        ),

        // DeepSeek R1 Distill
        LocalMLXModel(
            id: "mlx-community/DeepSeek-R1-Distill-Qwen-14B-4bit",
            name: "DeepSeek R1 Distill 14B (4-bit)",
            description: "Reasoning and chain-of-thought powerhouse distilled from DeepSeek-R1 into Qwen 14B architecture. 128K context.",
            sizeBytes: 8_900_000_000,
            parameterCount: "14B",
            quantization: "4-bit",
            modelType: "qwen2",
            contextWindow: 131_072,
            useCase: .reasoning,
            compatibility: assessCompatibility(requiredRAMGB: 10.5),
            estimatedRAMGB: 10.5,
            tags: ["Reasoning", "Chain of Thought"],
            isTopPick: true
        ),
        LocalMLXModel(
            id: "mlx-community/DeepSeek-R1-Distill-Qwen-7B-4bit",
            name: "DeepSeek R1 Distill 7B (4-bit)",
            description: "Compact DeepSeek-R1 reasoning model. Fast step-by-step thinking that runs smoothly on 8 GB / 16 GB Macs.",
            sizeBytes: 4_500_000_000,
            parameterCount: "7B",
            quantization: "4-bit",
            modelType: "qwen2",
            contextWindow: 131_072,
            useCase: .reasoning,
            compatibility: assessCompatibility(requiredRAMGB: 5.5),
            estimatedRAMGB: 5.5,
            tags: ["Reasoning", "Low RAM"],
            isTopPick: false
        ),

        // Mistral & Codestral
        LocalMLXModel(
            id: "mlx-community/Mistral-Small-24B-Instruct-2501-4bit",
            name: "Mistral Small 24B (4-bit)",
            description: "Mistral's powerful 24B dense model. Excellent reasoning, function calling, and structured JSON output. 32K context.",
            sizeBytes: 14_200_000_000,
            parameterCount: "24B",
            quantization: "4-bit",
            modelType: "mistral",
            contextWindow: 32_768,
            useCase: .general,
            compatibility: assessCompatibility(requiredRAMGB: 16.0),
            estimatedRAMGB: 16.0,
            tags: ["Mistral", "Tool Use", "Function Calling"],
            isTopPick: false
        ),
        LocalMLXModel(
            id: "mlx-community/Codestral-22B-v0.1-4bit",
            name: "Codestral 22B (4-bit)",
            description: "Mistral's dedicated code generation and fill-in-the-middle model supporting 80+ programming languages. 32K context.",
            sizeBytes: 13_100_000_000,
            parameterCount: "22B",
            quantization: "4-bit",
            modelType: "mistral",
            contextWindow: 32_768,
            useCase: .coding,
            compatibility: assessCompatibility(requiredRAMGB: 15.0),
            estimatedRAMGB: 15.0,
            tags: ["Coding", "Mistral", "FIM"],
            isTopPick: false
        ),

        // SmolLM2
        LocalMLXModel(
            id: "mlx-community/SmolLM2-1.7B-Instruct-4bit",
            name: "SmolLM2 1.7B (4-bit)",
            description: "Ultra-compact Hugging Face sub-2B model. Blazing fast inference with near-zero memory footprint. 8K context.",
            sizeBytes: 1_100_000_000,
            parameterCount: "1.7B",
            quantization: "4-bit",
            modelType: "llama",
            contextWindow: 8_192,
            useCase: .fast,
            compatibility: assessCompatibility(requiredRAMGB: 2.0),
            estimatedRAMGB: 2.0,
            tags: ["Ultra Fast", "Sub-2B", "Low RAM"],
            isTopPick: false
        ),
    ]

    /// Scans disk across all possible MLX model directories:
    /// 1. Configured custom directory / `~/.grizzyclaw/mlx_models`
    /// 2. Hugging Face standard cache `~/.cache/huggingface/hub`
    /// 3. LM Studio cache `~/Library/Application Support/LM Studio/models` and `~/.cache/lm-studio/models`
    public static func scanLocalModels(configuredDirectory: URL? = nil) -> [LocalMLXModel] {
        var directoriesToScan: [URL] = []

        if let custom = configuredDirectory {
            directoriesToScan.append(custom)
        } else if let configuredPath = UserConfigSnapshot.loadFromDisk()?.mlxModelsDirectory,
                  !configuredPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let expanded = (configuredPath as NSString).expandingTildeInPath
            directoriesToScan.append(URL(fileURLWithPath: expanded, isDirectory: true))
        }
        let defaultRoot = GrizzyClawPaths.mlxModelsDirectory
        if !directoriesToScan.contains(where: { $0.path == defaultRoot.path }) {
            directoriesToScan.append(defaultRoot)
        }

        let home = FileManager.default.homeDirectoryForCurrentUser
        let hfCache = home.appendingPathComponent(".cache/huggingface", isDirectory: true)
        if FileManager.default.fileExists(atPath: hfCache.path) {
            directoriesToScan.append(hfCache)
        }

        let lmStudioCache1 = home.appendingPathComponent(".cache/lm-studio/models", isDirectory: true)
        if FileManager.default.fileExists(atPath: lmStudioCache1.path) {
            directoriesToScan.append(lmStudioCache1)
        }
        let lmStudioCache2 = home.appendingPathComponent("Library/Application Support/LM Studio/models", isDirectory: true)
        if FileManager.default.fileExists(atPath: lmStudioCache2.path) {
            directoriesToScan.append(lmStudioCache2)
        }

        var results: [String: LocalMLXModel] = [:]

        for root in directoriesToScan {
            let repoIds = CachedMLXHubRepoIds.listRepoIds(downloadRoot: root)
            for repoId in repoIds {
                guard let localDir = CachedMLXHubRepoIds.localModelDirectory(downloadRoot: root, repoId: repoId) else {
                    continue
                }
                let model = buildModelFromDisk(repoId: repoId, localDirectory: localDir)
                results[repoId] = model
            }
        }

        // Merge with curated models metadata where available
        var allModels: [LocalMLXModel] = []
        for curated in curatedModels {
            if let installed = results[curated.id] {
                // Update curated entry with installed facts
                let merged = LocalMLXModel(
                    id: curated.id,
                    name: curated.name,
                    description: curated.description,
                    sizeBytes: installed.sizeBytes ?? curated.sizeBytes,
                    parameterCount: curated.parameterCount,
                    quantization: curated.quantization,
                    modelType: installed.modelType ?? curated.modelType,
                    contextWindow: curated.contextWindow,
                    isDownloaded: true,
                    localDirectory: installed.localDirectory,
                    isVLM: curated.isVLM,
                    useCase: curated.useCase,
                    compatibility: curated.compatibility,
                    estimatedRAMGB: curated.estimatedRAMGB,
                    tags: curated.tags,
                    isTopPick: curated.isTopPick,
                    releasedAt: curated.releasedAt,
                    downloadCount: curated.downloadCount
                )
                allModels.append(merged)
                results.removeValue(forKey: curated.id)
            } else {
                allModels.append(curated)
            }
        }

        // Append any uncurated local models found on disk
        for (_, remainingInstalled) in results {
            allModels.append(remainingInstalled)
        }

        return allModels
    }

    /// Builds a `LocalMLXModel` instance from on-disk directory files.
    private static func buildModelFromDisk(repoId: String, localDirectory: URL) -> LocalMLXModel {
        var sizeBytes: Int64 = 0
        if let enumerator = FileManager.default.enumerator(at: localDirectory, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]) {
            for case let fileURL as URL in enumerator {
                if let size = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]))?.fileSize {
                    sizeBytes += Int64(size)
                }
            }
        }

        var modelType = "mlx"
        var isVLM = false
        var contextWindow: Int? = 131_072

        let configURL = localDirectory.appendingPathComponent("config.json")
        if let data = try? Data(contentsOf: configURL),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let mt = json["model_type"] as? String {
                modelType = mt
                let lower = mt.lowercased()
                if lower.contains("vl") || lower.contains("vision") || lower.contains("pixtral") || lower.contains("mllama") || lower.contains("gemma4") {
                    isVLM = true
                }
            }
            if let maxPos = json["max_position_embeddings"] as? Int {
                contextWindow = maxPos
            } else if let maxSeq = json["max_seq_len"] as? Int {
                contextWindow = maxSeq
            }
        }

        let name = repoId.split(separator: "/").last.map(String.init) ?? repoId
        let params = extractParams(from: repoId)
        let quant = extractQuant(from: repoId)
        let ramEstimate = sizeBytes > 0 ? (Double(sizeBytes) / (1024 * 1024 * 1024)) * 1.15 : 6.0
        let compatibility = assessCompatibility(requiredRAMGB: ramEstimate)

        return LocalMLXModel(
            id: repoId,
            name: name,
            description: "Locally installed MLX model at \(localDirectory.lastPathComponent).",
            sizeBytes: sizeBytes > 0 ? sizeBytes : nil,
            parameterCount: params,
            quantization: quant,
            modelType: modelType,
            contextWindow: contextWindow,
            isDownloaded: true,
            localDirectory: localDirectory.path,
            isVLM: isVLM,
            useCase: isVLM ? .vision : .general,
            compatibility: compatibility,
            estimatedRAMGB: ramEstimate,
            tags: ["Installed", "Local MLX"],
            isTopPick: false
        )
    }

    private static func extractParams(from id: String) -> String? {
        let pattern = #"(?i)\b(\d+(?:\.\d+)?)\s*b\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(id.startIndex..., in: id)
        if let match = regex.firstMatch(in: id, range: range),
           let matchRange = Range(match.range, in: id) {
            return String(id[matchRange]).uppercased()
        }
        return nil
    }

    private static func extractQuant(from id: String) -> String? {
        let lower = id.lowercased()
        if lower.contains("8bit") || lower.contains("8-bit") { return "8-bit" }
        if lower.contains("4bit") || lower.contains("4-bit") { return "4-bit" }
        if lower.contains("2bit") || lower.contains("2-bit") { return "2-bit" }
        if lower.contains("3bit") || lower.contains("3-bit") { return "3-bit" }
        if lower.contains("6bit") || lower.contains("6-bit") { return "6-bit" }
        if lower.contains("mxfp8") { return "MXFP8" }
        if lower.contains("mxfp4") { return "MXFP4" }
        if lower.contains("bf16") { return "bf16" }
        if lower.contains("fp16") { return "fp16" }
        return nil
    }
}
