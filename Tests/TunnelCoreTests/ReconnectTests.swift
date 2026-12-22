import Foundation
import Testing
@testable import TunnelCore

/// These run the real ssh against a real server.
@Suite @MainActor struct ReconnectTests {
    let server: TestServer
    init() throws { server = try TestServer() }

    private func carriesData(_ t: Tunnel) -> Bool {
        TestServer.banner(port: t.forwards[0].listenPort)?.hasPrefix("SSH-2.0") == true
    }
    private func problem(_ r: TunnelRunner) -> Problem? {
        r.state.problem
    }

    @Test(arguments: [Forward.Kind.local, .remote])
    func comesUpAndCarriesData(_ kind: Forward.Kind) async throws {
        try await server.start()
        let t = server.tunnel(kind: kind), r = TunnelRunner(tunnel: t, settings: server.settings())
        r.start()
        #expect(await eventually(within: 10) { r.state.isUp })
        #expect(carriesData(t))
        r.stop()
        #expect(r.state == .off)
        #expect(await eventually(within: 5) { !carriesData(t) })
    }

    @Test func socksProxyCarriesData() async throws {
        try await server.start()
        let t = server.tunnel(kind: .socks), r = TunnelRunner(tunnel: t, settings: server.settings())
        r.start()
        #expect(await eventually(within: 10) { r.state.isUp })
        // SOCKS4 request for 127.0.0.1:port; the reply is 8 bytes, then the greeting.
        let request: [UInt8] = [4, 1, UInt8(server.port >> 8), UInt8(server.port & 255), 127, 0, 0, 1, 0]
        #expect(TestServer.banner(port: t.forwards[0].listenPort, send: request, skip: 8)?.hasPrefix("SSH-2.0") == true)
        r.stop()
    }

    @Test func returnsAfterTheRemoteGoesDownAndUp() async throws {
        try await server.start()
        let t = server.tunnel(), r = TunnelRunner(tunnel: t, settings: server.settings())
        r.start()
        #expect(await eventually(within: 10) { r.state.isUp })
        for _ in 1...2 {
            server.stop()
            #expect(await eventually(within: 10) { problem(r) == .refused })
            try? await Task.sleep(for: .seconds(1))
            #expect(!r.state.isUp)
            try await server.start()
            #expect(await eventually(within: 10) { r.state.isUp })
            #expect(carriesData(t))
        }
        r.stop()
    }

    @Test func noticesARemoteThatStopsAnswering() async throws {
        try await server.start()
        let t = server.tunnel(), r = TunnelRunner(tunnel: t, settings: server.settings())
        r.start()
        #expect(await eventually(within: 10) { r.state.isUp })
        server.freeze()
        #expect(await eventually(within: 10) { !r.state.isUp })
        server.stop()
        try await server.start()
        #expect(await eventually(within: 10) { r.state.isUp })
        #expect(carriesData(t))
        r.stop()
    }

    @Test func startsBeforeTheRemoteIsOn() async throws {
        let t = server.tunnel(), r = TunnelRunner(tunnel: t, settings: server.settings())
        r.start()
        #expect(await eventually(within: 10) { problem(r) == .refused })
        try await server.start()
        #expect(await eventually(within: 10) { r.state.isUp })
        r.stop()
    }

    @Test func manualReconnectSkipsTheDelayAndReplacesTheProcess() async throws {
        var settings = server.settings()
        settings.retry.transient = [600]
        let t = server.tunnel(), r = TunnelRunner(tunnel: t, settings: settings)
        r.start()
        #expect(await eventually(within: 10) { problem(r) != nil })
        try await server.start()
        r.reconnect()
        #expect(await eventually(within: 10) { r.state.isUp })

        let old = r.processID
        r.reconnect()
        #expect(await eventually(within: 10) { r.state.isUp && r.processID != old })
        #expect(carriesData(t))
        r.stop()
    }

