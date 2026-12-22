import Foundation

/// Everything that is kept between launches.
public struct StoredTunnels: Codable, Equatable, Sendable {
    public var saved: [Tunnel] = []
    /// Most recently used first.
    public var recent: [Tunnel] = []
    /// Tunnels that were open, to open again at the next launch.
    public var open: [UUID] = []
    /// ssh processes this app started, by process id, with their exact command line.
    public var processes: [String: String] = [:]

    public init() {}
}

public struct TunnelStore: Sendable {
    public let file: URL

    public init(directory: URL) {
        file = directory.appendingPathComponent("tunnels.json")
    }

    public func load() -> StoredTunnels {
        guard let data = try? Data(contentsOf: file) else { return StoredTunnels() }
        if let stored = try? JSONDecoder().decode(StoredTunnels.self, from: data) { return stored }
        // Keep an unreadable file for rescue instead of overwriting it.
        let aside = file.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970)).json")
        try? FileManager.default.moveItem(at: file, to: aside)
        return StoredTunnels()
    }

    public func save(_ stored: StoredTunnels) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(stored).write(to: file, options: .atomic)
    }
}

/// Finds ssh processes that outlived a crash of the app. They would keep the ports busy.
enum LeftoverProcesses {
    static func commandLine(of pid: Int32) -> String? {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-ww", "-o", "command=", "-p", String(pid)]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// Ends the recorded processes, but only where the command line still matches: ids get reused.
    static func end(_ recorded: [String: String]) {
        for (id, command) in recorded {
            guard let pid = Int32(id), pid > 1, commandLine(of: pid) == command else { continue }
            kill(pid, SIGTERM)
        }
    }
}
