import AVFoundation
import Foundation

/// Видео на диске и избранное.
@MainActor
final class Library: ObservableObject {
    @Published private(set) var items: [Wallpaper] = []
    @Published private(set) var favorites: [Wallpaper] = []

    nonisolated static let videoExtensions: Set<String> = ["mp4", "mov", "m4v"]

    let paths: Paths
    private var indexURL: URL { paths.support.appendingPathComponent("library.json") }
    private var favoritesURL: URL { paths.support.appendingPathComponent("favorites.json") }
    private var isScanning = false
    private var scanAgain = false
    private var watcher: FolderWatcher?

    init(paths: Paths) {
        self.paths = paths
        items = (JSONFile.read([Wallpaper].self, from: indexURL) ?? []).filter { item in
            fileURL(for: item).map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        }
        favorites = JSONFile.read([Wallpaper].self, from: favoritesURL) ?? []
    }

    /// Следит за папкой: положил файл в Finder — он сразу появился в приложении.
    func watch() {
        watcher = FolderWatcher(paths.videos) { [weak self] in Task { await self?.rescan() } }
        Task { await rescan() }
    }

    func fileURL(for item: Wallpaper) -> URL? {
        item.fileName.map { paths.videos.appendingPathComponent($0) }
    }

    /// Версия обоев с диска, если они уже скачаны.
    func local(_ id: String) -> Wallpaper? { items.first { $0.id == id } }

    /// То же для обоев с сервера: файл мог попасть в папку и без скачивания.
    func onDisk(_ item: Wallpaper) -> Wallpaper? {
        if let same = local(item.id) { return same }
        guard item.origin == .server else { return nil }
        return items.first { "server-" + ($0.fileName ?? "") == item.id && $0.bytes == item.bytes }
    }

    // MARK: Сканирование

    /// Сверяет список с папкой: подхватывает новые файлы, переносы между подпапками и удаления.
    func rescan() async {
        guard !isScanning else { scanAgain = true; return }
        isScanning = true
        repeat {
            scanAgain = false
            await scanOnce()
        } while scanAgain
        isScanning = false
    }

    private func scanOnce() async {
        let root = paths.videos
        let files = await Task.detached { Self.videoFiles(in: root, recursive: true) }.value
        let onDisk = Set(files.map { Self.relativePath($0, in: root) })
        let known = Set(items.compactMap(\.fileName))
        let fresh = files.filter { !known.contains(Self.relativePath($0, in: root)) }

        var found: [Wallpaper] = []
        if !fresh.isEmpty {
            // Файл ещё может копироваться: берём только те, что за секунду не выросли.
            let before = fresh.map(Self.size)
            try? await Task.sleep(for: .seconds(1))
            for (file, old) in zip(fresh, before) {
                guard Self.size(file) == old else { scanAgain = true; continue }
                if let item = await Self.describe(file, in: root) { found.append(item) }
            }
        }

        // Пока читали файлы, список мог измениться, поэтому дальше работаем с текущим.
        var next = items
        for item in found where !next.contains(where: { $0.fileName == item.fileName }) {
            let name = (item.fileName! as NSString).lastPathComponent
            // Файл переложили в другую подпапку: сохраняем название, избранное и установку на стол.
            if let i = next.firstIndex(where: {
                guard let old = $0.fileName else { return false }
                return !onDisk.contains(old) && $0.bytes == item.bytes && (old as NSString).lastPathComponent == name
            }) {
                next[i].fileName = item.fileName
                next[i].category = item.category
            } else {
                next.append(item)
            }
        }
        next.removeAll { item in
            guard let url = fileURL(for: item) else { return true }
            return !FileManager.default.fileExists(atPath: url.path)
        }
        for i in next.indices { next[i].category = Self.category(of: next[i].fileName ?? "") }
        next.sort { $0.addedAt > $1.addedAt }
        if next != items { items = next; save() }
    }

    nonisolated static func relativePath(_ file: URL, in root: URL) -> String {
        let base = root.resolvingSymlinksInPath().path + "/", path = file.resolvingSymlinksInPath().path
        return path.hasPrefix(base) ? String(path.dropFirst(base.count)) : file.lastPathComponent
    }

    nonisolated static func category(of relativePath: String) -> String? {
        let parts = relativePath.split(separator: "/")
        return parts.count > 1 ? String(parts[0]) : nil
    }

