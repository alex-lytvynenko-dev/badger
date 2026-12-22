import Foundation

/// Reads `ssh -v` output and works out whether the tunnel is up, or why it isn't.
public struct SSHOutput: Sendable {
    public private(set) var isUp = false
    /// Set while the tunnel is up but something behind it refused a connection.
    public private(set) var warning: String?

    private let expectedRemoteForwards: Int
    private var remoteForwardsReady = 0
    private var sessionStarted = false
    private var fingerprint: String?
    private var found: Problem?
    private var lastPlainLine: String?
    private var buffer = Data()

    public init(expectedRemoteForwards: Int) {
        self.expectedRemoteForwards = expectedRemoteForwards
    }

    public mutating func append(_ data: Data) {
        buffer.append(data)
        while let end = buffer.firstIndex(of: UInt8(ascii: "\n")) {
            let line = String(decoding: buffer[buffer.startIndex..<end], as: UTF8.self)
            buffer = Data(buffer[buffer.index(after: end)...])
            read(line.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    /// The reason the ssh process ended.
    public var problem: Problem {
        if let found { return found }
        if isUp { return .connectionLost }
        return .other(lastPlainLine ?? "SSH stopped without giving a reason.")
    }

    private mutating func read(_ line: String) {
        if line.hasPrefix("debug") {
            readDebug(line)
        } else if !line.isEmpty {
            readPlain(line)
        }
        if sessionStarted && remoteForwardsReady >= expectedRemoteForwards { isUp = true }
    }

    private mutating func readDebug(_ line: String) {
        if line.hasPrefix("debug1: Entering interactive session") {
            sessionStarted = true
        } else if line.hasPrefix("debug1: remote forward success for") {
            remoteForwardsReady += 1
        } else if line.hasPrefix("debug1: Server host key: ") {
            fingerprint = String(line.dropFirst("debug1: Server host key: ".count))
        }
    }

    private mutating func readPlain(_ line: String) {
        func has(_ text: String) -> Bool { line.localizedCaseInsensitiveContains(text) }

        if line.hasPrefix("channel "), has("open failed") {
            warning = "The tunnel is up, but its target refused a connection" + (line.components(separatedBy: "open failed: ").last.map { ": \($0)" } ?? "")
            return
        }
        lastPlainLine = line

        // The first specific reason wins: ssh follows it with more general ones.
        guard found == nil else { return }
        if has("REMOTE HOST IDENTIFICATION HAS CHANGED") {
            found = .changedHostKey
        } else if has("Host key verification failed") {
            found = .unknownHost(fingerprint: fingerprint)
        } else if has("Permission denied (") || has("Too many authentication failures") {
            found = .signInRefused
        } else if line.hasPrefix("bind ") {
            let port = line.components(separatedBy: "]:").last.flatMap { Int($0.prefix { $0.isNumber }) }
            found = has("Permission denied") ? .localPortNotAllowed : .localPortBusy(port)
        } else if has("remote port forwarding failed for listen port") {
            found = .remotePortBusy(line.split(separator: " ").last.flatMap { Int($0) })
        } else if has("Could not resolve hostname") {
            found = .nameNotFound
        } else if has("not responding") {
            found = isUp ? .connectionLost : .timedOut
        } else if has("timed out") {
            found = isUp ? .connectionLost : .timedOut
        } else if has("Connection refused") {
            found = .refused
        } else if has("No route to host") || has("Network is unreachable") || has("Host is down") || has("Network is down") || has("Can't assign requested address") {
            found = .unreachable
        } else if has("Connection reset") || has("Connection closed") || has("closed by remote host") || has("Broken pipe") || has("send disconnect") {
            found = .connectionLost
        }
    }
}
