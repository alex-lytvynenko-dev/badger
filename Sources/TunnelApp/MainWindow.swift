import ServiceManagement
import SwiftUI
import TunnelCore

struct MainWindow: View {
    @ObservedObject var model: AppModel
    @ObservedObject var manager: TunnelManager
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        List {
            if let error = manager.storageError {
                Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
            }
            Section("Saved") {
                if manager.saved.isEmpty { hint("Tunnels you save appear here.") }
                ForEach(manager.saved) { TunnelRow(tunnel: $0, inRecent: false, model: model, manager: manager) }
            }
            Section("Recent") {
                if manager.recent.isEmpty { hint("Tunnels you connect appear here, saved or not.") }
                ForEach(manager.recent) { TunnelRow(tunnel: $0, inRecent: true, model: model, manager: manager) }
            }
        }
        .frame(minWidth: 480, minHeight: 320)
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                header
                if let version = model.newVersion { newVersionNotice(version) }
            }
        }
        .toolbar {
            Button { manager.reconnectAll() } label: { Label("Reconnect All", systemImage: "arrow.clockwise") }
                .help("Reconnect all open tunnels now")
                .disabled(manager.activeCount == 0)
            Button { model.newTunnel() } label: { Label("New Tunnel", systemImage: "plus") }
                .help("Set up a new tunnel")
        }
        .onAppear { model.openWindow = { openWindow(id: "main") } }
        .sheet(item: $model.editing) { TunnelEditor(editing: $0, model: model, manager: manager) }
        .alert("Trust this computer?", isPresented: present($model.askingToTrust), presenting: model.askingToTrust) { tunnel in
            Button("Trust and Connect") { manager.trustHost(tunnel.id) }
            Button("Cancel", role: .cancel) {}
        } message: { tunnel in
            Text(trustMessage(tunnel))
        }
        .alert("Delete this saved tunnel?", isPresented: present($model.askingToDelete), presenting: model.askingToDelete) { tunnel in
            Button("Delete", role: .destructive) { manager.deleteSaved(tunnel.id) }
            Button("Cancel", role: .cancel) {}
        } message: { tunnel in
            Text("“\(tunnel.displayName)” will be removed from the Saved list.")
        }
        .alert("Open at Login couldn't be changed", isPresented: present($model.loginItemError), presenting: model.loginItemError) { _ in
            Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
            Button("OK", role: .cancel) {}
        } message: { error in
            Text("macOS may still have an entry for an older \(AppModel.name). In Login Items, select \(AppModel.name) under Open at Login, remove it with the minus button, and try again.\n\n\(error)")
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(nsImage: StatusIcon.image(for: manager.overall)).resizable().scaledToFit().frame(height: 26)
                .foregroundStyle(manager.overall.color)
            Text(manager.activeCount == 0 ? manager.overall.text : "\(manager.upCount) of \(manager.activeCount) tunnels up")
                .font(.headline)
            Spacer()
        }
        .padding(.horizontal, 20).padding(.vertical, 10)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
        .accessibilityElement(children: .combine)
    }

    private func newVersionNotice(_ version: String) -> some View {
        HStack {
            Label("\(AppModel.name) \(version) is available", systemImage: "arrow.down.circle.fill")
            Spacer()
            Link("Download", destination: Release.page)
        }
        .padding(.horizontal, 20).padding(.vertical, 8)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }

    private func hint(_ text: String) -> some View { Text(text).foregroundStyle(.secondary).padding(.vertical, 4) }

    private func present<T>(_ item: Binding<T?>) -> Binding<Bool> {
        Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })
    }

    private func trustMessage(_ tunnel: Tunnel) -> String {
        var text = "This Mac hasn't connected to \(tunnel.destination) before. Trust it only if its key matches the one the remote computer has."
        if case .unknownHost(let key?) = manager.state(tunnel.id).problem { text += "\n\n\(key)" }
        return text
    }
}

struct TunnelRow: View {
    let tunnel: Tunnel
    let inRecent: Bool
    @ObservedObject var model: AppModel
    @ObservedObject var manager: TunnelManager

    private var state: TunnelState { manager.state(tunnel.id) }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: state.symbol).foregroundStyle(state.color).font(.title3)
                .accessibilityLabel(state.shortText)
            VStack(alignment: .leading, spacing: 2) {
                Text(tunnel.displayName).fontWeight(.medium)
                Text(tunnel.name.isEmpty ? tunnel.summary : "\(tunnel.destination), \(tunnel.summary)")
                    .font(.callout).foregroundStyle(.secondary).lineLimit(2)
                status
            }
            Spacer(minLength: 8)
            buttons
        }
        .padding(.vertical, 5)
        .contextMenu { menuItems }
    }

    @ViewBuilder private var status: some View {
        switch state {
        case .off: EmptyView()
        case .connecting: Text("Connecting…").font(.callout).foregroundStyle(.secondary)
        case .up(let since):
            Text("Up since \(since.formatted(date: .omitted, time: .shortened))").font(.callout).foregroundStyle(.secondary)
            if let warning = manager.warning(tunnel.id) { Text(warning).font(.callout).foregroundStyle(.orange) }
        case .waiting(let problem, let retryAt):
            Text(problem.message).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let seconds = Int(retryAt.timeIntervalSince(context.date).rounded(.up))
                Text(seconds > 0 ? "Trying again in \(seconds) s" : "Trying again…")
                    .font(.callout).foregroundStyle(.secondary).monospacedDigit()
            }
        case .failed(let problem):
            Text(problem.message).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            Text("Auto-reconnect is off for this tunnel").font(.callout).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var buttons: some View {
        if case .unknownHost = state.problem {
            Button("Trust…") { model.askingToTrust = tunnel }
        } else if state.isActive {
            Button("Reconnect") { manager.reconnect(tunnel.id) }.help("Drop the connection and connect again now")
        }
        if state.isActive {
            Button("Disconnect") { manager.disconnect(tunnel.id) }
        } else {
            Button("Connect") { manager.connect(tunnel) }
        }
        Button { model.edit(tunnel) } label: { Image(systemName: "gearshape") }
            .help("Settings of this tunnel")
            .accessibilityLabel("Settings")
        Menu { menuItems } label: { Image(systemName: "ellipsis") }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("More")
    }

    @ViewBuilder private var menuItems: some View {
        Button("Duplicate…") { model.duplicate(tunnel) }
        if !manager.isSaved(tunnel.id) { Button("Add to Saved") { manager.save(tunnel) } }
        Divider()
        if inRecent {
            Button("Remove from Recent") { manager.deleteRecent(tunnel.id) }
        } else {
            Button("Delete…", role: .destructive) { model.askingToDelete = tunnel }
        }
    }
}

extension OverallState {
    var color: Color {
        switch self {
        case .off: .secondary
        case .connecting: .orange
        case .up: .green
        case .down: .red
        }
    }
}
