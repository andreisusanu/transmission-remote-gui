import TransmissionKit
import TransmissionLocalization

// Keep the existing UI API; language packs have no dependency on SwiftUI or the daemon.
typealias AppLanguage = TransmissionLocalization.AppLanguage
typealias Localization = TransmissionLocalization.Localization

/// Reading the observable language from a view tracks runtime language changes.
@MainActor
func loc(_ key: String) -> String { Localization.shared.text(key) }

@MainActor
func locPathMappingError(_ error: Error) -> String {
    guard let error = error as? PathMappingError else { return locError(error) }
    switch error {
    case .invalidMapping: return loc("Enter absolute remote and local folders; . and .. are not allowed.")
    case .duplicateRemotePath: return loc("Each remote folder can have only one mapping.")
    case .invalidRemotePath: return loc("The server returned an invalid file path.")
    case .noMapping: return loc("No matching path mapping. Configure it under Settings → Servers → Edit.")
    case .metadataUnavailable: return loc("The torrent's file list is not available yet.")
    case .contentChanged: return loc("The torrent changed or no longer exists. Try again.")
    case .unmountedVolume: return loc("The local volume is not mounted. Connect to the share in Finder.")
    case .notFound: return loc("The mapped file or folder does not exist.")
    case .notReadable: return loc("The mapped path is not readable. Check its permissions.")
    case .outsideMapping: return loc("The path points outside the mapped folder.")
    case .timedOut: return loc("The local share did not respond in time. Check the connection and try again.")
    }
}

/// Torrent statuses use a separate vocabulary from settings labels.
@MainActor
func locStatus(_ source: String) -> String { Localization.shared.status(source) }

/// Localized text for an error. `RPCError`'s own descriptions are English (the Kit has no
/// access to `loc`), so its cases are translated here; the daemon's / system's detail text
/// is appended as-is.
@MainActor
func locError(_ error: Error) -> String {
    if let tracker = error as? TrackerEditError {
        switch tracker {
        case .invalidURL: return loc("Enter a valid http, https or udp tracker URL.")
        case .torrentMissing: return loc("The torrent changed or no longer exists. Try again.")
        case .incompleteTrackers: return loc("The tracker list is unavailable. Refresh and try again.")
        }
    }
    guard let rpc = error as? RPCError else { return error.localizedDescription }
    switch rpc {
    case .invalidURL: return loc("Invalid server URL.")
    case .transport(let message): return loc("Network error:") + " " + message
    case .http(let code): return loc("HTTP error:") + " \(code)"
    case .unauthorized: return loc("Wrong username or password.")
    case .rpcFailure(let message): return loc("The daemon returned an error:") + " " + message
    case .decoding(let message): return loc("Could not process the response:") + " " + message
    case .missingSessionID: return loc("Could not obtain a session id from the daemon.")
    }
}
