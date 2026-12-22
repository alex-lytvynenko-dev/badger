import Foundation
@testable import TunnelCore

/// A private SSH server that plays the remote computer. It can go down, freeze and come back.
final class TestServer {
    let port: Int
    let directory: URL
    private var process: Process?

    init() throws {
        port = Self.freePort()
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("sshd-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try makeKey("client")
        try makeKey("host")
        try FileManager.default.copyItem(at: path("client.pub"), to: path("authorized"))
        try write("server.conf", """
            Port \(port)
            ListenAddress 127.0.0.1
            HostKey "\(path("host").path)"
            AuthorizedKeysFile "\(path("authorized").path)"
            StrictModes no
            UsePAM no
            PasswordAuthentication no
            PidFile none
            """)
        try write("client.conf", """
            Host *
              IdentityFile "\(path("client").path)"
              IdentitiesOnly yes
              IdentityAgent none
              UserKnownHostsFile "\(path("known_hosts").path)"
              GlobalKnownHostsFile /dev/null
            """)
        try trustHostKey()
    }

    deinit { stop(); try? FileManager.default.removeItem(at: directory) }

    func path(_ name: String) -> URL { directory.appendingPathComponent(name) }
    private func write(_ name: String, _ text: String) throws { try Data(text.utf8).write(to: path(name)) }

    func makeKey(_ name: String) throws {
        try? FileManager.default.removeItem(at: path(name))
        try? FileManager.default.removeItem(at: path(name + ".pub"))
        _ = try Self.run("/usr/bin/ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-f", path(name).path)
    }

    func trustHostKey() throws {
        try write("known_hosts", "[127.0.0.1]:\(port) " + String(contentsOf: path("host.pub"), encoding: .utf8))
    }
    func forgetHostKey() throws { try write("known_hosts", "") }
    func setAuthorized(_ on: Bool) throws {
        try write("authorized", on ? String(contentsOf: path("client.pub"), encoding: .utf8) : "")
    }

    func start(isolation: isolated (any Actor)? = #isolation) async throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/sshd")
        p.arguments = ["-D", "-e", "-f", path("server.conf").path]
        p.standardError = FileHandle.nullDevice
        try p.run()
        process = p
        _ = await eventually(within: 5) { Self.banner(port: self.port) != nil }
    }

    /// Like pulling the plug, sessions included.
    func stop() {
        guard let process else { return }
        signalAll(SIGKILL)
        process.waitUntilExit()
        self.process = nil
    }

    /// The machine stops answering without closing its connections, as when it loses power.
    func freeze() { signalAll(SIGSTOP) }

    private func signalAll(_ signal: Int32) {
        guard let process, process.isRunning else { return }
        var all = [process.processIdentifier], index = 0
        while index < all.count {
            let children = (try? Self.run("/usr/bin/pgrep", "-P", String(all[index]))) ?? ""
            all += children.split(separator: "\n").compactMap { Int32($0) }
            index += 1
        }
        all.forEach { kill($0, signal) }
    }

    func settings() -> SSHSettings {
        var s = SSHSettings()
        s.extraArguments = ["-F", path("client.conf").path]
        s.keepAliveInterval = 1
        s.keepAliveCount = 2
        s.connectTimeout = 2
        s.warningGrace = 0.5
        s.retry.transient = [0.2, 0.5]
        s.retry.signIn = [0.5]
        return s
    }

    /// Forwards a free port to the server itself, whose greeting proves that data gets through.
    func tunnel(kind: Forward.Kind = .local) -> Tunnel {
        Tunnel(host: "127.0.0.1", port: port,
               forwards: [Forward(kind: kind, listenPort: Self.freePort(), targetHost: "127.0.0.1", targetPort: port)])
    }

    static func run(_ tool: String, _ args: String...) throws -> String {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        try p.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    private static func withSocket<T>(_ port: Int, _ body: (Int32, UnsafePointer<sockaddr>, socklen_t) -> T) -> T {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(fd) }
        var a = sockaddr_in()
        a.sin_family = sa_family_t(AF_INET)
        a.sin_port = in_port_t(port).bigEndian
        a.sin_addr.s_addr = inet_addr("127.0.0.1")
        return withUnsafePointer(to: &a) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
    }

    static func freePort() -> Int {
        withSocket(0) { fd, address, size in
            bind(fd, address, size)
            var got = sockaddr_in(), length = size
            _ = withUnsafeMutablePointer(to: &got) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &length) }
            }
            return Int(in_port_t(bigEndian: got.sin_port))
        }
    }

    /// What a server says first on a port, or nil if nothing answers within a second.
    static func banner(port: Int, send: [UInt8] = [], skip: Int = 0) -> String? {
        withSocket(port) { fd, address, size in
            var limit = timeval(tv_sec: 1, tv_usec: 0), on: Int32 = 1
            setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, 4)
            guard connect(fd, address, size) == 0 else { return nil }
            if !send.isEmpty { _ = Darwin.send(fd, send, send.count, 0) }
            var bytes: [UInt8] = [], chunk = [UInt8](repeating: 0, count: 256)
            while bytes.count < skip + 7 {
                let n = recv(fd, &chunk, chunk.count, 0)
                guard n > 0 else { return nil }
                bytes += chunk[0..<n]
            }
            return String(decoding: bytes.dropFirst(skip), as: UTF8.self)
        }
    }
}

/// Polls until the condition holds. Returns false when time runs out.
func eventually(within seconds: Double, isolation: isolated (any Actor)? = #isolation, _ condition: () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(50))
    }
    return condition()
}
