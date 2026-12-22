import AppKit
import Network
import ServiceManagement
import TunnelCore

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Badger"

    /// What the editor sheet shows.
    struct Editing: Identifiable {
        let id = UUID()
        let tunnel: Tunnel
        let isNew: Bool
    }

    let manager: TunnelManager
    @Published var editing: Editing?
    @Published var askingToTrust: Tunnel?
    @Published var askingToDelete: Tunnel?
    @Published var loginItemError: String?

    /// A version newer than this one, once there is one.
    @Published private(set) var newVersion: String?

    @Published var checksForNewVersion = UserDefaults.standard.object(forKey: "checksForNewVersion") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(checksForNewVersion, forKey: "checksForNewVersion")
            watchForNewVersion()
        }
    }

    @Published var iconTheme = IconTheme.saved {
        didSet {
            iconTheme.save()
            iconTheme.apply()
        }
    }

    private let network = NWPathMonitor()

    private init() {
        let environment = ProcessInfo.processInfo.environment
        let directory = environment["BADGER_DATA_DIR"].map { URL(fileURLWithPath: $0) }
            ?? URL.applicationSupportDirectory.appendingPathComponent(Self.name)
        var settings = SSHSettings()
        if let config = environment["BADGER_SSH_CONFIG"] { settings.extraArguments = ["-F", config] }
        manager = TunnelManager(store: TunnelStore(directory: directory), settings: settings)
    }

    func newTunnel() {
        showWindow()
        editing = Editing(tunnel: Tunnel(), isNew: true)
    }

    func edit(_ tunnel: Tunnel) { editing = Editing(tunnel: tunnel, isNew: false) }

    func duplicate(_ tunnel: Tunnel) {
        var copy = tunnel
        copy.id = UUID()
        copy.name = "\(tunnel.displayName) copy"
        editing = Editing(tunnel: copy, isNew: true)
    }

    /// Set by the main window, because only a view can open a scene.
    var openWindow: () -> Void = {}

    func showWindow() {
        openWindow()
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Retry early when things change

    func watchNetworkAndSleep() {
        network.pathUpdateHandler = { path in
            guard path.status == .satisfied else { return }
            Task { @MainActor in AppModel.shared.manager.networkMayBeBack() }
        }
        network.start(queue: .main)
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { AppModel.shared.manager.networkMayBeBack() }
        }
    }

    // MARK: - New versions

    private var versionTask: Task<Void, Never>?

    /// Looks now and then every day. After a failed look, such as without a network, tries again in an hour.
    func watchForNewVersion() {
        versionTask?.cancel()
        guard checksForNewVersion else { newVersion = nil; return }
        let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let feed = ProcessInfo.processInfo.environment["BADGER_RELEASE_FEED"].flatMap(URL.init) ?? Release.feed
        versionTask = Task { [weak self] in
            while !Task.isCancelled {
                let latest = await Release.latestVersion(from: feed)
                guard !Task.isCancelled else { return }
                if let latest { self?.newVersion = Release.isNewer(latest, than: current) ? latest : nil }
                try? await Task.sleep(for: .seconds(latest == nil ? 3600 : 86400))
            }
        }
    }

    // MARK: - Open at login

    var opensAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            objectWillChange.send()
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                loginItemError = error.localizedDescription
                showWindow()
            }
        }
    }
}

extension OverallState {
    var text: String {
        switch self {
        case .off: "No tunnels open"
        case .connecting: "Connecting"
        case .up: "All tunnels up"
        case .down: "A tunnel is down"
        }
    }
}
