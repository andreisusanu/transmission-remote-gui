import SwiftUI
import TransmissionKit

/// Sheet for `torrent-set-location`: asks for the target directory and whether the
/// daemon should physically move the files.
///
/// The result goes through `onSubmit`, so it can be presented for any set of torrents; only the
/// destination controls (favorites, history, folder picker) read the model.
struct MoveTorrentView: View {
    let torrents: [Torrent]
    let onSubmit: (_ location: String, _ move: Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var location: String
    @State private var moveData = true
    @FocusState private var locationFocused: Bool

    init(torrents: [Torrent], onSubmit: @escaping (_ location: String, _ move: Bool) -> Void) {
        self.torrents = torrents
        self.onSubmit = onSubmit
        // Prefill only when EVERY target reports a directory and they all agree; a single
        // known directory among several torrents must not stand in for the others.
        let dirs = Set(torrents.compactMap(\.downloadDir))
        let allKnown = torrents.allSatisfy { $0.downloadDir != nil }
        _location = State(initialValue: allKnown && dirs.count == 1 ? (dirs.first ?? "") : "")
    }

    private var sanitized: String? { TorrentRowMenu.sanitizedLocation(location) }

    private var subtitle: String {
        torrents.count == 1
            ? torrents[0].displayName
            : "\(torrents.count) " + loc("selected torrents")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(loc("Move torrent")).font(.title2.bold())
            Text(subtitle)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(2)

            VStack(alignment: .leading, spacing: 6) {
                Text(loc("Target folder on the server (absolute path)")).font(.callout).foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    TextField("/mnt/data/…", text: $location)
                        .textFieldStyle(.roundedBorder)
                        .focused($locationFocused)
                        .accessibilityIdentifier("move.downloadDir")
                    DownloadDirControls(path: $location, idPrefix: "move")
                }
            }

            Toggle(loc("Move the files"), isOn: $moveData)
            Text(moveData
                 ? loc("The daemon moves the files to the new location.")
                 : loc("Only the recorded location changes — the files must already be there."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer()

            HStack {
                Spacer()
                Button(loc("Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("move.cancel")
                Button(loc("Move")) {
                    guard let sanitized else { return }
                    onSubmit(sanitized, moveData)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(sanitized == nil)
                .accessibilityIdentifier("move.submit")
            }
        }
        .padding(20)
        .frame(width: 520, height: 280)
        .onAppear { locationFocused = true }
    }
}
