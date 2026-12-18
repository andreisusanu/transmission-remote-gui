import SwiftUI
import TransmissionKit
import TransmissionLocalization

/// The daemon's global settings (`session-get` / `session-set`), in a tabbed layout.
/// Every control applies the change on the server immediately (`updateSession`), then
/// reloads the fresh state — so external changes are visible right away too.
struct SettingsView: View {
    @Environment(AppModel.self) private var model

    @State private var selection = "general"

    var body: some View {
        TabView(selection: $selection) {
            // General (language) — always available.
            GeneralSettingsTab().tabItem { Label(loc("General"), systemImage: "gearshape") }.tag("general")

            // Server management — available without a connection (connecting starts here).
            ServersSettingsTab().tabItem { Label(loc("Servers"), systemImage: "server.rack") }.tag("servers")

            // The daemon's global settings — only with a live connection.
            if model.sessionInfo != nil {
                SpeedSettingsTab().tabItem { Label(loc("Speed"), systemImage: "speedometer") }.tag("speed")
                PeerSettingsTab().tabItem { Label(loc("Peers"), systemImage: "person.2") }.tag("peers")
                NetworkSettingsTab().tabItem { Label(loc("Network"), systemImage: "network") }.tag("network")
                QueueSettingsTab().tabItem { Label(loc("Queues"), systemImage: "list.number") }.tag("queue")
                DownloadSettingsTab().tabItem { Label(loc("Download"), systemImage: "arrow.down.circle") }.tag("download")
                SeedingSettingsTab().tabItem { Label(loc("Seeding"), systemImage: "arrow.up.circle") }.tag("seeding")
            }
        }
        // The Settings window's tab toolbar does not pick up tabs that appear later, so it is
        // rebuilt when the connection comes or goes (the selected tab is kept, when it exists).
        .id(model.sessionInfo != nil)
        .onChange(of: model.sessionInfo != nil) { _, connected in
            if !connected, !["general", "servers"].contains(selection) { selection = "servers" }
        }
    }
}

// MARK: - General (language)

/// Appearance and language pickers — both switch immediately — plus the
/// update check and the opt-in usage statistics.
private struct GeneralSettingsTab: View {
    @Environment(AppModel.self) private var model
    @Bindable private var l10n = Localization.shared
    @Bindable private var updates = UpdateChecker.shared
    @Bindable private var stats = UsageStats.shared

