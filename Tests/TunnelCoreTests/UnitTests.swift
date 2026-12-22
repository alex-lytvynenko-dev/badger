import Foundation
import Testing
@testable import TunnelCore

private func sample(_ change: (inout Tunnel) -> Void = { _ in }) -> Tunnel {
    var t = Tunnel(name: "db", host: "example.com",
                   forwards: [Forward(listenPort: 5432, targetHost: "localhost", targetPort: 5432)])
    change(&t)
    return t
}

@Suite struct CommandTests {
    @Test func localRemoteAndSocks() {
        let t = sample {
            $0.user = "me"; $0.port = 2222; $0.identityFile = "~/k"
            $0.forwards.append(Forward(kind: .remote, listenPort: 81, targetHost: "::1", targetPort: 80))
            $0.forwards.append(Forward(kind: .socks, listenPort: 1080))
        }
        let args = SSHCommand.arguments(for: t, settings: SSHSettings())
        func follows(_ flag: String, _ value: String) -> Bool {
            zip(args, args.dropFirst()).contains { $0 == flag && $1 == value }
        }
        #expect(follows("-L", "127.0.0.1:5432:localhost:5432"))
        #expect(follows("-R", "127.0.0.1:81:[::1]:80"))
        #expect(follows("-D", "127.0.0.1:1080"))
        #expect(follows("-p", "2222"))
        #expect(follows("-l", "me"))
        #expect(follows("-i", NSHomeDirectory() + "/k"))
        #expect(Array(args.suffix(2)) == ["--", "example.com"])
        #expect(!args.contains("StrictHostKeyChecking=accept-new"))
    }

    @Test func newHostKeysAreOnlyAcceptedWhenAsked() {
        #expect(SSHCommand.arguments(for: sample(), settings: SSHSettings(), trustNewHostKey: true)
            .contains("StrictHostKeyChecking=accept-new"))
    }
}

