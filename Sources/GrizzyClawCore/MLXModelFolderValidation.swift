import Foundation

/// Result of checking whether a directory on disk is a loadable MLX model package.
public enum MLXModelFolderValidation: Sendable, Equatable {
    case ok(modelType: String)
    case missingConfig
    case unreadableConfig
    case gitLFSPointer
    case missingModelType
    case invalidJSON

    public var isLoadable: Bool {
        if case .ok = self { return true }
        return false
    }

    public var userMessage: String {
        switch self {
        case .ok:
            return "OK"
        case .missingConfig:
            return "Missing config.json — pick a full MLX model folder, not a directory of raw .mlx weight files."
        case .unreadableConfig:
            return "Cannot read config.json."
        case .gitLFSPointer:
            return "config.json is a Git LFS pointer (incomplete download). Use Preferences → MLX → Download, or run `huggingface-cli download` for this model."
        case .missingModelType:
            return "config.json is missing model_type — this folder is not a valid MLX model package."
        case .invalidJSON:
            return "config.json is not valid JSON."
        }
    }
}