    @Test func withoutAutoReconnectItStaysDownUntilAsked() async throws {
        try await server.start()
        var t = server.tunnel()
        t.autoReconnect = false
        let r = TunnelRunner(tunnel: t, settings: server.settings())
        r.start()
        #expect(await eventually(within: 10) { r.state.isUp })
        server.stop()
        #expect(await eventually(within: 10) { r.state.problem != nil })
        try await server.start()
        r.retryIfWaiting()
        try? await Task.sleep(for: .seconds(2))
        guard case .failed = r.state else { Issue.record("\(r.state)"); return }
        r.reconnect()
        #expect(await eventually(within: 10) { r.state.isUp })

        // Switching it on while the tunnel is down brings the tunnel back.
        server.stop()
        #expect(await eventually(within: 10) { r.state.problem != nil })
        try await server.start()
        t.autoReconnect = true
        r.update(t)
        #expect(await eventually(within: 10) { r.state.isUp })
        // Changing only this setting must not interrupt a working tunnel.
        let process = r.processID
        t.autoReconnect = false
        r.update(t)
        #expect(r.state.isUp && r.processID == process)
        r.stop()
    }

    @Test func sshBeingKilledIsRepaired() async throws {
        try await server.start()
        let t = server.tunnel(), r = TunnelRunner(tunnel: t, settings: server.settings())
        r.start()
        #expect(await eventually(within: 10) { r.state.isUp })
        let old = try #require(r.processID)
        kill(old, SIGKILL)
        #expect(await eventually(within: 10) { r.state.isUp && r.processID != old })
        #expect(carriesData(t))
        r.stop()
    }

    @Test func stopThenStartQuickly() async throws {
        try await server.start()
        let t = server.tunnel(), r = TunnelRunner(tunnel: t, settings: server.settings())
        r.start()
        #expect(await eventually(within: 10) { r.state.isUp })
        r.stop(); r.start()
        #expect(await eventually(within: 10) { r.state.isUp })
        r.reconnect(); r.stop()
        try? await Task.sleep(for: .seconds(1))
        #expect(r.state == .off)
        #expect(r.processID == nil)
        #expect(!carriesData(t))
        r.start()
        #expect(await eventually(within: 10) { r.state.isUp })
        r.stop()
    }

    @Test func unknownHostNeedsTrustFirst() async throws {
        try server.forgetHostKey()
        try await server.start()
        let t = server.tunnel(), r = TunnelRunner(tunnel: t, settings: server.settings())
        r.start()
        #expect(await eventually(within: 10) { problem(r) != nil })
        guard case .unknownHost(let fingerprint?) = problem(r) else { Issue.record("\(r.state)"); return }
        #expect(fingerprint.contains("SHA256:"))
        r.trustHostAndReconnect()
        #expect(await eventually(within: 10) { r.state.isUp })
        r.stop()
    }

    @Test func trustDoesNotCarryOverToAnotherComputer() async throws {
        let other = try TestServer()
        try server.forgetHostKey(); try server.setAuthorized(false)
        try other.forgetHostKey()
        try await server.start(); try await other.start()
        func unknown(_ r: TunnelRunner) -> Bool { if case .unknownHost = problem(r) { true } else { false } }

        let r = TunnelRunner(tunnel: server.tunnel(), settings: server.settings())
        r.start()
        #expect(await eventually(within: 10) { unknown(r) })
        r.trustHostAndReconnect()
        #expect(await eventually(within: 10) { problem(r) == .signInRefused })
        r.update(other.tunnel())
        #expect(await eventually(within: 10) { unknown(r) })
        #expect(try !String(contentsOf: server.path("known_hosts"), encoding: .utf8).contains(":\(other.port)"))

        // The same when the address changes while the trusted attempt is about to start.
        r.trustHostAndReconnect()
        try server.forgetHostKey()
        r.update(server.tunnel())
        #expect(await eventually(within: 10) { unknown(r) })
        r.stop()
    }

    @Test func changedHostKeyIsNeverAccepted() async throws {
        try server.makeKey("host")
        try await server.start()
        let r = TunnelRunner(tunnel: server.tunnel(), settings: server.settings())
        r.trustHostAndReconnect()
        #expect(await eventually(within: 10) { problem(r) == .changedHostKey })
        r.stop()
    }

