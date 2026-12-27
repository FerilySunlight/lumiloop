import AVFoundation
import AppKit
import Testing
@testable import Lumiloop

@Test func aspectIsClassified() {
    #expect(AspectFilter.classify(width: 3840, height: 2160) == .standard)
    #expect(AspectFilter.classify(width: 1470, height: 956) == .standard)
    #expect(AspectFilter.classify(width: 1080, height: 1920) == .portrait)
    #expect(AspectFilter.classify(width: 3440, height: 1440) == .wide21)
    #expect(AspectFilter.classify(width: 5120, height: 1440) == .wide32)
}

@Test func pauseRules() {
    var s = EngineSettings()
    func why(paused: Bool = false, battery: Bool = false, percent: Int = 80, covered: Bool = false) -> PauseReason? {
        .resolve(userPaused: paused, asleep: false, onBattery: battery, percent: percent, covered: covered, settings: s)
    }
    #expect(why() == nil)
    #expect(why(paused: true, covered: true) == .user)
    #expect(why(battery: true) == nil)
    #expect(why(battery: true, percent: 15) == .lowBattery)
    #expect(why(percent: 15) == nil)
    #expect(why(covered: true) == .covered)
    s.pauseWhenCovered = false
    s.pauseOnBattery = true
    #expect(why(covered: true) == nil)
    #expect(why(battery: true) == .battery)
}

@Test func titlesAreReadable() {
    #expect(Library.title(fromFileName: "cyberpunk_neon") == "Cyberpunk neon")
    #expect(Library.title(fromFileName: "3D963E62-8B3B-477B-B7C3-126A85BC9986") == "Обои 3D96")
}

/// Временная папка с настоящими короткими видео.
private struct Sandbox: ~Copyable {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("mw-\(UUID().uuidString)")
    var paths: Paths { Paths(root: root) }

    func video(_ path: String, width: Int = 640, height: Int = 360, shade: UInt8 = 90) async throws -> URL {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let writer = try AVAssetWriter(url: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<6 {
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &buffer)
            CVPixelBufferLockBaseAddress(buffer!, [])
            memset(CVPixelBufferGetBaseAddress(buffer!)!, Int32(shade) + Int32(frame * 12), CVPixelBufferGetDataSize(buffer!))
            CVPixelBufferUnlockBaseAddress(buffer!, [])
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            adaptor.append(buffer!, withPresentationTime: CMTime(value: Int64(frame), timescale: 6))
        }
        input.markAsFinished()
        await writer.finishWriting()
        return url
    }

    deinit { try? FileManager.default.removeItem(at: root) }
}

@MainActor @Test func importKeepsSubfoldersAsCategories() async throws {
    let box = Sandbox()
    let loose = try await box.video("drop/neon.mp4")
    _ = try await box.video("drop/Аниме/miku.mp4", shade: 20)
    try Data("не видео".utf8).write(to: box.root.appendingPathComponent("drop/broken.mp4"))
    let library = Library(paths: box.paths)

    let first = await library.importVideos([box.root.appendingPathComponent("drop")], category: "Разное")
    #expect(first.added.count == 2 && first.failed == 1)
    #expect(Set(library.items.compactMap(\.fileName)) == ["Разное/neon.mp4", "Аниме/miku.mp4"])
    let again = await library.importVideos([loose], category: "Разное")
    #expect(again.added.isEmpty && again.duplicates == 1)

    let item = try #require(library.items.first { $0.title == "Neon" })
    #expect(item.width == 640 && item.height == 360)
    library.rename(item.id, to: " Неон ")
    library.toggleFavorite(item)
    let reopened = Library(paths: box.paths)
    #expect(reopened.local(item.id)?.title == "Неон")
    #expect(reopened.isFavorite(item.id))
}

