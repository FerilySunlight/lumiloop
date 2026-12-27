import AppKit
import CryptoKit

/// Список обоев на своём сервере. Сервер — это любая папка, доступная по ссылке:
/// видео, обложки и файл catalog.json, который приложение создаёт само.
struct ServerCatalog: Codable, Sendable {
    struct Item: Codable, Sendable {
        var file: String
        var cover: String?
        var title: String
        var category: String?
        var width: Int
        var height: Int
        var bytes: Int64
        var duration: Double
        var sound: Bool
        var added: Date
    }

    static let fileName = "catalog.json"
    static let coversFolder = "_covers"
    var items: [Item]

    // MARK: Чтение

    /// «example.com/walls» → https://example.com/walls/
    static func baseURL(from text: String) -> URL? {
        var clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        if !clean.contains("://") { clean = "https://" + clean }
        if clean.hasSuffix("/" + fileName) { clean.removeLast(fileName.count) }
        if !clean.hasSuffix("/") { clean += "/" }
        guard let url = URL(string: clean), ["http", "https"].contains(url.scheme?.lowercased()), url.host != nil else { return nil }
        return url
    }

    static func load(_ base: URL) async throws -> [Wallpaper] {
        let request = URLRequest(url: base.appendingPathComponent(fileName), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        let data: Data, response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: request) } catch let e as URLError {
            switch e.code {
            case .cancelled: throw CancellationError()
            case .notConnectedToInternet: throw AppError("Нет подключения к интернету")
            case .appTransportSecurityRequiresSecureConnection: throw AppError("Для сервера в интернете нужен адрес с https")
            default: throw AppError("Сервер не отвечает")
            }
        }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 404 { throw AppError("По этому адресу нет файла \(fileName)") }
        guard code == 200 else { throw AppError("Сервер вернул ошибку \(code)") }
        return try parse(data, base: base)
    }

    static func parse(_ data: Data, base: URL) throws -> [Wallpaper] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let catalog = try? decoder.decode(ServerCatalog.self, from: data) else {
            throw AppError("Файл \(fileName) на сервере не читается")
        }
        return catalog.items.compactMap { item in
            guard let url = resolve(item.file, base: base),
                  Library.videoExtensions.contains(url.pathExtension.lowercased()) else { return nil }
            return Wallpaper(
                id: "server-" + item.file, title: item.title, origin: .server, category: item.category,
                remoteURL: url, thumbURL: item.cover.flatMap { resolve($0, base: base) },
                width: item.width, height: item.height, bytes: item.bytes, duration: item.duration,
                hasSound: item.sound, addedAt: item.added)
        }.sorted { $0.addedAt > $1.addedAt }
    }

    /// Пути в каталоге — только внутри папки сервера.
    private static func resolve(_ path: String, base: URL) -> URL? {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard !parts.isEmpty, !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else { return nil }
        return parts.reduce(base) { $0.appendingPathComponent(String($1)) }
    }

    /// Та же ссылка с другой записью букв вроде «й»: при загрузке на сервер имя могло её сменить.
    static func alternative(_ url: URL) -> URL? {
        guard let path = url.path(percentEncoded: true).removingPercentEncoding else { return nil }
        let composed = path.precomposedStringWithCanonicalMapping, decomposed = path.decomposedStringWithCanonicalMapping
        guard Array(composed.utf8) != Array(decomposed.utf8) else { return nil }
        let other = Array(path.utf8) == Array(composed.utf8) ? decomposed : composed
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        parts?.percentEncodedPath = other.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ""
        return parts?.url
    }

    // MARK: Подготовка папки

    /// Путь ровно в тех байтах, что на диске. macOS считает «й» одной и двумя буквами одинаково, а Linux нет.
    static func exactPath(_ path: String, in folder: URL) -> String {
        var current = folder.path, exact: [String] = []
        for part in path.split(separator: "/").map(String.init) {
            var name = part
            if let dir = opendir(current) {
                while let entry = readdir(dir) {
                    let real = withUnsafePointer(to: &entry.pointee.d_name) {
                        $0.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) { String(cString: $0) }
                    }
                    if real == part { name = real; break }
                }
                closedir(dir)
            }
            exact.append(name)
            current += "/" + name
        }
        return exact.joined(separator: "/")
    }

    /// Кладёт catalog.json и обложки рядом с видео. После этого папку можно целиком загрузить на сервер.
    static func export(_ wallpapers: [Wallpaper], from folder: URL) async throws -> Int {
        let covers = folder.appendingPathComponent(coversFolder, isDirectory: true)
        try FileManager.default.createDirectory(at: covers, withIntermediateDirectories: true)
        var items: [Item] = []
        for w in wallpapers {
            guard let file = w.fileName.map({ exactPath($0, in: folder) }) else { continue }
            // Имя обложки из латиницы: его точно не исказит ни один сервер.
            let cover = SHA256.hash(data: Data(file.precomposedStringWithCanonicalMapping.utf8))
                .prefix(12).map { String(format: "%02x", $0) }.joined() + ".jpg"
            var hasCover = false
            if let image = await Thumbnails.shared.image(id: w.id, file: folder.appendingPathComponent(file), remote: nil),
               let jpeg = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.85]) {
                try jpeg.write(to: covers.appendingPathComponent(cover), options: .atomic)
                hasCover = true
            }
            items.append(Item(file: file, cover: hasCover ? "\(coversFolder)/\(cover)" : nil, title: w.title, category: w.category,
                              width: w.width, height: w.height, bytes: w.bytes, duration: w.duration, sound: w.hasSound, added: w.addedAt))
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes, .sortedKeys]
        try encoder.encode(ServerCatalog(items: items)).write(to: folder.appendingPathComponent(fileName), options: .atomic)
        return items.count
    }
}
