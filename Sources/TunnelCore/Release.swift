import Foundation

/// Looks up the newest version on GitHub. Nothing about the person or the tunnels is sent.
public enum Release {
    public static let page = URL(string: "https://github.com/alex-lytvynenko-dev/badger/releases/latest")!
    public static let feed = URL(string: "https://api.github.com/repos/alex-lytvynenko-dev/badger/releases/latest")!

    /// The newest version, such as "1.0.1", or nil if it can't be found out right now.
    public static func latestVersion(from feed: URL = feed) async -> String? {
        var request = URLRequest(url: feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        return version(in: data)
    }

    static func version(in data: Data) -> String? {
        struct Answer: Decodable { let tag_name: String }
        guard let tag = try? JSONDecoder().decode(Answer.self, from: data).tag_name else { return nil }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        return numbers(version) == nil ? nil : version
    }

    public static func isNewer(_ version: String, than current: String) -> Bool {
        guard var a = numbers(version), var b = numbers(current) else { return false }
        while a.count < b.count { a.append(0) }
        while b.count < a.count { b.append(0) }
        return b.lexicographicallyPrecedes(a)
    }

    private static func numbers(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        return parts.contains(nil) ? nil : parts.compactMap { $0 }
    }
}