@MainActor @Test func movingFilesKeepsIdentity() async throws {
    let box = Sandbox()
    let paths = box.paths
    _ = try await box.video("Videos/sea.mp4")
    let library = Library(paths: paths)
    await library.rescan()
    let id = try #require(library.items.first?.id)
    library.rename(id, to: "Море")

    // Переложили в Finder.
    let folder = paths.videos.appendingPathComponent("Природа")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try FileManager.default.moveItem(at: paths.videos.appendingPathComponent("sea.mp4"), to: folder.appendingPathComponent("sea.mp4"))
    await library.rescan()
    #expect(library.items.count == 1)
    #expect(library.local(id)?.title == "Море" && library.local(id)?.category == "Природа")

    // Сменили категорию в приложении: опустевшая папка исчезает.
    try library.setCategory(id, to: "../Океан/2")
    #expect(library.local(id)?.category == "-Океан-2")
    #expect(FileManager.default.fileExists(atPath: library.fileURL(for: library.local(id)!)!.path))
    #expect(!FileManager.default.fileExists(atPath: folder.path))
    try library.setCategory(id, to: "")
    #expect(library.local(id)?.fileName == "sea.mp4")

    try FileManager.default.removeItem(at: paths.videos.appendingPathComponent("sea.mp4"))
    await library.rescan()
    #expect(library.items.isEmpty)
}

@MainActor @Test func folderIsWatched() async throws {
    let box = Sandbox()
    let library = Library(paths: box.paths)
    library.watch()
    try await Task.sleep(for: .milliseconds(300))
    let made = try await box.video("made.mp4")
    try FileManager.default.copyItem(at: made, to: box.paths.videos.appendingPathComponent("fresh.mp4"))
    for _ in 0..<60 where library.items.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
    #expect(library.items.first?.fileName == "fresh.mp4")
}

