import Foundation

/// Где приложение хранит данные. LUMILOOP_HOME переносит всё в другую папку — для проверок.
struct Paths: Sendable {
    let videos: URL
    let support: URL
    let cache: URL

    static let standard: Paths = {
        if let custom = ProcessInfo.processInfo.environment["LUMILOOP_HOME"], !custom.isEmpty {
            return Paths(root: URL(fileURLWithPath: custom, isDirectory: true))
        }
        let fm = FileManager.default
        return Paths(
            videos: fm.homeDirectoryForCurrentUser.appendingPathComponent("Movies/Wallpapers", isDirectory: true),
            support: fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Lumiloop", isDirectory: true),
            cache: fm.urls(for: .cachesDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Lumiloop", isDirectory: true)
        )
    }()

    init(videos: URL, support: URL, cache: URL) {
        self.videos = videos
        self.support = support
        self.cache = cache
        for dir in [videos, support, cache] {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    init(root: URL) {
        self.init(videos: root.appendingPathComponent("Videos", isDirectory: true),
                  support: root.appendingPathComponent("Support", isDirectory: true),
                  cache: root.appendingPathComponent("Cache", isDirectory: true))
    }
}

enum JSONFile {
    static func read<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    static func write<T: Encodable>(_ value: T, to url: URL, isPrivate: Bool = false) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: url, options: .atomic)
        if isPrivate {
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
    }
}
