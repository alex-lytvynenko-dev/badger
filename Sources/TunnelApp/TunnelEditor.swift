import SwiftUI
import TunnelCore

/// The form's own copy. Ports are text, so that a half-typed number is not a problem.
@MainActor
final class TunnelDraft: ObservableObject {
    struct Row: Identifiable {
        var forward: Forward
        var listenPort: String
        var targetPort: String
        var id: UUID { forward.id }

        init(_ f: Forward) {
            forward = f
            listenPort = f.listenPort == 0 ? "" : String(f.listenPort)
            targetPort = f.targetPort == 0 ? "" : String(f.targetPort)
        }
    }

    @Published var tunnel: Tunnel
    @Published var port: String
    @Published var rows: [Row]
    @Published var errors: [String] = []

    init(_ tunnel: Tunnel) {
        self.tunnel = tunnel
        port = tunnel.port.map(String.init) ?? ""
        rows = tunnel.forwards.map(Row.init)
    }

    /// The finished tunnel, or nil with `errors` filled in.
    func finished() -> Tunnel? {
        func number(_ text: String) -> Int { Int(text.trimmingCharacters(in: .whitespaces)) ?? -1 }
        var t = tunnel
        t.port = port.trimmingCharacters(in: .whitespaces).isEmpty ? nil : number(port)
        t.forwards = rows.map {
            var f = $0.forward
            f.listenPort = number($0.listenPort)
            f.targetPort = f.kind == .socks ? 0 : number($0.targetPort)
            return f
        }
        t = t.trimmed()
        errors = t.validationErrors
        if !t.identityFile.isEmpty,
           !FileManager.default.fileExists(atPath: (t.identityFile as NSString).expandingTildeInPath) {
            errors.append("The key file doesn't exist.")
        }
        return errors.isEmpty ? t : nil
    }
}

struct TunnelEditor: View {
    let isNew: Bool
    @ObservedObject var model: AppModel
    @ObservedObject var manager: TunnelManager
    @StateObject private var draft: TunnelDraft
    @Environment(\.dismiss) private var dismiss

    init(editing: AppModel.Editing, model: AppModel, manager: TunnelManager) {
        isNew = editing.isNew
        self.model = model
        self.manager = manager
        _draft = StateObject(wrappedValue: TunnelDraft(editing.tunnel))
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(isNew ? "New Tunnel" : "Tunnel Settings").font(.headline).padding(.top, 16)
            Form {
                Section("Remote computer") {
                    TextField("Name", text: $draft.tunnel.name, prompt: Text("Optional"))
                    TextField("Address", text: $draft.tunnel.host, prompt: Text("server.example.com or an SSH config alias"))
                    TextField("User", text: $draft.tunnel.user, prompt: Text("Default"))
                    TextField("SSH port", text: $draft.port, prompt: Text("22"))
                    HStack {
                        TextField("Key file", text: $draft.tunnel.identityFile, prompt: Text("Default keys"))
                        Button("Choose…", action: chooseKey)
                    }
                }
                Section {
                    Toggle(isOn: $draft.tunnel.autoReconnect) {
                        Text("Reconnect automatically")
                        Text("Restores the tunnel when the remote computer is back")
                    }
                }
                ForEach($draft.rows) { $row in
                    ForwardFields(row: $row, onRemove: draft.rows.count > 1 ? { draft.rows.removeAll { $0.id == row.id } } : nil)
                }
                Section {
                    Button("Add Another Forwarding") { draft.rows.append(.init(Forward())) }
                }
                if !draft.errors.isEmpty {
                    Section {
                        ForEach(draft.errors, id: \.self) {
                            Label($0, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if isNew {
                    Button("Connect Without Saving") { finish { manager.connect($0) } }
                    Button("Save") { finish { manager.save($0) } }
                    Button("Save and Connect") { finish { manager.save($0); manager.connect($0) } }
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button("Save") { finish { manager.update($0) } }.keyboardShortcut(.defaultAction)
                }
            }
            .padding()
        }
        .frame(width: 540, height: 620)
    }

    private func finish(_ action: (Tunnel) -> Void) {
        guard let tunnel = draft.finished() else { return }
        action(tunnel)
        dismiss()
    }

    private func chooseKey() {
        let panel = NSOpenPanel()
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh")
        panel.showsHiddenFiles = true
        panel.message = "Choose a private key"
        if panel.runModal() == .OK, let url = panel.url { draft.tunnel.identityFile = url.path }
    }
}

private struct ForwardFields: View {
    @Binding var row: TunnelDraft.Row
    let onRemove: (() -> Void)?

    var body: some View {
        Section {
            Picker("Forwarding", selection: $row.forward.kind) {
                Text("Local: reach a remote service from this Mac").tag(Forward.Kind.local)
                Text("Remote: share a service with the remote").tag(Forward.Kind.remote)
                Text("SOCKS proxy through the remote").tag(Forward.Kind.socks)
            }
            TextField(row.forward.kind == .remote ? "Port on the remote computer" : "Port on this Mac", text: $row.listenPort, prompt: Text("8080"))
            if row.forward.kind != .socks {
                TextField(row.forward.kind == .remote ? "Target, as seen from this Mac" : "Target, as seen from the remote",
                          text: $row.forward.targetHost, prompt: Text("localhost"))
                TextField("Target port", text: $row.targetPort, prompt: Text("80"))
            }
            TextField("Listen on address", text: $row.forward.bindAddress, prompt: Text("127.0.0.1"))
            if let onRemove { Button("Remove This Forwarding", role: .destructive, action: onRemove) }
        }
    }
}
