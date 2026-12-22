import Foundation

/// How ssh is run. Tests shorten the timings and point ssh at their own config.
public struct SSHSettings: Sendable {
    public var executable = "/usr/bin/ssh"
    public var extraArguments: [String] = []
    /// A dead connection is noticed after about `keepAliveInterval * keepAliveCount` seconds.
    public var keepAliveInterval = 5
    public var keepAliveCount = 3
    public var connectTimeout = 10
    /// An attempt that hasn't come up after this long is abandoned.
    public var attemptTimeout: TimeInterval = 45
    /// How long a connection through the tunnel must last to show that its target works again.
    public var warningGrace: TimeInterval = 3
    public var retry = RetryPolicy()

    public init() {}
}

public enum SSHCommand {
    public static func arguments(for tunnel: Tunnel, settings: SSHSettings, trustNewHostKey: Bool = false) -> [String] {
        // -v is what makes the state observable: ssh reports "session is up" only at debug level.
        var args = ["-N", "-T", "-v"] + settings.extraArguments
        func option(_ value: String) { args += ["-o", value] }

        option("BatchMode=yes")                 // never wait for a prompt nobody can see
        option("ExitOnForwardFailure=yes")      // "up" must mean every port is forwarded
        option("ServerAliveInterval=\(settings.keepAliveInterval)")
        option("ServerAliveCountMax=\(settings.keepAliveCount)")
        option("ConnectTimeout=\(settings.connectTimeout)")
        option("ConnectionAttempts=1")
        option("ControlPath=none")              // a shared connection would outlive this process
        option("ForkAfterAuthentication=no")
        option("UseKeychain=yes")               // passphrases stored in the macOS keychain
        if trustNewHostKey { option("StrictHostKeyChecking=accept-new") }

        if let port = tunnel.port { args += ["-p", String(port)] }
        if !tunnel.user.isEmpty { args += ["-l", tunnel.user] }
        if !tunnel.identityFile.isEmpty {
            args += ["-i", (tunnel.identityFile as NSString).expandingTildeInPath]
            option("IdentitiesOnly=yes")
        }
        for f in tunnel.forwards {
            let listen = "\(bracketed(f.bindAddress)):\(f.listenPort)"
            switch f.kind {
            case .local: args += ["-L", "\(listen):\(bracketed(f.targetHost)):\(f.targetPort)"]
            case .remote: args += ["-R", "\(listen):\(bracketed(f.targetHost)):\(f.targetPort)"]
            case .socks: args += ["-D", listen]
            }
        }
        return args + ["--", tunnel.host]
    }

    private static func bracketed(_ host: String) -> String {
        host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
    }
}
