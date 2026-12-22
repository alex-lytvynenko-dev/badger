import SwiftUI
import TunnelCore

@main
struct BadgerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @ObservedObject private var model = AppModel.shared
    @ObservedObject private var manager = AppModel.shared.manager

    var body: some Scene {
        Window(AppModel.name, id: "main") {
            MainWindow(model: model, manager: manager)
        }
        .defaultSize(width: 620, height: 520)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Tunnel…") { model.newTunnel() }.keyboardShortcut("n")
            }
            CommandMenu("Tunnels") {
                Button("Reconnect All") { manager.reconnectAll() }
                    .keyboardShortcut("r")
                    .disabled(manager.activeCount == 0)
            }
        }

        Settings {
            SettingsView(model: model)
        }

        MenuBarExtra {
            MenuBarMenu(model: model, manager: manager)
        } label: {
            Image(nsImage: StatusIcon.image(for: manager.overall))
                .accessibilityLabel("\(AppModel.name): \(manager.overall.text)")
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        AppModel.shared.iconTheme.apply()
        AppModel.shared.watchNetworkAndSleep()
        AppModel.shared.watchForNewVersion()
        #if DEBUG
        Snapshots.takeIfAsked()
        #endif
    }

    /// Closing the window leaves the tunnels open. The menu bar icon stays.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        AppModel.shared.manager.shutDown()
    }
}