    var body: some View {
        @Bindable var model = model
        Form {
            Picker(loc("Appearance"), selection: $model.appearanceMode) {
                Text(loc("System")).tag(AppAppearanceMode.system)
                Text(loc("Light")).tag(AppAppearanceMode.light)
                Text(loc("Dark")).tag(AppAppearanceMode.dark)
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("settings.appearance")

            Picker(loc("Language"), selection: $l10n.language) {
                ForEach(AppLanguage.allCases) { lang in
                    Text(lang == .system ? loc("System") : lang.title).tag(lang)
                }
            }
            .pickerStyle(.inline)

            Section(loc("Menu Bar and Dock")) {
                Toggle(loc("Show menu bar icon"), isOn: $model.showMenuBarItem)
                    .accessibilityIdentifier("settings.showMenuBarItem")
                Toggle(loc("Show Dock icon"), isOn: $model.showDockIcon)
                    .disabled(!model.showMenuBarItem)
                    .accessibilityIdentifier("settings.showDockIcon")
                Text(loc("At least one of them stays visible, so the app is always reachable."))
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section(loc("Updates")) {
                HStack {
                    Toggle(loc("Check for updates automatically (daily)"), isOn: $updates.isEnabled)
                    Spacer()
                    Button(loc("Check Now")) { Task { await updates.check(manual: true) } }
                }
                Text(loc("Only asks GitHub for the latest release number."))
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section(loc("Privacy")) {
                Toggle(loc("Send anonymous usage statistics"), isOn: $stats.isEnabled)
                Text(loc("Once a day: app, macOS and Transmission version. No identifier, server address or torrent data."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Servers

/// Server list + management (add/edit/delete/connect). Moved here from the sidebar
/// to keep the main window clean; for the launch-time auto-connect see
/// `AppModel.autoConnectIfNeeded()`.
private struct ServersSettingsTab: View {
    @Environment(AppModel.self) private var model
    @State private var selection: ServerConfig.ID?
    @State private var sheet: ServerSheet?

    /// Target of the server-edit sheet — for `.sheet(item:)` (robust against state timing,
    /// unlike the `.sheet(isPresented:)` + separate state combination).
    private enum ServerSheet: Identifiable {
        case add
        case edit(ServerConfig)
        var id: String {
            switch self {
            case .add: return "add"
            case .edit(let s): return s.id.uuidString
            }
        }
        var server: ServerConfig? {
            if case .edit(let s) = self { return s }
            return nil
        }
    }

    private var selectedServer: ServerConfig? {
        guard let selection else { return nil }
        return model.servers.first { $0.id == selection }
    }

    var body: some View {
        VStack(spacing: 0) {
            if model.servers.isEmpty {
                ContentUnavailableView(
                    loc("No server"),
                    systemImage: "server.rack",
                    description: Text(loc("Add a Transmission server with the + button."))
                )
            } else {
                // Custom selection (not List(selection:), which is unreliable here on macOS):
                // single click on a row → select, double click → connect.
                List {
                    ForEach(model.servers) { server in
                        row(server)
                            .listRowBackground(selection == server.id ? Color.accentColor.opacity(0.18) : Color.clear)
                            .contentShape(Rectangle())
                            .onTapGesture(count: 2) { model.connect(to: server) }
                            .onTapGesture { selection = server.id }
                    }
                }
            }

            Divider()
            HStack(spacing: 8) {
                Button { sheet = .add } label: { Image(systemName: "plus") }
                    .help(loc("Add server"))

                Button {
                    if let s = selectedServer { model.deleteServer(s); selection = nil }
                } label: { Image(systemName: "minus") }
                    .disabled(selection == nil)
                    .help(loc("Delete selected server"))

                Spacer()

                Button(loc("Edit")) {
                    if let s = selectedServer { sheet = .edit(s) }
                }
                .disabled(selection == nil)
                .accessibilityIdentifier("servers.edit")

                Button(loc("Connect")) {
                    if let s = selectedServer { model.connect(to: s) }
                }
                .disabled(selection == nil)
            }
            .padding(8)
        }
        .sheet(item: $sheet) { target in
            ServerEditView(server: target.server).environment(model)
        }
    }

    @ViewBuilder
    private func row(_ server: ServerConfig) -> some View {
        let isCurrent = model.selectedServerID == server.id
        HStack(spacing: 10) {
            Image(systemName: isCurrent && model.isConnected ? "network" : "network.slash")
                .foregroundStyle(isCurrent && model.isConnected ? .green : .secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(server.name)
                    .accessibilityIdentifier("servers.name." + server.id.uuidString)
                Text(verbatim: "\(server.host):\(server.port)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if isCurrent {
                Text(model.isConnected ? loc("Connected") : loc("Selected"))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Shared elements

/// A single settings row: title + control on the right, with an explanatory description below.
private struct SettingRow<Control: View>: View {
    let title: String
    let description: String
    @ViewBuilder var control: () -> Control

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(loc(title))
                Spacer(minLength: 12)
                control()
            }
            Text(loc(description))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
    }
}

/// Produces Bindings between `SessionInfo` (get) and `SessionSetArgs` (set).
/// The setter optimistically updates the local state right away (`model.editSession`), then
/// sends it to the server in the background — so controls react to the click instantly.
@MainActor
private struct SessionBinder {
    let model: AppModel

    func bool(_ path: WritableKeyPath<SessionInfo, Bool?>, default def: Bool = false,
              apply: @escaping (inout SessionSetArgs, Bool) -> Void) -> Binding<Bool> {
        Binding(
            get: { model.sessionInfo?[keyPath: path] ?? def },
            set: { v in model.editSession(path, to: v) { apply(&$0, v) } }
        )
    }

    func int(_ path: WritableKeyPath<SessionInfo, Int?>, default def: Int = 0,
             apply: @escaping (inout SessionSetArgs, Int) -> Void) -> Binding<Int> {
        Binding(
            get: { model.sessionInfo?[keyPath: path] ?? def },
            set: { v in model.editSession(path, to: v) { apply(&$0, v) } }
        )
    }

    func double(_ path: WritableKeyPath<SessionInfo, Double?>, default def: Double = 0,
                apply: @escaping (inout SessionSetArgs, Double) -> Void) -> Binding<Double> {
        Binding(
            get: { model.sessionInfo?[keyPath: path] ?? def },
            set: { v in model.editSession(path, to: v) { apply(&$0, v) } }
        )
    }

}

/// Text setting bound to a `SessionInfo` field. Unlike the toggles and steppers, it does NOT
/// send on every keystroke (that would push half-typed paths like "/d" to the daemon): it
/// edits a local draft and commits on Return or when the field loses focus.
private struct SessionTextField: View {
    @Environment(AppModel.self) private var model
    let path: WritableKeyPath<SessionInfo, String?>
    let apply: (inout SessionSetArgs, String) -> Void

    @State private var draft = ""
    @FocusState private var focused: Bool

    private var stored: String { model.sessionInfo?[keyPath: path] ?? "" }

    var body: some View {
        TextField("", text: $draft)
            .focused($focused)
            .onSubmit(commit)
            .onAppear { draft = stored }
            // Follow server-side changes, but never overwrite what the user is typing.
            .onChange(of: stored) { _, new in if !focused { draft = new } }
            .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
            .onDisappear(perform: commit)   // tab switch / window close while editing
    }

    private func commit() {
        let value = draft
        guard value != stored else { return }
        model.editSession(path, to: value) { apply(&$0, value) }
    }
}

@MainActor
private func formStyled<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
    Form { content() }
        .formStyle(.grouped)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
}

// MARK: - Tabs

private struct SpeedSettingsTab: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let b = SessionBinder(model: model)
        return formStyled {
            Section(loc("Speed limits")) {
                SettingRow(title: "Download limit", description: "Maximum download speed. Unlimited when off.") {
                    HStack {
                        TextField("", value: b.int(\.speedLimitDown) { $0.speedLimitDown = $1 }, format: .number)
                            .frame(width: 70).multilineTextAlignment(.trailing).labelsHidden()
                            .disabled(!(model.sessionInfo?.speedLimitDownEnabled ?? false))
                        Text("kB/s").foregroundStyle(.secondary)
                        Toggle("", isOn: b.bool(\.speedLimitDownEnabled) { $0.speedLimitDownEnabled = $1 }).labelsHidden()
                    }
                }
                SettingRow(title: "Upload limit", description: "Maximum upload speed. Unlimited when off.") {
                    HStack {
                        TextField("", value: b.int(\.speedLimitUp) { $0.speedLimitUp = $1 }, format: .number)
                            .frame(width: 70).multilineTextAlignment(.trailing).labelsHidden()
                            .disabled(!(model.sessionInfo?.speedLimitUpEnabled ?? false))
                        Text("kB/s").foregroundStyle(.secondary)
                        Toggle("", isOn: b.bool(\.speedLimitUpEnabled) { $0.speedLimitUpEnabled = $1 }).labelsHidden()
                    }
                }
            }

            Section(loc("Alternative (\"turbo\") speed")) {
                SettingRow(title: "Turbo mode on", description: "The alternative speeds below apply instead of the normal limits.") {
                    Toggle("", isOn: b.bool(\.altSpeedEnabled) { $0.altSpeedEnabled = $1 }).labelsHidden()
                }
                SettingRow(title: "Alt. download", description: "Download speed in turbo mode.") {
                    HStack {
                        TextField("", value: b.int(\.altSpeedDown) { $0.altSpeedDown = $1 }, format: .number)
                            .frame(width: 70).multilineTextAlignment(.trailing).labelsHidden()
                        Text("kB/s").foregroundStyle(.secondary)
                    }
                }
                SettingRow(title: "Alt. upload", description: "Upload speed in turbo mode.") {
                    HStack {
                        TextField("", value: b.int(\.altSpeedUp) { $0.altSpeedUp = $1 }, format: .number)
                            .frame(width: 70).multilineTextAlignment(.trailing).labelsHidden()
                        Text("kB/s").foregroundStyle(.secondary)
                    }
                }
                SettingRow(title: "Scheduled turbo", description: "Automatically toggles turbo mode during the set time of day.") {
                    Toggle("", isOn: b.bool(\.altSpeedTimeEnabled) { $0.altSpeedTimeEnabled = $1 }).labelsHidden()
                }
                if model.sessionInfo?.altSpeedTimeEnabled ?? false {
                    SettingRow(title: "Start (time)", description: "Turbo mode start time (hour:minute).") {
                        TimeField(minutes: b.int(\.altSpeedTimeBegin) { $0.altSpeedTimeBegin = $1 })
                    }
                    SettingRow(title: "End", description: "Turbo mode end time (hour:minute).") {
                        TimeField(minutes: b.int(\.altSpeedTimeEnd) { $0.altSpeedTimeEnd = $1 })
                    }
                    SettingRow(title: "Days", description: "Which days the scheduled turbo applies on.") {
                        DaySelector(mask: b.int(\.altSpeedTimeDay, default: 127) { $0.altSpeedTimeDay = $1 })
                    }
                }
            }
        }
    }
}

private struct PeerSettingsTab: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let b = SessionBinder(model: model)
        return formStyled {
            Section(loc("Client limits")) {
                PeerUsageRow(used: model.totalConnectedPeers, limit: model.sessionInfo?.peerLimitGlobal ?? 0)
                SettingRow(title: "Max peers total", description: "This many clients (peers) may connect at once, across all torrents combined.") {
                    Stepper(value: b.int(\.peerLimitGlobal, default: 200) { $0.peerLimitGlobal = $1 }, in: 1...9999, step: 10) {
                        Text("\(model.sessionInfo?.peerLimitGlobal ?? 0)").monospacedDigit().frame(minWidth: 44, alignment: .trailing)
                    }
                }
                SettingRow(title: "Max peers per torrent", description: "This many clients may connect to a given torrent at once.") {
                    Stepper(value: b.int(\.peerLimitPerTorrent, default: 50) { $0.peerLimitPerTorrent = $1 }, in: 1...9999, step: 5) {
                        Text("\(model.sessionInfo?.peerLimitPerTorrent ?? 0)").monospacedDigit().frame(minWidth: 44, alignment: .trailing)
                    }
                }
            }

            Section(loc("Port")) {
                SettingRow(title: "Peer port", description: "The port listened on for incoming connections. Forward this on your router.") {
                    TextField("", value: b.int(\.peerPort, default: 51413) { $0.peerPort = $1 }, format: .number)
                        .frame(width: 80).multilineTextAlignment(.trailing).labelsHidden()
                        .disabled(model.sessionInfo?.peerPortRandomOnStart ?? false)
                }
                SettingRow(title: "Port test", description: "The daemon asks Transmission's port checker whether the peer port is reachable from the internet.") {
                    PortTestControl()
                }
                SettingRow(title: "Random port on start", description: "The daemon picks a random port on each start (instead of the fixed value above).") {
                    Toggle("", isOn: b.bool(\.peerPortRandomOnStart) { $0.peerPortRandomOnStart = $1 }).labelsHidden()
                }
                SettingRow(title: "Port forwarding (UPnP/NAT-PMP)", description: "Automatic port opening on the router. Better reachability if the router supports it.") {
                    Toggle("", isOn: b.bool(\.portForwardingEnabled) { $0.portForwardingEnabled = $1 }).labelsHidden()
                }
            }

            Section(loc("Encryption")) {
                SettingRow(title: "Peer encryption", description: "Required: encrypted only. Preferred: encrypt if possible. Tolerated: accepts unencrypted too.") {
                    Picker("", selection: Binding(
                        get: { model.sessionInfo?.encryptionValue ?? .preferred },
                        set: { v in model.editSession(\.encryption, to: v.rawValue) { $0.encryption = v.rawValue } }
                    )) {
                        ForEach(Encryption.allCases, id: \.self) { Text(loc($0.title)).tag($0) }
                    }
                    .labelsHidden().frame(width: 180)
                }
            }
        }
    }
}

private struct NetworkSettingsTab: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let b = SessionBinder(model: model)
        return formStyled {
            Section(loc("Peer discovery")) {
                SettingRow(title: "PEX (Peer Exchange)", description: "Exchange peers with already-connected clients. More available peers.") {
                    Toggle("", isOn: b.bool(\.pexEnabled) { $0.pexEnabled = $1 }).labelsHidden()
                }
                SettingRow(title: "DHT", description: "Distributed hash table: find peers even without a tracker.") {
                    Toggle("", isOn: b.bool(\.dhtEnabled) { $0.dhtEnabled = $1 }).labelsHidden()
                }
                SettingRow(title: "LPD (Local Peer Discovery)", description: "Discover peers on the local network (LAN).") {
                    Toggle("", isOn: b.bool(\.lpdEnabled) { $0.lpdEnabled = $1 }).labelsHidden()
                }
                SettingRow(title: "µTP", description: "Micro Transport Protocol: traffic shaping so it does not choke other connections.") {
                    Toggle("", isOn: b.bool(\.utpEnabled) { $0.utpEnabled = $1 }).labelsHidden()
                }
            }

            Section {
                SettingRow(title: "Blocklist enabled", description: "Block known malicious/unwanted IP ranges.") {
                    Toggle("", isOn: b.bool(\.blocklistEnabled) { $0.blocklistEnabled = $1 }).labelsHidden()
                }
                SettingRow(title: "Blocklist URL", description: "URL of the blocklist to download.") {
                    SessionTextField(path: \.blocklistUrl) { $0.blocklistUrl = $1 }
                        .frame(width: 200).labelsHidden()
                        .disabled(!(model.sessionInfo?.blocklistEnabled ?? false))
                }
            } header: {
                Text(loc("Blocklist"))
            } footer: {
                if let size = model.sessionInfo?.blocklistSize, size > 0 {
                    Text("\(size) " + loc("rules loaded")).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

private struct QueueSettingsTab: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let b = SessionBinder(model: model)
        return formStyled {
            Section(loc("Download queue")) {
                SettingRow(title: "Limit active downloads", description: "When on, only this many torrents download actively; the rest wait in the queue.") {
                    Toggle("", isOn: b.bool(\.downloadQueueEnabled) { $0.downloadQueueEnabled = $1 }).labelsHidden()
                }
                SettingRow(title: "Active downloads", description: "Maximum torrents active in the download queue at once.") {
                    Stepper(value: b.int(\.downloadQueueSize, default: 5) { $0.downloadQueueSize = $1 }, in: 1...100) {
                        Text("\(model.sessionInfo?.downloadQueueSize ?? 0)").monospacedDigit().frame(minWidth: 32, alignment: .trailing)
                    }
                    .disabled(!(model.sessionInfo?.downloadQueueEnabled ?? false))
                }
            }

            Section(loc("Seed queue")) {
                SettingRow(title: "Limit active seeds", description: "When on, only this many torrents seed actively.") {
                    Toggle("", isOn: b.bool(\.seedQueueEnabled) { $0.seedQueueEnabled = $1 }).labelsHidden()
                }
                SettingRow(title: "Active seeds", description: "Maximum torrents active in the seed queue at once.") {
                    Stepper(value: b.int(\.seedQueueSize, default: 5) { $0.seedQueueSize = $1 }, in: 1...100) {
                        Text("\(model.sessionInfo?.seedQueueSize ?? 0)").monospacedDigit().frame(minWidth: 32, alignment: .trailing)
                    }
                    .disabled(!(model.sessionInfo?.seedQueueEnabled ?? false))
                }
            }

            Section(loc("Stalled torrents")) {
                SettingRow(title: "Mark as stalled", description: "If a torrent has no traffic for the given time, it is treated as stalled (removed from the active queue).") {
                    Toggle("", isOn: b.bool(\.queueStalledEnabled) { $0.queueStalledEnabled = $1 }).labelsHidden()
                }
                SettingRow(title: "Inactivity", description: "Counts as stalled after this many minutes without traffic.") {
                    Stepper(value: b.int(\.queueStalledMinutes, default: 30) { $0.queueStalledMinutes = $1 }, in: 1...1440, step: 5) {
                        Text(String(model.sessionInfo?.queueStalledMinutes ?? 0) + " " + loc("min")).monospacedDigit().frame(minWidth: 60, alignment: .trailing)
                    }
                    .disabled(!(model.sessionInfo?.queueStalledEnabled ?? false))
                }
            }
        }
    }
}

private struct DownloadSettingsTab: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let b = SessionBinder(model: model)
        return formStyled {
            Section(loc("Folders")) {
                SettingRow(title: "Download folder", description: "The daemon saves finished (and in-progress) downloads here. Path on the daemon's machine.") {
                    SessionTextField(path: \.downloadDir) { $0.downloadDir = $1 }
                        .frame(width: 240).labelsHidden()
                }
                SettingRow(title: "Incomplete files in a separate folder", description: "In-progress downloads go to a separate temporary folder, then move over when finished.") {
                    Toggle("", isOn: b.bool(\.incompleteDirEnabled) { $0.incompleteDirEnabled = $1 }).labelsHidden()
                }
                SettingRow(title: "Incomplete folder", description: "Temporary location for in-progress downloads.") {
                    SessionTextField(path: \.incompleteDir) { $0.incompleteDir = $1 }
                        .frame(width: 240).labelsHidden()
                        .disabled(!(model.sessionInfo?.incompleteDirEnabled ?? false))
                }
            }

            Section(loc("New torrents")) {
                SettingRow(title: "Start immediately when added", description: "Added torrents start right away (they are not added paused).") {
                    Toggle("", isOn: b.bool(\.startAddedTorrents) { $0.startAddedTorrents = $1 }).labelsHidden()
                }
                SettingRow(title: "\".part\" suffix for incomplete files", description: "Not-yet-finished files get a .part extension until they download.") {
                    Toggle("", isOn: b.bool(\.renamePartialFiles) { $0.renamePartialFiles = $1 }).labelsHidden()
                }
            }
        }
    }
}

private struct SeedingSettingsTab: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let b = SessionBinder(model: model)
        return formStyled {
            Section(loc("Ratio limit")) {
                SettingRow(title: "Seed to ratio limit", description: "Automatically stops torrents when they reach the given upload/download ratio.") {
                    Toggle("", isOn: b.bool(\.seedRatioLimited) { $0.seedRatioLimited = $1 }).labelsHidden()
                }
                SettingRow(title: "Ratio", description: "Target upload ratio (e.g. 2.0 = uploads twice as much as downloaded).") {
                    TextField("", value: b.double(\.seedRatioLimit, default: 2) { $0.seedRatioLimit = $1 }, format: .number)
                        .frame(width: 70).multilineTextAlignment(.trailing).labelsHidden()
                        .disabled(!(model.sessionInfo?.seedRatioLimited ?? false))
                }
            }

            Section(loc("Idle seeding")) {
                SettingRow(title: "Stop after idle", description: "Automatically stops seeding if there is no activity for the given time.") {
                    Toggle("", isOn: b.bool(\.idleSeedingLimitEnabled) { $0.idleSeedingLimitEnabled = $1 }).labelsHidden()
                }
                SettingRow(title: "Idle time", description: "Seeding stops after this many minutes of inactivity.") {
                    Stepper(value: b.int(\.idleSeedingLimit, default: 30) { $0.idleSeedingLimit = $1 }, in: 1...1440, step: 5) {
                        Text(String(model.sessionInfo?.idleSeedingLimit ?? 0) + " " + loc("min")).monospacedDigit().frame(minWidth: 60, alignment: .trailing)
                    }
                    .disabled(!(model.sessionInfo?.idleSeedingLimitEnabled ?? false))
                }
            }
        }
    }
}

// MARK: - Peer usage indicator

/// Live indicator: how many clients are connected now relative to the global limit. The bar's
/// color goes green → orange → red as it approaches the limit; warns when full.
private struct PeerUsageRow: View {
    let used: Int
    let limit: Int

    private var fraction: Double { limit > 0 ? min(1, Double(used) / Double(limit)) : 0 }
    private var color: Color {
        switch fraction {
        case 0.9...: return .red
        case 0.7...: return .orange
        default: return .green
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(loc("Currently in use"))
                Spacer()
                Text("\(used) / \(limit)").monospacedDigit().foregroundStyle(color).bold()
            }
            ProgressView(value: fraction).tint(color)
            if limit > 0, used >= limit {
                Label(loc("You've reached the global peer limit — raise it below if you need more connections."),
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
            } else {
                Text(loc("Number of clients currently connected across all torrents, relative to the global limit."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Time (minutes since midnight) editor

/// Hour:minute editor for Transmission's "minutes since midnight" style fields.
private struct TimeField: View {
    @Binding var minutes: Int

    var body: some View {
        DatePicker("", selection: Binding(
            get: {
                let comps = DateComponents(hour: minutes / 60, minute: minutes % 60)
                return Calendar.current.date(from: comps) ?? Date(timeIntervalSince1970: 0)
            },
            set: { date in
                let c = Calendar.current.dateComponents([.hour, .minute], from: date)
                minutes = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            }
        ), displayedComponents: .hourAndMinute)
        .labelsHidden()
        .datePickerStyle(.stepperField)
    }
}

/// Day-of-week selector for the alt-speed schedule. Transmission uses a bitmask
/// (bit 0 = Sunday … bit 6 = Saturday); shown Monday-first with localized labels.
private struct DaySelector: View {
    @Binding var mask: Int

    private var symbols: [String] {
        let df = DateFormatter()
        df.locale = Localization.shared.locale
        return df.veryShortStandaloneWeekdaySymbols ?? ["S", "M", "T", "W", "T", "F", "S"]
    }
    private let order = [1, 2, 3, 4, 5, 6, 0]   // Mon…Sun → index into symbols

    var body: some View {
        HStack(spacing: 3) {
            let labels = symbols
            ForEach(order, id: \.self) { i in
                let bit = 1 << i
                let on = (mask & bit) != 0
                Button(labels.indices.contains(i) ? labels[i] : "?") {
                    if on { mask &= ~bit } else { mask |= bit }
                }
                .buttonStyle(.bordered)
                .tint(on ? .accentColor : .gray)
                .frame(minWidth: 26)
            }
        }
    }
}

/// "Test port" button with its last result (open / closed), next to the peer port.
private struct PortTestControl: View {
    @Environment(AppModel.self) private var model
    @State private var running = false
    @State private var result: Bool?

    var body: some View {
        HStack(spacing: 8) {
            if running {
                ProgressView().controlSize(.small)
            } else if let result {
                Label(result ? loc("Open (port)") : loc("Closed"),
                      systemImage: result ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .foregroundStyle(result ? .green : .red)
                    .accessibilityIdentifier("settings.portTest.result")
            }
            Button(loc("Test")) {
                running = true
                result = nil
                Task {
                    result = await model.testPeerPort()
                    running = false
                }
            }
            .disabled(running || !model.isConnected)
            .accessibilityIdentifier("settings.portTest")
        }
    }
}
