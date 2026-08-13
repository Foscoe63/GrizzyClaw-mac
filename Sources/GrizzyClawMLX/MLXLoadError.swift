import Foundation
import GrizzyClawCore

enum MLXLoadError: LocalizedError {
    case invalidLocalModelFolder(path: String, validation: MLXModelFolderValidation)
    case localLoadFailed(path: String, underlying: Error)
    case localAndHubLoadFailed(path: String, hubId: String, localError: Error, hubError: Error)

    var errorDescription: String? {
        switch self {
        case .invalidLocalModelFolder(let path, let validation):
            return "MLX model at \(path): \(validation.userMessage)"
        case .localLoadFailed(let path, let underlying):
            return "MLX failed to load \(path): \(underlying.localizedDescription)"
        case .localAndHubLoadFailed(let path, let hubId, let localError, let hubError):
            return """
            MLX failed to load local files at \(path): \(localError.localizedDescription)
            Hub re-download for \(hubId) also failed: \(hubError.localizedDescription)
            """
        }
    }
}
