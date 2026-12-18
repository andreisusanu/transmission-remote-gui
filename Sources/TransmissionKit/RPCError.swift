import Foundation

public enum RPCError: Error, LocalizedError, Sendable {
    case invalidURL
    case transport(String)
    case http(Int)
    case unauthorized
    /// The daemon's `result` field was not `"success"`.
    case rpcFailure(String)
    case decoding(String)
    /// No valid session id was received even after the 409 handshake.
    case missingSessionID

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid server URL."
        case .transport(let message):
            return "Network error: \(message)"
        case .http(let code):
            return "HTTP error: \(code)"
        case .unauthorized:
            return "Wrong username or password."
        case .rpcFailure(let message):
            return "The daemon returned an error: \(message)"
        case .decoding(let message):
            return "Processing error: \(message)"
        case .missingSessionID:
            return "Could not obtain a session id from the daemon."
        }
    }
}
