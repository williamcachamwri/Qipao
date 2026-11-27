import Foundation

/// Structured errors surfaced by `QishuiHTTPClient` and domain services.
public enum QishuiAPIError: Error, LocalizedError, Equatable, Sendable {
    case invalidURL(String)
    case httpStatus(Int)
    case businessError(code: Int, message: String)
    case sessionExpired
    case verificationRequired(String)
    case emptyResponseBody
    case noPlayableStream
    case streamDownloadFailed(String)
    case decryptionFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let path):
            return "Invalid Qishui endpoint URL: \(path)"
        case .httpStatus(let status):
            return "Qishui server returned HTTP \(status)"
        case .businessError(let code, let message):
            return message.isEmpty ? "Qishui API error (\(code))" : "\(message) (\(code))"
        case .sessionExpired:
            return "Qishui session expired — please sign in again."
        case .verificationRequired:
            return "Security verification requested by Qishui."
        case .emptyResponseBody:
            return "Empty response received from Qishui server."
        case .noPlayableStream:
            return "No playable audio stream available for this track."
        case .streamDownloadFailed(let reason):
            return "Failed to fetch audio stream: \(reason)"
        case .decryptionFailed(let reason):
            return "Failed to decrypt CENC audio stream: \(reason)"
        }
    }
}
