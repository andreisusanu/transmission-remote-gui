import AppKit
import SwiftUI
import UniformTypeIdentifiers
import TransmissionKit

struct ServerEditView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let server: ServerConfig?

    @State private var name = ""
    @State private var host = "127.0.0.1"
    @State private var port = "9091"
    @State private var path = "/transmission/rpc"
    @State private var useHTTPS = false
    @State private var username = ""
    @State private var password = ""
    @State private var refreshInterval = 3.0
    @State private var clientCertPath = ""
    @State private var clientCertPassword = ""
    @State private var showCertImporter = false
    @State private var pathMappings: [PathMappingDraft] = []
    @State private var watchFolderPath = ""
    @State private var watchFolderCheck: (path: String, readable: Bool)?
    @State private var saveTask: Task<Void, Never>?
    /// Segmented switch instead of a `TabView`: on macOS 26 the tab titles of this sheet were
    /// truncated to single letters even with room to spare.
    @State private var section = EditSection.connection

    private enum EditSection: Hashable { case connection, pathMappings, watchFolder }

    private var connectionForm: some View {
        Form {
            TextField(loc("Name"), text: $name)
                .accessibilityIdentifier("server.name")
            TextField(loc("Host"), text: $host)
            TextField("Port", text: $port)
            TextField(loc("RPC path"), text: $path)
            Toggle("HTTPS", isOn: $useHTTPS)
            if showsCleartextWarning {
                Label {
                    Text(loc("Unencrypted connection: the password crosses the network in plain text."))
                        .foregroundStyle(.secondary)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
                .font(.callout)
                .accessibilityIdentifier("cleartext-warning")
            }
            TextField(loc("Username (optional)"), text: $username)
            SecureField(loc("Password (optional)"), text: $password)
            HStack {
                Text(loc("Refresh"))
                Slider(value: $refreshInterval, in: 1...30, step: 1)
                Text("\(Int(refreshInterval)) \(loc("s"))").monospacedDigit().frame(width: 48)
            }
            Section(loc("Client certificate (mTLS, optional)")) {
                HStack {
                    TextField(loc(".p12 file path"), text: $clientCertPath)
                    Button(loc("Browse…")) { showCertImporter = true }
                }
                SecureField(loc("Certificate password"), text: $clientCertPassword)
            }
        }
        .formStyle(.grouped)
    }

    private var isEditing: Bool { server != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(isEditing ? loc("Edit server") : loc("New server"))
                .font(.title2.bold())
                .padding(.bottom, 12)

            Picker("", selection: $section) {
                Text(loc("Connect")).tag(EditSection.connection)
                Text(loc("Path Mappings")).tag(EditSection.pathMappings)
                Text(loc("Watch Folder")).tag(EditSection.watchFolder)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .frame(maxWidth: .infinity)
            .padding(.bottom, 8)
            .accessibilityIdentifier("server.sections")

            Group {
                switch section {
                case .connection: connectionForm
                case .pathMappings: PathMappingsView(rows: $pathMappings)
                case .watchFolder: watchFolderTab
                }
            }
            .frame(maxHeight: .infinity)
            .fileImporter(isPresented: $showCertImporter,
                          allowedContentTypes: [UTType(filenameExtension: "p12") ?? .data,
                                                UTType(filenameExtension: "pfx") ?? .data]) { result in
                if case .success(let url) = result { clientCertPath = url.path }
            }

            HStack {
                Spacer()
                Button(loc("Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(isEditing ? loc("Save") : loc("Add")) { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave || saveTask != nil)
                    .accessibilityIdentifier("server.save")
            }
            .padding(.top, 12)
        }
        .padding(20)
        .frame(width: 460, height: 560)
        .onAppear(perform: loadFields)
        .task(id: watchFolderPath) { [watchFolderPath] in
            await checkWatchFolder(path: watchFolderPath)
        }
        .onDisappear { saveTask?.cancel() }
    }

    private func loadFields() {
        guard let server else { return }
        name = server.name
        host = server.host
        port = String(server.port)
        path = server.path
        useHTTPS = server.useHTTPS
        username = server.username
        password = server.password
        refreshInterval = server.refreshInterval
        clientCertPath = server.clientCertPath ?? ""
        clientCertPassword = server.clientCertPassword ?? ""
        pathMappings = (server.pathMappings ?? []).map(PathMappingDraft.init)
        watchFolderPath = server.watchFolderPath ?? ""
    }

    private var watchFolderTab: some View {
        Form {
            Section {
                TextField(loc("Local folder"), text: $watchFolderPath,
                          prompt: Text(loc("No folder selected")))
                    .accessibilityIdentifier("watchFolder.path")
                HStack {
                    Button(loc("Browse…"), action: chooseWatchFolder)
                        .accessibilityIdentifier("watchFolder.choose")
                    Button(loc("Remove")) { watchFolderPath = "" }
                        .disabled(watchFolderPath.isEmpty)
                        .accessibilityIdentifier("watchFolder.clear")
                }
                if !watchFolderIsValid {
                    Text(loc("Enter a local path starting with /."))
                        .foregroundStyle(.red)
                } else if watchFolderInUse {
                    Text(loc("This folder is already watched for another server."))
                        .foregroundStyle(.red)
                } else if let problem = watchFolderProblem {
                    Label(watchFolderMessage(problem), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("watchFolder.status")
                }
            } footer: {
                Text(loc("While the app is running, .torrent files placed here are added to this server. The server uses its default download folder."))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
    }

    private func watchFolderMessage(_ problem: WatchFolderImporter.Problem) -> String {
        switch problem {
        case .cannotReadFolder:
            loc("Can’t read the watch folder. Check the path and the app’s file access in macOS.")
        case .cannotReadFile(let name):
            String(format: loc("Can’t read the file: %@"), name)
        case .cannotRenameFile(let name):
            String(format: loc("Can’t rename the file: %@"), name)
        case .fileTooLarge(let name):
            String(format: loc("The file exceeds the 10 MB limit: %@"), name)
        }
    }

    private func chooseWatchFolder() {
        let panel = NSOpenPanel()
        panel.title = loc("Watch Folder")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        if watchFolderPath.hasPrefix("/") { panel.directoryURL = WatchFolders.folderURL(for: watchFolderPath) }
        panel.begin { response in
            if response == .OK, let folder = panel.url {
                watchFolderPath = WatchFolders.folderURL(for: folder.path).path
            }
        }
    }

    private var watchFolderIsValid: Bool { watchFolderPath.isEmpty || watchFolderPath.hasPrefix("/") }

    private var watchFolderInUse: Bool {
        guard watchFolderPath.hasPrefix("/") else { return false }
        let folder = WatchFolders.folderURL(for: watchFolderPath)
        return model.servers.contains {
            guard $0.id != server?.id, let path = $0.watchFolderPath else { return false }
            return WatchFolders.sameFolder(folder, WatchFolders.folderURL(for: path))
        }
    }

    private var watchFolderNeedsCheck: Bool {
        watchFolderPath.hasPrefix("/") && watchFolderPath != server?.watchFolderPath
    }

    private var watchFolderProblem: WatchFolderImporter.Problem? {
        if watchFolderNeedsCheck {
            if let check = watchFolderCheck, check.path == watchFolderPath, !check.readable {
                return .cannotReadFolder
            }
            return nil
        }
        guard let server, watchFolderPath == server.watchFolderPath else { return nil }
        return model.watchFolders.problems[server.id]
    }

    private var showsCleartextWarning: Bool {
        ServerConfig(host: host, port: Int(port) ?? 9091, useHTTPS: useHTTPS,
                     username: username, password: password).sendsCredentialsInCleartext
    }

    private var mappingsAreValid: Bool {
        (try? PathMapping.validated(pathMappings.filter { !$0.isEmpty }.map(\.mapping))) != nil
    }

    private var canSave: Bool {
        guard !name.isEmpty, !host.isEmpty, mappingsAreValid, watchFolderIsValid, !watchFolderInUse else {
            return false
        }
        guard watchFolderNeedsCheck else { return true }
        return watchFolderCheck?.path == watchFolderPath && watchFolderCheck?.readable == true
    }

    private static func canReadFolder(at path: String) async -> Bool {
        await Task.detached(priority: .utility) {
            // Use the same filesystem operation as the watcher so macOS privacy denials
            // and unavailable mounts are checked as well as POSIX permissions.
            (try? FileManager.default.contentsOfDirectory(atPath: path)) != nil
        }.value
    }

    private func checkWatchFolder(path: String) async {
        guard path == watchFolderPath else { return }
        watchFolderCheck = nil
        guard watchFolderNeedsCheck else { return }

        // Wait briefly for typing to settle, then recheck while the editor is open so
        // granting access to the same path can enable Save without editing it again.
        try? await Task.sleep(for: .milliseconds(200))
        while !Task.isCancelled && path == watchFolderPath {
            let readable = await Self.canReadFolder(at: path)
            guard !Task.isCancelled, path == watchFolderPath else { return }
            if watchFolderCheck?.path != path || watchFolderCheck?.readable != readable {
                watchFolderCheck = (path, readable)
            }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    private func save() {
        guard canSave, saveTask == nil else { return }
        guard watchFolderNeedsCheck else {
            saveValidated()
            return
        }
        let path = watchFolderPath
        saveTask = Task {
            defer { saveTask = nil }
            let readable = await Self.canReadFolder(at: path)
            guard !Task.isCancelled, path == watchFolderPath else { return }
            watchFolderCheck = (path, readable)
            if readable { saveValidated() }
        }
    }

    private func saveValidated() {
        guard canSave,
              let mappings = try? PathMapping.validated(pathMappings.filter { !$0.isEmpty }.map(\.mapping)) else { return }
        let savedWatchFolder: String?
        if watchFolderPath == server?.watchFolderPath {
            savedWatchFolder = server?.watchFolderPath
        } else if watchFolderPath.isEmpty {
            savedWatchFolder = nil
        } else {
            savedWatchFolder = WatchFolders.folderURL(for: watchFolderPath).path
        }
        let config = ServerConfig(
            id: server?.id ?? UUID(),
            name: name,
            host: host,
            port: Int(port) ?? 9091,
            path: path.isEmpty ? "/transmission/rpc" : path,
            useHTTPS: useHTTPS,
            username: username,
            password: password,
            refreshInterval: refreshInterval,
            clientCertPath: clientCertPath.isEmpty ? nil : clientCertPath,
            clientCertPassword: clientCertPassword.isEmpty ? nil : clientCertPassword,
            pathMappings: mappings.isEmpty ? nil : mappings,
            watchFolderPath: savedWatchFolder
        )
        model.addOrUpdate(server: config)
        // Connect to a new server right away.
        if !isEditing {
            model.connect(to: config)
        } else if model.selectedServerID == config.id, model.isConnected {
            model.connect(to: config) // reconnect with the modified settings
        }
        dismiss()
    }
}