@Suite struct ValidationTests {
    @Test func goodTunnel() { #expect(sample().validationErrors.isEmpty) }

    @Test(arguments: ["", "-oProxyCommand=x", "a b", "me@host"])
    func badHost(_ host: String) { #expect(!sample { $0.host = host }.validationErrors.isEmpty) }

    @Test(arguments: [0, -1, 65536])
    func badPort(_ port: Int) { #expect(!sample { $0.forwards[0].listenPort = port }.validationErrors.isEmpty) }

    @Test func samePortTwice() { #expect(!sample { $0.forwards.append(Forward(kind: .socks, listenPort: 5432)) }.validationErrors.isEmpty) }
    @Test func socksNeedsNoTarget() { #expect(sample { $0.forwards = [Forward(kind: .socks, listenPort: 1080, targetHost: "")] }.validationErrors.isEmpty) }
    @Test func noForwards() { #expect(!sample { $0.forwards = [] }.validationErrors.isEmpty) }
}

@Suite struct OutputTests {
    private func problem(_ text: String) -> Problem {
        var o = SSHOutput(expectedRemoteForwards: 0)
        o.append(Data((text + "\n").utf8))
        return o.problem
    }

    @Test func reasons() {
        #expect(problem("ssh: connect to host h port 22: Connection refused") == .refused)
        #expect(problem("ssh: connect to host h port 22: Operation timed out") == .timedOut)
        #expect(problem("ssh: connect to host h port 22: No route to host") == .unreachable)
        #expect(problem("ssh: Could not resolve hostname h: nodename nor servname provided") == .nameNotFound)
        #expect(problem("me@h: Permission denied (publickey).") == .signInRefused)
        #expect(problem("bind [127.0.0.1]:80: Permission denied") == .localPortNotAllowed)
        #expect(problem("bind [127.0.0.1]:8080: Address already in use\nCould not request local forwarding.") == .localPortBusy(8080))
        #expect(problem("Error: remote port forwarding failed for listen port 81") == .remotePortBusy(81))
        #expect(problem("debug1: Server host key: ssh-ed25519 SHA256:abc\nHost key verification failed.") == .unknownHost(fingerprint: "ssh-ed25519 SHA256:abc"))
        #expect(problem("@ WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED! @\nHost key verification failed.") == .changedHostKey)
        #expect(problem("something odd") == .other("something odd"))
    }

    @Test func waitsForRemoteForwardsAndSplitLines() {
        var o = SSHOutput(expectedRemoteForwards: 1)
        o.append(Data("debug1: Entering inter".utf8))
        o.append(Data("active session.\n".utf8))
        #expect(!o.isUp)
        o.append(Data("debug1: remote forward success for: listen 81\n".utf8))
        #expect(o.isUp)
        #expect(o.problem == .connectionLost)
        o.append(Data("channel 2: open failed: connect failed: Connection refused\n".utf8))
        #expect(o.warning?.hasSuffix("Connection refused") == true)
    }

    @Test func aWarningBelongsToOnePort() {
        var o = SSHOutput(expectedRemoteForwards: 0)
        func open(_ port: Int, _ channel: Int) -> String {
            "debug1: Connection to port \(port) forwarding to h port 1 requested.\ndebug1: channel \(channel): new direct-tcpip [direct-tcpip]\n"
        }
        func free(_ channel: Int) -> String { "debug1: channel \(channel): free: direct-tcpip, nchannels 3\n" }
        o.append(Data((open(81, 4) + "channel 4: open failed: connect failed: Connection refused\n" + free(4)).utf8))
        #expect(o.warning != nil)
        o.append(Data((open(82, 4) + free(4)).utf8))
        #expect(o.warning != nil, "another port says nothing about this one")
        o.append(Data((open(81, 4) + free(4)).utf8))
        #expect(o.warning == nil)
    }

    @Test func delays() {
        let p = RetryPolicy()
        #expect((1...5).map { p.delay(after: .timedOut, failures: $0) } == [1, 2, 5, 5, 5])
        #expect((1...4).map { p.delay(after: .signInRefused, failures: $0) } == [15, 60, 300, 300])
    }
}

@Suite struct ReleaseTests {
    @Test(arguments: [("1.0.2", "1.0.1", true), ("1.0.10", "1.0.9", true), ("1.1", "1.0.9", true), ("2.0.0", "1.9.9", true),
                      ("1.0.1", "1.0.1", false), ("1.0", "1.0.0", false), ("1.0.0", "1.0.1", false), ("next", "1.0.1", false), ("1.0.2", "", false)])
    func newer(_ version: String, _ current: String, _ expected: Bool) {
        #expect(Release.isNewer(version, than: current) == expected)
    }

    @Test func answers() {
        #expect(Release.version(in: Data(#"{"tag_name": "v1.0.1", "name": "x"}"#.utf8)) == "1.0.1")
        #expect(Release.version(in: Data(#"{"message": "API rate limit exceeded"}"#.utf8)) == nil)
        #expect(Release.version(in: Data(#"{"tag_name": "<b>"}"#.utf8)) == nil)
    }
}

@Suite @MainActor struct ListTests {
    private func makeStore() -> TunnelStore {
        TunnelStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    }
    /// Stands in for ssh: stays running and never connects.
    private func makeManager(_ store: TunnelStore) -> TunnelManager {
        var s = SSHSettings()
        s.executable = "/usr/bin/yes"
        return TunnelManager(store: store, settings: s)
    }

    @Test func savedAndRecentSurviveARestart() {
        let store = makeStore()
        let first = makeManager(store)
        let a = sample(), b = sample { $0.host = "other" }
        first.save(a)
        first.connect(b)
        #expect(first.saved == [a])
        #expect(first.recent == [b])
        first.shutDown()

        let second = makeManager(store)
        #expect(second.saved == [a])
        #expect(second.recent == [b])
        #expect(second.state(b.id).isActive, "a tunnel that was open is opened again")
        #expect(!second.state(a.id).isActive)
        second.shutDown()
    }

    @Test func sameConnectionIsListedOnce() {
        let m = makeManager(makeStore())
        let a = sample()
        m.save(a)
        var again = a
        again.id = UUID(); again.name = ""; again.forwards[0].id = UUID()
        #expect(m.connect(again) == a.id)
        #expect(m.recent.map(\.id) == [a.id])
        m.shutDown()
    }

    @Test func changingSettingsKeepsATunnelInItsLists() {
        let store = makeStore(), m = makeManager(store)
        var onlyRecent = sample(), both = sample { $0.host = "other" }
        m.connect(onlyRecent)
        m.save(both)
        m.connect(both)

        onlyRecent.name = "new name"; onlyRecent.forwards[0].listenPort = 6000
        both.user = "me"; both.autoReconnect = false
        m.update(onlyRecent)
        m.update(both)
        #expect(m.saved == [both], "a tunnel that wasn't saved doesn't become saved")
        #expect(m.recent == [both, onlyRecent])
        #expect(store.load().recent == [both, onlyRecent])
        m.shutDown()
    }

    @Test func recentIsLimitedAndNewestFirst() {
        let m = makeManager(makeStore())
        for i in 1...15 {
            let id = m.connect(sample { $0.host = "h\(i)" })
            m.disconnect(id)
        }
        #expect(m.recent.count == TunnelManager.recentLimit)
        #expect(m.recent.first?.host == "h15")
        m.shutDown()
    }

    @Test func deletingAnUnlistedTunnelClosesIt() {
        let m = makeManager(makeStore())
        let id = m.connect(sample())
        #expect(m.overall == .connecting)
        m.deleteRecent(id)
        #expect(m.overall == .off)
        m.shutDown()
    }

    @Test func filesFromTheFirstVersionStillOpen() throws {
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(sample())) as? [String: Any])
        #expect(json.removeValue(forKey: "autoReconnect") != nil)
        let old = try JSONDecoder().decode(Tunnel.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(old.autoReconnect)
        #expect(old.host == "example.com")
    }

    @Test func unreadableFileIsKept() throws {
        let store = makeStore()
        let dir = store.file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: store.file)
        #expect(store.load() == StoredTunnels())
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).contains { $0.contains("unreadable") })
    }
}