    @Test func refusedSignInIsReportedAndRecovers() async throws {
        try server.setAuthorized(false)
        try await server.start()
        let r = TunnelRunner(tunnel: server.tunnel(), settings: server.settings())
        r.start()
        #expect(await eventually(within: 10) { problem(r) == .signInRefused })
        try server.setAuthorized(true)
        #expect(await eventually(within: 10) { r.state.isUp })
        r.stop()
    }

    @Test func busyPortsAreReported() async throws {
        try await server.start()
        let first = TunnelRunner(tunnel: server.tunnel(), settings: server.settings())
        first.start()
        #expect(await eventually(within: 10) { first.state.isUp })
        let second = TunnelRunner(tunnel: first.tunnel, settings: server.settings())
        second.start()
        #expect(await eventually(within: 10) { problem(second) == .localPortBusy(first.tunnel.forwards[0].listenPort) })
        second.stop()

        var t = first.tunnel
        t.forwards[0].kind = .remote
        let third = TunnelRunner(tunnel: t, settings: server.settings())
        third.start()
        #expect(await eventually(within: 10) { problem(third) == .remotePortBusy(t.forwards[0].listenPort) })
        third.stop(); first.stop()
    }

    @Test func deadTargetGivesAWarning() async throws {
        try await server.start()
        var t = server.tunnel()
        t.forwards[0].targetPort = TestServer.freePort()
        let r = TunnelRunner(tunnel: t, settings: server.settings())
        r.start()
        #expect(await eventually(within: 10) { r.state.isUp })
        #expect(!carriesData(t))
        #expect(await eventually(within: 5) { r.warning != nil })
        #expect(r.state.isUp)
        r.stop()
    }

    @Test(arguments: [false, true])
    func warningGoesAwayWhenTheTargetWorks(_ connectionStaysOpen: Bool) async throws {
        try await server.start()
        let target = try TestServer()
        var t = server.tunnel()
        t.forwards[0].targetPort = target.port
        let r = TunnelRunner(tunnel: t, settings: server.settings())
        r.start()
        #expect(await eventually(within: 10) { r.state.isUp })
        #expect(!carriesData(t))
        #expect(await eventually(within: 5) { r.warning != nil })
        #expect(!carriesData(t))
        try? await Task.sleep(for: .seconds(1))
        #expect(r.warning != nil, "still refused, so the warning stays")

        try await target.start()
        if connectionStaysOpen {
            let client = Process()
            client.executableURL = URL(fileURLWithPath: "/usr/bin/nc")
            client.arguments = ["127.0.0.1", String(t.forwards[0].listenPort)]
            client.standardInput = Pipe()
            client.standardOutput = FileHandle.nullDevice
            try client.run()
            #expect(await eventually(within: 5) { r.warning == nil })
            #expect(client.isRunning)
            client.terminate()
        } else {
            #expect(carriesData(t))
            #expect(await eventually(within: 5) { r.warning == nil })
        }
        r.stop()
    }

    @Test func newSettingsApplyToAnOpenTunnel() async throws {
        try await server.start()
        let m = TunnelManager(store: TunnelStore(directory: server.path("data")), settings: server.settings())
        let old = server.tunnel()
        m.connect(old)
        #expect(await eventually(within: 10) { m.overall == .up })
        var new = old
        new.forwards[0].listenPort = TestServer.freePort()
        m.update(new)
        #expect(await eventually(within: 10) { m.overall == .up && carriesData(new) })
        #expect(!carriesData(old))
        m.shutDown()
    }

    @Test func leftoverProcessIsCleanedUpAtLaunch() async throws {
        try await server.start()
        let store = TunnelStore(directory: server.path("data"))
        let crashed = TunnelManager(store: store, settings: server.settings())
        let t = server.tunnel()
        crashed.connect(t)
        #expect(await eventually(within: 10) { crashed.overall == .up })
        // A second launch reads what the first one left behind, with its ssh still running.
        let next = TunnelManager(store: store, settings: server.settings())
        #expect(await eventually(within: 10) { next.overall == .up })
        crashed.shutDown()
        #expect(await eventually(within: 10) { next.overall == .up && carriesData(t) })
        next.shutDown()
        #expect(store.load().open == [t.id])
        #expect(store.load().processes.isEmpty)
    }
}
