import SwiftUI

/// The icons a person can choose from. The raw value is the name of the picture in the app's resources.
enum IconTheme: String, CaseIterable, Identifiable {
    case nightExpress = "night-express"
    case grandPortal = "grand-portal"
    case metroGarden = "metro-garden"
    case halo
    case stainedGlass = "stained-glass"

    private static let key = "iconTheme"

    var id: Self { self }

    var title: String {
        switch self {
        case .nightExpress: "Night Express"
        case .grandPortal: "Grand Portal"
        case .metroGarden: "Métro Garden"
        case .halo: "Halo"
        case .stainedGlass: "Stained Glass"
        }
    }

    var style: String {
        switch self {
        case .nightExpress, .grandPortal: "Art Deco"
        case .metroGarden, .halo, .stainedGlass: "Art Nouveau"
        }
    }

    var image: NSImage? { Bundle.main.image(forResource: rawValue) }

    static var saved: IconTheme {
        UserDefaults.standard.string(forKey: key).flatMap(IconTheme.init) ?? .nightExpress
    }

    func save() { UserDefaults.standard.set(rawValue, forKey: Self.key) }

    /// Shows this icon in the Dock and the app switcher while the app runs. The icon in Finder
    /// stays the default one: changing it would alter the app on disk and break its signature.
    @MainActor func apply() {
        if let image { NSApp.applicationIconImage = image }
    }
}

struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Form {
            Section {
                Toggle("Open at login", isOn: Binding(get: { model.opensAtLogin }, set: { model.opensAtLogin = $0 }))
                Toggle(isOn: $model.checksForNewVersion) {
                    Text("Check for new versions")
                    Text("Asks GitHub once a day. You decide whether to download.")
                }
            }
            Section {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(IconTheme.allCases, content: choice)
                }
                .padding(.vertical, 4)
            } header: {
                Text("App icon")
            } footer: {
                Text("Shown in the Dock while \(AppModel.name) is open. Finder always shows Night Express.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 620)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func choice(_ theme: IconTheme) -> some View {
        let selected = model.iconTheme == theme
        return Button { model.iconTheme = theme } label: {
            VStack(spacing: 4) {
                Image(nsImage: theme.image ?? NSImage()).resizable().scaledToFit().frame(width: 96, height: 96)
                    .padding(2)
                    .overlay {
                        RoundedRectangle(cornerRadius: 20).strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 3)
                    }
                Text(theme.title).font(.callout).fontWeight(selected ? .semibold : .regular)
                Text(theme.style).font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(theme.title), \(theme.style)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
