import SwiftUI
import AppKit
import TransmissionKit

/// Separate window with one torrent's details, opened by double-clicking it in the list.
/// Independent of the list selection; the data is refreshed together with the list.
struct TorrentDetailsWindow: View {
    /// In display order; the Tab key cycles through them.
    private enum Tab: CaseIterable { case info, peers, files }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let target: TorrentDetailsTarget
    @State private var tab = Tab.info

    init(target: TorrentDetailsTarget) { self.target = target }

    /// The list row fills in until the extended fields arrive.
    private var torrent: Torrent? {
        guard model.selectedServerID == target.serverID,
              let row = model.torrents.first(where: { $0.hashString == target.hash }) else { return nil }
        return model.windowDetails[target.hash] ?? row
    }

    var body: some View {
        Group {
            if let torrent {
                TabView(selection: $tab) {
                    TorrentInfoTab(torrent: torrent)
                        .tabItem { Label(loc("Infó"), systemImage: "info.circle") }
                        .tag(Tab.info)
                    PeersTab(peers: torrent.peers ?? [])
                        .tabItem { Label(loc("Peerek"), systemImage: "person.2") }
                        .tag(Tab.peers)
                    FilesTab(torrent: torrent)
                        .tabItem { Label(loc("Fájlok"), systemImage: "doc.on.doc") }
                        .tag(Tab.files)
                }
                .padding(12)
            } else {
                unavailable
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("details.unavailable")
            }
        }
        .background {
            // Escape closes the window, whatever has the focus (`onExitCommand` needs it here).
            Button("") { dismiss() }
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .accessibilityHidden(true)
        }
        .background(TabKeyObserver { backwards in cycleTab(backwards: backwards) })
        .navigationTitle(torrent?.displayName ?? loc("Részletek"))
        .dynamicTypeSize(DynamicTypeSize.forScale(model.uiScale))
        .task(id: target) { await model.openDetailsWindow(target) }
        .onDisappear { model.closeDetailsWindow(target) }
    }

    private func cycleTab(backwards: Bool) {
        let tabs = Tab.allCases
        guard let index = tabs.firstIndex(of: tab) else { return }
        tab = tabs[(index + (backwards ? tabs.count - 1 : 1)) % tabs.count]
    }

    @ViewBuilder
    private var unavailable: some View {
        if model.selectedServerID != target.serverID,
           let server = model.servers.first(where: { $0.id == target.serverID }) {
            Text(String(format: loc("Ez a torrent egy másik szerveren van: %@"), server.name))
        } else {
            switch model.connection {
            case .connecting: ProgressView(loc("Torrent betöltése…"))
            case .connected: Text(loc("A torrent már nem található a szerveren."))
            case .disconnected: Text(loc("Nincs kapcsolat"))
            case .failed(let message): Text(message)
            }
        }
    }
}

private struct TorrentInfoTab: View {
    let torrent: Torrent

    var body: some View {
        Form {
            Section(loc("Aktivitás")) {
                if torrent.hasError, let error = torrent.errorString, !error.isEmpty { row(loc("Hiba"), error) }
                row(loc("Megvan"), "\(Format.size(torrent.haveBytes)) / \(Format.size(torrent.sizeSortKey))")
                if (torrent.leftUntilDone ?? 0) > 0 { row(loc("Hátralévő"), remaining) }
                if let availability = torrent.availability { row(loc("Elérhetőség"), Format.percent(availability)) }
                row(loc("Letöltve"), Format.size(torrent.downloadedSortKey))
                row(loc("Feltöltve"), String(format: loc("%@ (arány: %@)"),
                                             Format.size(torrent.uploadedSortKey), ratio))
                if !torrent.isPaused {
                    row(loc("Sebesség"), "↓ \(Format.rateOrZero(torrent.downloadRate))   ↑ \(Format.rateOrZero(torrent.uploadRate))")
                }
                // These keep counting between two refreshes.
                if torrent.runningSeconds() != nil {   // outside: an empty TimelineView would leave a blank row
                    TimelineView(.periodic(from: .now, by: 10)) { context in
                        row(loc("Futási idő"), Format.eta(torrent.runningSeconds(now: context.date) ?? 0))
                    }
                }
                TimelineView(.periodic(from: .now, by: 10)) { context in
                    row(loc("Utolsó aktivitás"), lastActivity(now: context.date))
                }
            }

            Section(loc("Részletek")) {
                row(loc("Méret"), size)
                if let folder = torrent.downloadDir { row(loc("Mappa"), folder) }
                if let labels = torrent.labels, !labels.isEmpty { row(loc("Címkék"), torrent.labelsText) }
                if let date = torrent.addedDateValue { row(loc("Hozzáadva"), format(date)) }
                if let date = torrent.doneDateValue { row(loc("Befejezve"), format(date)) }
                if let origin { row(loc("Eredet"), origin) }
                if let isPrivate = torrent.isPrivate {
                    row(loc("Torrent típusa"), isPrivate ? loc("Privát torrent") : loc("Nyilvános torrent"))
                }
                if let comment = torrent.comment, !comment.isEmpty { row(loc("Megjegyzés"), comment) }
                if let hash = torrent.hashString {
                    copyable("Hash", hash, help: loc("Hash másolása"))
                }
                if let magnet = torrent.magnetLink, !magnet.isEmpty {
                    copyable(loc("Magnet link"), magnet, help: loc("Magnet link másolása"))
                }
            }
        }
        .formStyle(.grouped)
        .accessibilityIdentifier("details.info")
    }

