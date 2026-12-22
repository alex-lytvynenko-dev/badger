import Combine
import Foundation

/// What all tunnels together look like, for the menu bar indicator.
public enum OverallState: Equatable, Sendable {
    case off, connecting, up, down
}

/// The saved and recent lists, and the runners behind them.
@MainActor
public final class TunnelManager: ObservableObject {
    public static let recentLimit = 10

    @Published public private(set) var saved: [Tunnel]
    @Published public private(set) var recent: [Tunnel]
    @Published public private(set) var storageError: String?

    private var runners: [UUID: TunnelRunner] = [:]
    private var processes: [String: String] = [:]
    private let store: TunnelStore
    private let settings: SSHSettings
    private var shuttingDown = false
    /// Held while a tunnel is open.
    private var activity: (any NSObjectProtocol)?

    public init(store: TunnelStore, settings: SSHSettings = SSHSettings()) {
        self.store = store
        self.settings = settings
        let stored = store.load()
        saved = stored.saved
        recent = stored.recent
        LeftoverProcesses.end(stored.processes)
        for id in stored.open {
            if let tunnel = tunnel(id) { runner(for: tunnel).start() }
        }
    }

    // MARK: - Reading

    public func tunnel(_ id: UUID) -> Tunnel? {
        saved.first { $0.id == id } ?? recent.first { $0.id == id }
    }

    public func state(_ id: UUID) -> TunnelState { runners[id]?.state ?? .off }
    public func warning(_ id: UUID) -> String? { runners[id]?.warning }
    public func isSaved(_ id: UUID) -> Bool { saved.contains { $0.id == id } }

    public var overall: OverallState {
        let states = runners.values.map(\.state).filter(\.isActive)
        if states.isEmpty { return .off }
        if states.contains(where: { $0.problem != nil }) { return .down }
        return states.contains(.connecting) ? .connecting : .up
    }

    public var activeCount: Int { runners.values.count { $0.state.isActive } }
    public var upCount: Int { runners.values.count { $0.state.isUp } }

    // MARK: - Connecting

    /// Opens a tunnel, saved or not, and puts it at the top of the recent list.
    /// Returns the id it runs under: the same connection is never listed twice.
    @discardableResult
    public func connect(_ tunnel: Tunnel) -> UUID {
        var tunnel = tunnel
        if self.tunnel(tunnel.id) == nil, let known = (saved + recent).first(where: { $0.connectsLike(tunnel) }) {
            tunnel = known
        }
        recent.removeAll { $0.id == tunnel.id }
        recent.insert(tunnel, at: 0)
        // An open tunnel must stay in the list, or there would be no way to close it.
        while recent.count > Self.recentLimit,
              let last = recent.lastIndex(where: { !state($0.id).isActive || isSaved($0.id) }), last > 0 {
            recent.remove(at: last)
        }
        runner(for: tunnel).start()
        persist()
        return tunnel.id
    }

    public func disconnect(_ id: UUID) {
        runners[id]?.stop()
        persist()
    }

    public func reconnect(_ id: UUID) {
        guard let runner = runners[id], runner.state.isActive else {
            if let tunnel = tunnel(id) { connect(tunnel) }
            return
        }
        runner.reconnect()
    }

    public func reconnectAll() {
        for runner in runners.values where runner.state.isActive { runner.reconnect() }
    }

    public func trustHost(_ id: UUID) { runners[id]?.trustHostAndReconnect() }

    public func networkMayBeBack() { runners.values.forEach { $0.retryIfWaiting() } }

    // MARK: - Editing the lists

    public func save(_ tunnel: Tunnel) {
        if let index = saved.firstIndex(where: { $0.id == tunnel.id }) {
            saved[index] = tunnel
        } else {
            saved.append(tunnel)
        }
        update(tunnel)
    }

    /// Changes the settings of a listed tunnel in every list it is in, without adding it to one.
    /// An open tunnel reconnects if the change affects its connection.
    public func update(_ tunnel: Tunnel) {
        if let index = saved.firstIndex(where: { $0.id == tunnel.id }) { saved[index] = tunnel }
        if let index = recent.firstIndex(where: { $0.id == tunnel.id }) { recent[index] = tunnel }
        runners[tunnel.id]?.update(tunnel)
        persist()
    }

    /// Removes a tunnel from the saved list. It stays in the recent list if it was used.
    public func deleteSaved(_ id: UUID) {
        saved.removeAll { $0.id == id }
        closeIfUnlisted(id)
    }

    public func deleteRecent(_ id: UUID) {
        recent.removeAll { $0.id == id }
        closeIfUnlisted(id)
    }

    private func closeIfUnlisted(_ id: UUID) {
        if tunnel(id) == nil {
            runners[id]?.stop()
            runners[id] = nil
        }
        persist()
    }

    // MARK: - Lifetime

    /// Closes every connection but remembers which were open.
    public func shutDown() {
        persist()
        shuttingDown = true
        runners.values.forEach { $0.shutDown() }
        processes = [:]
        shuttingDown = false
        persist()
        shuttingDown = true
    }

    private func runner(for tunnel: Tunnel) -> TunnelRunner {
        if let runner = runners[tunnel.id] { return runner }
        let runner = TunnelRunner(tunnel: tunnel, settings: settings)
        runner.onChange = { [weak self] in
            self?.objectWillChange.send()
            self?.updateActivity()
        }
        runner.onProcess = { [weak self] pid, running in
            guard let self else { return }
            self.processes[String(pid)] = running ? LeftoverProcesses.commandLine(of: pid) : nil
            self.persist()
        }
        runners[tunnel.id] = runner
        return runner
    }

    /// macOS may slow down the timers of apps nobody is looking at. This keeps the retries on time
    /// while a tunnel is open, and still lets the Mac go to sleep.
    private func updateActivity() {
        if activeCount > 0, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Keeping SSH tunnels open")
        } else if activeCount == 0, let ended = activity {
            ProcessInfo.processInfo.endActivity(ended)
            activity = nil
        }
    }

    private func persist() {
        guard !shuttingDown else { return }
        var stored = StoredTunnels()
        stored.saved = saved
        stored.recent = recent
        stored.open = (saved + recent).map(\.id).reduce(into: []) { ids, id in
            if case .failed = state(id) { return }
            if state(id).isActive && !ids.contains(id) { ids.append(id) }
        }
        stored.processes = processes
        do {
            try store.save(stored)
            if storageError != nil { storageError = nil }
        } catch {
            storageError = "Your tunnels couldn't be saved: \(error.localizedDescription)"
        }
    }
}
