import Foundation
import os

public enum TunnelState: Equatable, Sendable {
    case off
    case connecting
    case up(since: Date)
    /// Down, and trying again at `retryAt`.
    case waiting(Problem, retryAt: Date)
    /// Down, and staying down until someone reconnects it: auto-reconnect is off.
    case failed(Problem)

    public var isUp: Bool { if case .up = self { true } else { false } }
    public var isActive: Bool { self != .off }

    /// Why the tunnel is down, if it is.
    public var problem: Problem? {
        switch self {
        case .waiting(let problem, _), .failed(let problem): problem
        case .off, .connecting, .up: nil
        }
    }

    fileprivate var logText: String {
        switch self {
        case .off: "off"
        case .connecting: "connecting"
        case .up: "up"
        case .waiting(let problem, let date): "down, trying again in \(Int(date.timeIntervalSinceNow.rounded())) s: \(problem.message)"
        case .failed(let problem): "down, not trying again: \(problem.message)"
        }
    }
}

/// Keeps one tunnel open: runs ssh, watches it, and starts it again whenever it ends.
@MainActor
public final class TunnelRunner {
    public private(set) var tunnel: Tunnel
    public private(set) var state: TunnelState = .off {
        didSet {
            guard state != oldValue else { return }
            Self.log.notice("\(self.tunnel.displayName, privacy: .private(mask: .hash)): \(self.state.logText, privacy: .public)")
            onChange()
        }
    }
    public private(set) var warning: String? {
        didSet { if warning != oldValue { onChange() } }
    }
    public var onChange: () -> Void = {}
    /// Told about every ssh process, so that one left behind by a crash can be cleaned up later.
    public var onProcess: (_ pid: Int32, _ running: Bool) -> Void = { _, _ in }

    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "TunnelCore", category: "tunnel")
    private let settings: SSHSettings
    private var process: Process?
    private var output = SSHOutput(expectedRemoteForwards: 0)
    private var checkedConnection: Int?
    private var failures = 0
    private var wanted = false
    private var restarting = false
    private var abandoned = false
    /// Holds for one attempt at the computer the person was asked about, never for a later one.
    private var trustNewHostKey = false
    private var retryTask: Task<Void, Never>?
    private var watchdog: Task<Void, Never>?

    public init(tunnel: Tunnel, settings: SSHSettings = SSHSettings()) {
        self.tunnel = tunnel
        self.settings = settings
    }

    public var processID: Int32? { process?.processIdentifier }

    public func start() {
        guard !wanted else { return }
        wanted = true
        failures = 0
        connectNow()
    }

    public func stop() {
        wanted = false
        restarting = false
        trustNewHostKey = false
        retryTask?.cancel()
        endProcess()
        warning = nil
        state = .off
    }

    /// Drops the current connection, if any, and connects again at once.
    public func reconnect() {
        wanted = true
        failures = 0
        connectNow()
    }

    public func trustHostAndReconnect() {
        trustNewHostKey = true
        reconnect()
    }

    public func update(_ newTunnel: Tunnel) {
        let same = newTunnel.connectsLike(tunnel)
        tunnel = newTunnel
        if !same { trustNewHostKey = false }
        guard wanted else { return }
        if !same {
            reconnect()
        } else if let problem = state.problem {
            // Auto-reconnect may have been switched while the tunnel is down.
            if case .failed = state, tunnel.autoReconnect {
                reconnect()
            } else if !tunnel.autoReconnect {
                retryTask?.cancel()
                state = .failed(problem)
            }
        }
    }

    /// The Mac woke up or the network changed: don't sit out the rest of a delay.
    public func retryIfWaiting() {
        guard case .waiting(let problem, _) = state, !problem.needsAttention else { return }
        connectNow()
    }

    /// Ends ssh and waits for it. For use when the app quits.
    public func shutDown() {
        wanted = false
        retryTask?.cancel()
        watchdog?.cancel()
        guard let process, process.isRunning else { return }
        process.terminate()
        let deadline = Date().addingTimeInterval(1)
        while process.isRunning && Date() < deadline { usleep(10_000) }
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        onProcess(process.processIdentifier, false)
    }

    // MARK: - One attempt

    private func connectNow() {
        retryTask?.cancel()
        warning = nil
        state = .connecting
        // The old process may still hold the listening port, so wait for it to end first.
        guard process == nil else {
            restarting = true
            endProcess()
            return
        }

        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: settings.executable)
        process.arguments = SSHCommand.arguments(for: tunnel, settings: settings, trustNewHostKey: trustNewHostKey)
        trustNewHostKey = false
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = pipe
        output = SSHOutput(expectedRemoteForwards: tunnel.forwards.count { $0.kind == .remote })
        checkedConnection = nil
        abandoned = false

        // The main queue, unlike separate tasks, keeps the chunks in order.
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.received(data) } }
        }
        process.terminationHandler = { [weak self] _ in
            // The last lines, which hold the reason, can arrive just after the exit. End of file
            // is no use as a signal: a ProxyCommand child can hold the pipe open.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                pipe.fileHandleForReading.readabilityHandler = nil
                MainActor.assumeIsolated { self?.processEnded() }
            }
        }

        do {
            try process.run()
        } catch {
            failed(.other("SSH couldn't be started: \(error.localizedDescription)"))
            return
        }
        self.process = process
        onProcess(process.processIdentifier, true)

        watchdog?.cancel()
        watchdog = Task { [weak self, timeout = settings.attemptTimeout] in
            try? await Task.sleep(for: .seconds(timeout))
            guard !Task.isCancelled, let self, self.state == .connecting else { return }
            self.abandoned = true
            self.endProcess()
        }
    }

    private func received(_ data: Data) {
        output.append(data)
        guard wanted, !restarting, !abandoned else { return }
        if output.isUp, state == .connecting {
            watchdog?.cancel()
            failures = 0
            state = .up(since: Date())
        }
        warning = output.warning
        if warning != nil, let connection = output.lastConnection, connection != checkedConnection {
            checkedConnection = connection
            checkLater(connection)
        }
    }

    /// ssh reports a refused connection but not an accepted one. One that is still open after
    /// a moment was accepted, so the target works again.
    private func checkLater(_ connection: Int) {
        let current = process
        Task { [weak self, grace = settings.warningGrace] in
            try? await Task.sleep(for: .seconds(grace))
            guard let self, self.process === current, self.state.isUp else { return }
            self.output.accepted(connection)
            self.warning = self.output.warning
        }
    }

    private func processEnded() {
        watchdog?.cancel()
        if let process { onProcess(process.processIdentifier, false) }
        process = nil
        guard wanted else { return }
        if restarting {
            restarting = false
            connectNow()
        } else {
            failed(abandoned ? .timedOut : output.problem)
        }
    }

    private func failed(_ problem: Problem) {
        failures += 1
        warning = nil
        guard tunnel.autoReconnect else {
            state = .failed(problem)
            return
        }
        let delay = settings.retry.delay(after: problem, failures: failures)
        state = .waiting(problem, retryAt: Date().addingTimeInterval(delay))
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay), tolerance: .zero)
            guard !Task.isCancelled else { return }
            self?.connectNow()
        }
    }

    private func endProcess() {
        guard let process, process.isRunning else { return }
        process.terminate()
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
    }
}