    private func row(_ label: String, _ value: String) -> some View {
        InfoRow(label: label, value: value)
    }

    private func copyable(_ label: String, _ value: String, help: String) -> some View {
        InfoRow(label: label, value: value, copyHelp: help)
    }

    private var ratio: String { torrent.ratio == -1 ? "—" : Format.ratio(torrent.ratio) }

    private var remaining: String {
        let size = Format.size(torrent.remainingSortKey)
        guard let eta = torrent.eta, eta >= 0 else { return size }
        return "\(size) · \(Format.eta(eta))"
    }

    private var size: String {
        let total = Format.size(torrent.totalSize ?? torrent.sizeSortKey)
        guard let count = torrent.pieceCount, count > 0, let pieceSize = torrent.pieceSize else { return total }
        return String(format: loc("%@ (%d darab, egyenként %@)"), total, count, Format.size(pieceSize))
    }

    /// The program that made the torrent and when, as far as the torrent file tells.
    private var origin: String? {
        let creator = torrent.creator.flatMap { $0.isEmpty ? nil : $0 }
        let parts = [creator, torrent.createdDateValue.map(format)].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func format(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .shortened) }

    private func lastActivity(now: Date) -> String {
        guard let date = torrent.activityDateValue else { return "—" }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Localization.shared.locale
        formatter.dateTimeStyle = .named   // "now" instead of "in 0 seconds"
        return formatter.localizedString(for: min(date, now), relativeTo: now)
    }
}

/// One value of the Info tab. A view of its own, compared by value: the window refreshes every
/// few seconds, and redrawing an unchanged text would drop the user's selection in it.
private struct InfoRow: View, Equatable {
    let label: String
    let value: String
    /// Set for long one-line values: shortened on screen, with a button that copies all of it.
    var copyHelp: String?

    var body: some View {
        LabeledContent(label) {
            if let copyHelp {
                HStack(spacing: 6) {
                    Text(value).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(value, forType: .string)
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .buttonStyle(.borderless)
                    .help(copyHelp)
                    .accessibilityLabel(copyHelp)
                }
            } else {
                Text(value).textSelection(.enabled)
            }
        }
    }
}

/// Reports Tab (and Shift+Tab, as backwards) pressed in its window, before the focused list or
/// selected text can take the key for moving the focus. Open menus still get their own keys.
private struct TabKeyObserver: NSViewRepresentable {
    let onTab: (_ backwards: Bool) -> Void

    func makeNSView(context: Context) -> ProbeView { ProbeView() }

    func updateNSView(_ view: ProbeView, context: Context) { view.onTab = onTab }

    final class ProbeView: NSView {
        var onTab: ((Bool) -> Void)?
        private var monitor: Any?
        private static let tabKeyCode: UInt16 = 48

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, event.keyCode == Self.tabKeyCode, event.window === self.window else { return event }
                let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
                guard modifiers.isEmpty || modifiers == .shift else { return event }
                self.onTab?(modifiers == .shift)
                return nil
            }
        }
    }
}