    private nonisolated static func size(_ file: URL) -> Int64 {
        let attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
        return (attributes?[.size] as? NSNumber)?.int64Value ?? 0
    }

    nonisolated static func videoFiles(in folder: URL, recursive: Bool) -> [URL] {
        var options: FileManager.DirectoryEnumerationOptions = [.skipsHiddenFiles, .skipsPackageDescendants]
        if !recursive { options.insert(.skipsSubdirectoryDescendants) }
        guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil, options: options)
        else { return [] }
        return walker.compactMap { $0 as? URL }
            .filter { videoExtensions.contains($0.pathExtension.lowercased()) }
    }

    /// Читает параметры видео. nil — файл не воспроизводится.
    nonisolated static func describe(_ file: URL, in root: URL) async -> Wallpaper? {
        let asset = AVURLAsset(url: file)
        guard let playable = try? await asset.load(.isPlayable), playable,
              let track = try? await asset.loadTracks(withMediaType: .video).first,
              let (size, transform) = try? await track.load(.naturalSize, .preferredTransform)
        else { return nil }
        let duration = (try? await asset.load(.duration).seconds) ?? 0
        let audio = (try? await asset.loadTracks(withMediaType: .audio)) ?? []
        let real = size.applying(transform)
        let values = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let path = relativePath(file, in: root)
        return Wallpaper(
            id: "file-" + path,
            title: title(fromFileName: file.deletingPathExtension().lastPathComponent),
            origin: .imported,
            fileName: path,
            category: category(of: path),
            width: Int(abs(real.width).rounded()),
            height: Int(abs(real.height).rounded()),
            bytes: Int64(values?.fileSize ?? 0),
            duration: duration.isFinite ? duration : 0,
            hasSound: !audio.isEmpty,
            addedAt: values?.contentModificationDate ?? Date()
        )
    }

    nonisolated static func title(fromFileName name: String) -> String {
        if UUID(uuidString: name) != nil { return "Обои \(name.prefix(4))" }
        let clean = name.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
            .trimmingCharacters(in: .whitespaces)
        guard let first = clean.first else { return "Без названия" }
        return first.uppercased() + clean.dropFirst()
    }

    // MARK: Импорт

    struct ImportResult {
        var added: [Wallpaper] = []
        var duplicates = 0
        var failed = 0
    }

    /// Копирует видео (файлы или целые папки) в библиотеку. Оригиналы не трогает.
    func importVideos(_ urls: [URL], category: String? = nil, progress: (Int, Int) -> Void = { _, _ in }) async -> ImportResult {
        var result = ImportResult()
        var files: [(url: URL, category: String?)] = []
        for url in urls {
            var isDir: ObjCBool = false
            FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
            if isDir.boolValue {
                // Подпапки внутри добавленной папки становятся категориями.
                let inside = await Task.detached { Self.videoFiles(in: url, recursive: true) }.value
                files += inside.map { ($0, Self.category(of: Self.relativePath($0, in: url)) ?? category) }
            } else if Self.videoExtensions.contains(url.pathExtension.lowercased()) {
                files.append((url, category))
            } else {
                result.failed += 1
            }
        }
        for (i, entry) in files.enumerated() {
            let file = entry.url
            progress(i + 1, files.count)
            let root = paths.videos, folder = folder(for: entry.category)
            let outcome = await Task.detached { await Self.copyIn(file, to: folder, root: root) }.value
            switch outcome {
            case .added(var item):
                item.addedAt = Date()
                items.removeAll { $0.fileName == item.fileName }
                items.insert(item, at: 0)
                result.added.append(item)
            case .duplicate: result.duplicates += 1
            case .failed: result.failed += 1
            }
        }
        save()
        return result
    }

    private enum CopyOutcome { case added(Wallpaper), duplicate, failed }

    private nonisolated static func copyIn(_ file: URL, to folder: URL, root: URL) async -> CopyOutcome {
        let fm = FileManager.default
        // Перетащили файл прямо из папки библиотеки: он уже на месте.
        if file.resolvingSymlinksInPath().path.hasPrefix(root.resolvingSymlinksInPath().path + "/") { return .duplicate }
        guard await describe(file, in: root) != nil else { return .failed }
        let stem = file.deletingPathExtension().lastPathComponent
        let ext = file.pathExtension
        var target = folder.appendingPathComponent(file.lastPathComponent)
        var n = 2
        while fm.fileExists(atPath: target.path) {
            if fm.contentsEqual(atPath: file.path, andPath: target.path) { return .duplicate }
            target = folder.appendingPathComponent("\(stem) \(n).\(ext)")
            n += 1
        }
        do { try fm.copyItem(at: file, to: target) } catch { return .failed }
        guard let item = await describe(target, in: root) else { return .failed }
        return .added(item)
    }

    /// Переносит скачанный с сервера временный файл в библиотеку, в подпапку его категории.
    func adopt(_ item: Wallpaper, tempFile: URL) async throws -> Wallpaper {
        let name = item.remoteURL?.lastPathComponent ?? "video.mp4"
        guard Self.videoExtensions.contains((name as NSString).pathExtension.lowercased()) else {
            throw AppError("Сервер отдал не видео")
        }
        let target = Self.freeURL(for: Self.cleanName(name) ?? "video.mp4", in: folder(for: item.category))
        try FileManager.default.moveItem(at: tempFile, to: target)
        guard var saved = await Self.describe(target, in: paths.videos) else {
            try? FileManager.default.removeItem(at: target)
            throw AppError("Скачанный файл не воспроизводится")
        }
        saved.id = item.id
        saved.title = item.title
        saved.origin = .server
        saved.remoteURL = item.remoteURL
        saved.thumbURL = item.thumbURL
        saved.addedAt = Date()
        items.removeAll { $0.id == saved.id || $0.fileName == saved.fileName }
        items.insert(saved, at: 0)
        save()
        return saved
    }

    // MARK: Категории

    /// Имя, пригодное для файла или папки. nil — после очистки ничего не осталось.
    nonisolated static func cleanName(_ name: String) -> String? {
        var clean = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while clean.hasPrefix(".") { clean.removeFirst() }
        return clean.isEmpty ? nil : String(clean.prefix(120))
    }

    private func folder(for category: String?) -> URL {
        guard let name = category.flatMap(Self.cleanName) else { return paths.videos }
        let folder = paths.videos.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private nonisolated static func freeURL(for name: String, in folder: URL) -> URL {
        let stem = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        var url = folder.appendingPathComponent(name), n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(stem) \(n).\(ext)")
            n += 1
        }
        return url
    }

    /// Перекладывает файл в подпапку категории. Пустое имя возвращает его в корень.
    func setCategory(_ id: String, to name: String) throws {
        guard let i = items.firstIndex(where: { $0.id == id }), let from = fileURL(for: items[i]) else { return }
        let category = Self.cleanName(name)
        guard category != items[i].category else { return }
        let target = Self.freeURL(for: from.lastPathComponent, in: folder(for: category))
        try FileManager.default.moveItem(at: from, to: target)
        items[i].fileName = Self.relativePath(target, in: paths.videos)
        items[i].category = category
        save()
        // Опустевшую подпапку убираем; rmdir не тронет папку, где что-то осталось.
        let old = from.deletingLastPathComponent()
        if old.standardizedFileURL != paths.videos.standardizedFileURL { rmdir(old.path) }
    }

    func rename(_ id: String, to title: String) {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        if let i = items.firstIndex(where: { $0.id == id }), items[i].title != clean {
            items[i].title = clean
            save()
        }
        if let i = favorites.firstIndex(where: { $0.id == id }), favorites[i].title != clean {
            favorites[i].title = clean
            JSONFile.write(favorites, to: favoritesURL)
        }
    }

    /// Убирает файл в Корзину, откуда его можно вернуть.
    @discardableResult
    func moveToTrash(_ item: Wallpaper) throws -> URL? {
        guard let url = fileURL(for: item) else { return nil }
        var trashed: NSURL?
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.trashItem(at: url, resultingItemURL: &trashed)
        }
        items.removeAll { $0.id == item.id }
        if item.origin == .imported {
            favorites.removeAll { $0.id == item.id }
            JSONFile.write(favorites, to: favoritesURL)
        }
        save()
        return trashed as URL?
    }

    // MARK: Избранное

    func isFavorite(_ id: String) -> Bool { favorites.contains { $0.id == id } }

    func toggleFavorite(_ item: Wallpaper) {
        if isFavorite(item.id) {
            favorites.removeAll { $0.id == item.id }
        } else {
            var copy = item
            if copy.origin != .imported { copy.fileName = nil }
            favorites.insert(copy, at: 0)
        }
        JSONFile.write(favorites, to: favoritesURL)
    }

    private func save() { JSONFile.write(items, to: indexURL) }
}
