import SwiftUI
import TunnelCore

struct MenuBarMenu: View {
    @ObservedObject var model: AppModel
    @ObservedObject var manager: TunnelManager
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(manager.activeCount == 0 ? manager.overall.text : "\(manager.upCount) of \(manager.activeCount) tunnels up")
        Button("Reconnect All") { manager.reconnectAll() }.disabled(manager.activeCount == 0)

        let recent = manager.recent.filter { !manager.isSaved($0.id) }
        if !manager.saved.isEmpty {
            Section("Saved") { ForEach(manager.saved) { item($0) } }
        }
        if !recent.isEmpty {
            Section("Recent") { ForEach(recent) { item($0) } }
        }

        Divider()
        if let version = model.newVersion { Link("Download \(AppModel.name) \(version)…", destination: Release.page) }
        Button("New Tunnel…") { openWindow(id: "main"); model.newTunnel() }
        Button("Show \(AppModel.name)") { openWindow(id: "main"); model.showWindow() }
        Toggle("Open at Login", isOn: Binding(get: { model.opensAtLogin }, set: { model.opensAtLogin = $0 }))
        SettingsLink { Text("Settings…") }
        Divider()
        Button("Quit \(AppModel.name)") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }

    private func item(_ tunnel: Tunnel) -> some View {
        let state = manager.state(tunnel.id)
        return Menu {
            Text(state.shortText)
            if state.isActive {
                Button("Reconnect Now") { manager.reconnect(tunnel.id) }
                Button("Disconnect") { manager.disconnect(tunnel.id) }
            } else {
                Button("Connect") { manager.connect(tunnel) }
            }
            Button("Settings…") {
                openWindow(id: "main")
                model.showWindow()
                model.edit(tunnel)
            }
        } label: {
            Image(systemName: state.symbol)
            Text(tunnel.displayName)
        }
    }
}

extension TunnelState {
    var symbol: String {
        switch self {
        case .off: "circle"
        case .connecting: "ellipsis.circle"
        case .up: "checkmark.circle.fill"
        case .waiting, .failed: "exclamationmark.circle"
        }
    }

    var color: Color {
        switch self {
        case .off: .secondary
        case .connecting: .orange
        case .up: .green
        case .waiting, .failed: .red
        }
    }

    var shortText: String {
        switch self {
        case .off: "Off"
        case .connecting: "Connecting…"
        case .up: "Up"
        case .waiting: "Down, trying again"
        case .failed: "Down"
        }
    }
}
