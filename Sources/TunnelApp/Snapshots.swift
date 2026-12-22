#if DEBUG
import SwiftUI
import TunnelCore

/// Debug builds started with BADGER_SNAPSHOT_DIR save pictures of the interface there and quit.
@MainActor
enum Snapshots {
    static func takeIfAsked() {
        guard let path = ProcessInfo.processInfo.environment["BADGER_SNAPSHOT_DIR"] else { return }
        let directory = URL(fileURLWithPath: path)
        Task {
            try? await Task.sleep(for: .seconds(4))
            save(NSApp.windows.first { $0.identifier?.rawValue == "main" }, to: directory.appendingPathComponent("window.png"))
            let model = AppModel.shared
            model.editing = .init(tunnel: model.manager.saved.first ?? Tunnel(), isNew: false)
            try? await Task.sleep(for: .seconds(1.5))
            save(NSApp.windows.first { $0.isSheet }, to: directory.appendingPathComponent("editor.png"))
            model.editing = nil
            try? await Task.sleep(for: .seconds(1))

            // Closing the window must leave the app running, and it must be possible to open it again.
            let main = { NSApp.windows.first { $0.identifier?.rawValue == "main" && $0.isVisible } }
            main()?.close()
            try? await Task.sleep(for: .seconds(1))
            let closed = main() == nil
            model.showWindow()
            try? await Task.sleep(for: .seconds(1))
            print("window closed: \(closed), tunnels still up: \(model.manager.upCount), window reopened: \(main() != nil)")
            // Goes through the same property as a click, so the choice is saved for the next launch too.
            if let pick = ProcessInfo.processInfo.environment["BADGER_PICK_ICON"].flatMap(IconTheme.init) { model.iconTheme = pick }
            let settings = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model)))
            settings.makeKeyAndOrderFront(nil)
            try? await Task.sleep(for: .seconds(1))
            save(settings, to: directory.appendingPathComponent("settings.png"))
            let icon = NSApp.applicationIconImage.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))
            try? icon?.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent("dock.png"))

            for state in [OverallState.off, .connecting, .up, .down] {
                let icon = Image(nsImage: StatusIcon.image(for: state)).padding(4).background(.white)
                let renderer = ImageRenderer(content: icon)
                renderer.scale = 8
                if let image = renderer.cgImage {
                    try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
                        .write(to: directory.appendingPathComponent("icon-\(state).png"))
                }
            }
            NSApp.terminate(nil)
        }
    }

    private static func save(_ window: NSWindow?, to file: URL) {
        guard let view = window?.contentView?.superview ?? window?.contentView,
              let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: file)
    }
}
#endif