@MainActor @Test func serverRoundTrip() async throws {
    let box = Sandbox()
    let paths = box.paths
    _ = try await box.video("Videos/Аниме/ночной girl & cat #1.mp4")
    let library = Library(paths: paths)
    await library.rescan()
    #expect(try await ServerCatalog.export(library.items, from: paths.videos) == 1)

    // Папка сервера и есть папка библиотеки, поэтому ссылки file:// ведут на те же файлы.
    let data = try Data(contentsOf: paths.videos.appendingPathComponent("catalog.json"))
    let remote = try #require(try ServerCatalog.parse(data, base: paths.videos).first)
    #expect(remote.category == "Аниме" && remote.width == 640 && remote.origin == .server)
    #expect(FileManager.default.fileExists(atPath: try #require(remote.thumbURL).path))
    #expect(library.onDisk(remote) != nil)

    let other = Library(paths: Paths(root: box.root.appendingPathComponent("other")))
    #expect(other.onDisk(remote) == nil)
    let temp = try await Downloader.download(try #require(remote.remoteURL)) { _ in }
    let saved = try await other.adopt(remote, tempFile: temp)
    #expect(saved.fileName == "Аниме/ночной girl & cat #1.mp4" && saved.id == remote.id)
    await other.rescan()
    #expect(other.items.count == 1 && other.onDisk(remote)?.origin == .server)
}

@Test func serverPathsStayInsideFolder() throws {
    func item(_ file: String) -> String {
        "{\"file\":\"\(file)\",\"title\":\"t\",\"width\":1,\"height\":1,\"bytes\":1,\"duration\":1,\"sound\":false,\"added\":\"2026-12-27T00:00:00Z\"}"
    }
    let files = ["ok/a b.mp4", "../secret.mp4", "/etc/a.mp4", "a/../../b.mp4", "script.sh"]
    let json = "{\"items\":[\(files.map(item).joined(separator: ","))]}"
    let base = try #require(ServerCatalog.baseURL(from: "example.com/walls/catalog.json"))
    #expect(base.absoluteString == "https://example.com/walls/")
    let items = try ServerCatalog.parse(Data(json.utf8), base: base)
    #expect(items.map { $0.remoteURL?.absoluteString } == ["https://example.com/walls/ok/a%20b.mp4"])
    #expect(ServerCatalog.baseURL(from: "file:///etc") == nil)
}

@MainActor @Test func trashIsReversible() async throws {
    let box = Sandbox()
    _ = try await box.video("Videos/bye-\(UUID().uuidString).mp4")
    let library = Library(paths: box.paths)
    await library.rescan()
    let item = try #require(library.items.first)
    let trashed = try #require(try library.moveToTrash(item))
    #expect(library.items.isEmpty && FileManager.default.fileExists(atPath: trashed.path))
    try FileManager.default.removeItem(at: trashed)
}

@Test func firstFrameKeepsFullSize() async throws {
    let box = Sandbox()
    let source = try await box.video("clip.mp4", width: 1280, height: 720)
    let target = box.root.appendingPathComponent("still.jpg")
    #expect(await SystemBackdrop.writeFirstFrame(of: source, to: target))
    let rep = try #require(NSBitmapImageRep(data: Data(contentsOf: target)))
    #expect(rep.pixelsWide == 1280 && rep.pixelsHigh == 720)
}

@Test func unicodeNamesMatchDisk() throws {
    let box = Sandbox()
    let folder = box.paths.videos
    for name in ["ночной.mp4".precomposedStringWithCanonicalMapping, "ёлка.mp4".decomposedStringWithCanonicalMapping] {
        let fd = open(folder.path + "/" + name, O_CREAT | O_WRONLY, 0o644)
        #expect(fd >= 0)
        close(fd)
        for form in [name.precomposedStringWithCanonicalMapping, name.decomposedStringWithCanonicalMapping] {
            #expect(Array(ServerCatalog.exactPath(form, in: folder).utf8) == Array(name.utf8))
        }
    }
    let url = try #require(URL(string: "https://a.b/")).appendingPathComponent("й.mp4".precomposedStringWithCanonicalMapping)
    let other = try #require(ServerCatalog.alternative(url))
    #expect(other.absoluteString == "https://a.b/%D0%B8%CC%86.mp4")
    #expect(ServerCatalog.alternative(other)?.absoluteString == "https://a.b/%D0%B9.mp4")
    #expect(ServerCatalog.alternative(try #require(URL(string: "https://a.b/x.mp4"))) == nil)
}

@Test func linksAreRecognised() {
    #expect(LinkDownloader.link(from: " https://x.com/a/status/1?s=20 \n")?.host == "x.com")
    #expect(LinkDownloader.link(from: "просто текст") == nil)
    #expect(LinkDownloader.link(from: "--exec=rm") == nil)
    #expect(LinkDownloader.link(from: "file:///etc/passwd") == nil)
    #expect(LinkDownloader.explain("WARNING: x\nERROR: Unsupported URL: https://a.b") == "yt-dlp не нашёл видео по этой ссылке")
}

@Test func rotationGoesInOrder() {
    var r = RotationSettings()
    let pool = ["a", "b", "c"]
    #expect(r.next(from: pool, current: ["a"]) == ["b"])
    #expect(r.next(from: pool, current: ["c"]) == ["a"])
    #expect(r.next(from: pool, current: ["чужие"]) == ["a"])
    #expect(r.next(from: pool, current: ["a", "b"]) == ["c", "a"])
    #expect(r.next(from: [], current: ["a"]) == ["a"])
}

@Test func shuffleShowsEverythingWithoutRepeats() {
    var r = RotationSettings()
    r.shuffle = true
    let pool = ["a", "b", "c", "d", "e"]
    var current = ["a"], shown: [String] = []
    for _ in 0..<200 {
        let next = r.next(from: pool, current: current)
        #expect(next.count == 1 && next != current)
        shown += next
        current = next
    }
    for id in pool { #expect((30...50).contains(shown.filter { $0 == id }.count)) }
    for _ in 0..<50 { #expect(Set(r.next(from: pool, current: ["a", "b"])).count == 2) }
    #expect(r.next(from: ["a"], current: ["a", "a"]) == ["a", "a"])
}

@MainActor @Test func rotatorChangesOnScheduleAndRemembers() async throws {
    let box = Sandbox()
    for name in ["one", "two", "three"] { _ = try await box.video("Videos/\(name).mp4") }
    let library = Library(paths: box.paths)
    await library.rescan()
    #expect(library.items.count == 3)
    let engine = Engine(library: library, paths: box.paths)
    let rotator = Rotator(engine: engine, library: library, paths: box.paths)
    rotator.setEnabled(true)
    #expect(rotator.pool.count == 3 && rotator.nextChange != nil)
    let id = library.items[0].id
    rotator.toggle(id)
    #expect(!rotator.pool.contains(id))
    let reopened = Rotator(engine: engine, library: library, paths: box.paths)
    #expect(reopened.settings == rotator.settings)
    rotator.toggle(library.items[1].id)
    #expect(rotator.nextChange == nil)
    for d in engine.displays { engine.clear(d.id) }
}
