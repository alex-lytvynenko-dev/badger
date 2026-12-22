import Foundation

/// One port forwarding carried by a tunnel.
public struct Forward: Codable, Hashable, Sendable, Identifiable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        /// A port on this Mac leads to a service reachable from the remote computer (`ssh -L`).
        case local
        /// A port on the remote computer leads to a service reachable from this Mac (`ssh -R`).
        case remote
        /// A port on this Mac acts as a SOCKS proxy through the remote computer (`ssh -D`).
        case socks
    }

    public var id: UUID
    public var kind: Kind
    public var bindAddress: String
    public var listenPort: Int
    public var targetHost: String
    public var targetPort: Int

    public init(id: UUID = UUID(), kind: Kind = .local, bindAddress: String = "127.0.0.1",
                listenPort: Int = 0, targetHost: String = "localhost", targetPort: Int = 0) {
        self.id = id
        self.kind = kind
        self.bindAddress = bindAddress
        self.listenPort = listenPort
        self.targetHost = targetHost
        self.targetPort = targetPort
    }

    public var summary: String {
        switch kind {
        case .local: "Mac :\(listenPort) → \(targetHost):\(targetPort)"
        case .remote: "Remote :\(listenPort) → \(targetHost):\(targetPort)"
        case .socks: "SOCKS proxy on Mac :\(listenPort)"
        }
    }
}

public struct Tunnel: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    /// A host name, an address, or an alias from `~/.ssh/config`.
    public var host: String
    /// Empty means "whatever ssh would use".
    public var user: String
    /// `nil` means "whatever ssh would use", normally 22.
    public var port: Int?
    /// Empty means the default keys and the ssh agent.
    public var identityFile: String
    public var forwards: [Forward]
    /// Connect again without being asked whenever the connection is lost.
    public var autoReconnect: Bool

    public init(id: UUID = UUID(), name: String = "", host: String = "", user: String = "",
                port: Int? = nil, identityFile: String = "", forwards: [Forward] = [Forward()], autoReconnect: Bool = true) {
        self.id = id
        self.name = name
        self.host = host
        self.user = user
        self.port = port
        self.identityFile = identityFile
        self.forwards = forwards
        self.autoReconnect = autoReconnect
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        host = try c.decode(String.self, forKey: .host)
        user = try c.decode(String.self, forKey: .user)
        port = try c.decodeIfPresent(Int.self, forKey: .port)
        identityFile = try c.decode(String.self, forKey: .identityFile)
        forwards = try c.decode([Forward].self, forKey: .forwards)
        // Not in files written by version 1.0.
        autoReconnect = try c.decodeIfPresent(Bool.self, forKey: .autoReconnect) ?? true
    }

    public var displayName: String { name.isEmpty ? destination : name }

    public var destination: String {
        (user.isEmpty ? "" : "\(user)@") + host + (port.map { ":\($0)" } ?? "")
    }

    public var summary: String { forwards.map(\.summary).joined(separator: ", ") }

    /// True when both describe the same connection, whatever they are called.
    public func connectsLike(_ other: Tunnel) -> Bool {
        func key(_ t: Tunnel) -> Tunnel {
            var t = t
            t.id = other.id
            t.name = ""
            t.autoReconnect = true
            t.forwards = t.forwards.map { var f = $0; f.id = other.id; return f }
            return t
        }
        return key(self) == key(other)
    }

    public func trimmed() -> Tunnel {
        func trim(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
        var t = self
        t.name = trim(name); t.host = trim(host); t.user = trim(user); t.identityFile = trim(identityFile)
        t.forwards = forwards.map {
            var f = $0
            f.bindAddress = trim(f.bindAddress); f.targetHost = trim(f.targetHost)
            return f
        }
        return t
    }

    /// Reasons this tunnel can't be started. Empty when it is valid.
    public var validationErrors: [String] {
        var errors: [String] = []
        func bad(_ s: String) -> Bool {
            s.hasPrefix("-") || s.contains { $0.isWhitespace || $0.isNewline || $0 == "\"" || $0 == "\0" }
        }
        let ports = 1...65535

        if host.isEmpty { errors.append("Enter the remote computer's address.") }
        else if bad(host) || host.contains("@") || host.contains("/") { errors.append("The remote computer's address isn't valid.") }
        if bad(user) || user.contains("@") { errors.append("The user name isn't valid.") }
        if let port, !ports.contains(port) { errors.append("The SSH port must be between 1 and 65535.") }
        if forwards.isEmpty { errors.append("Add at least one forwarding.") }

        for f in forwards {
            if !ports.contains(f.listenPort) { errors.append("The listening port must be between 1 and 65535.") }
            if f.bindAddress.isEmpty || bad(f.bindAddress) { errors.append("The listening address isn't valid.") }
            if f.kind != .socks {
                if f.targetHost.isEmpty || bad(f.targetHost) { errors.append("Enter a valid target address.") }
                if !ports.contains(f.targetPort) { errors.append("The target port must be between 1 and 65535.") }
            }
        }
        let listeners = forwards.map { "\($0.kind == .remote ? "R" : "L"):\($0.bindAddress):\($0.listenPort)" }
        if Set(listeners).count != listeners.count { errors.append("Two forwardings listen on the same port.") }

        var seen = Set<String>()
        return errors.filter { seen.insert($0).inserted }
    }
}
