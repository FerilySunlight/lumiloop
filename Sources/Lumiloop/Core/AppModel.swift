import AppKit
import Combine
import ServiceManagement
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    let paths: Paths
    let library: Library
    let engine: Engine
    let rotator: Rotator

    // Список
    @Published var section: Section = .library { didSet { if section != oldValue { category = nil; sectionChanged() } } }
    @Published var search = ""
    @Published var category: String?
    @Published var aspect: AspectFilter = .any
    @Published var only4K = false
    @Published var onlySound = false

    // Сервер
    @Published private(set) var serverURL: URL?
    @Published private(set) var serverItems: [Wallpaper] = []
    @Published private(set) var isLoading = false
    @Published private(set) var loadError: String?

    // Выбор
    @Published var selected: Wallpaper?
    @Published var selectedDisplay = ""
    @Published private(set) var downloads: [String: Double] = [:]
    @Published private(set) var mood = Mood()

    // Скачивание по ссылке
    struct LinkJob: Identifiable, Equatable {
        let id = UUID()
        let link: URL
        let category: String?
        var stage: LinkDownloader.Stage = .starting
        var error: String?
    }
    @Published private(set) var linkJobs: [LinkJob] = []
    private var linkTasks: [UUID: Task<Void, Never>] = [:]

    // Окно
    @Published var showSettings = false
    @Published private(set) var toast: String?
    @Published private(set) var importStatus: String?
    @Published private(set) var launchAtLogin = false

    private var serverFile: URL { paths.support.appendingPathComponent("server.json") }
    private var loadTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var downloadTasks: [String: Task<Void, Never>] = [:]
    private var moodID: String?
    private var bag: Set<AnyCancellable> = []

    init(paths: Paths = .standard) {
        self.paths = paths
        library = Library(paths: paths)
        engine = Engine(library: library, paths: paths)
        rotator = Rotator(engine: engine, library: library, paths: paths)
        serverURL = JSONFile.read([String].self, from: paths.support.appendingPathComponent("server.json"))?.first
            .flatMap(ServerCatalog.baseURL)
        launchAtLogin = SMAppService.mainApp.status == .enabled

        library.objectWillChange.merge(with: engine.objectWillChange, rotator.objectWillChange).receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.objectWillChange.send()
                self?.follow()
            }.store(in: &bag)
        follow()
        library.watch()
        enableLaunchAtLoginOnce()
    }

    /// Чтобы обои возвращались после включения Mac. Один раз: если автозапуск потом выключат, не спорим.
    private func enableLaunchAtLoginOnce() {
        let marker = paths.support.appendingPathComponent("autostart-set")
        guard ProcessInfo.processInfo.environment["LUMILOOP_HOME"] == nil,
              Bundle.main.bundleIdentifier == "io.github.grazysmash.lumiloop",
              !FileManager.default.fileExists(atPath: marker.path) else { return }
        try? Data().write(to: marker)
        if !launchAtLogin { setLaunchAtLogin(true) }
    }

    // MARK: Что показывать

    /// Всё в текущем разделе, до фильтров.
    private var source: [Wallpaper] {
        switch section {
        case .library, .rotation: return library.items
        case .favorites: return library.favorites.map { library.local($0.id) ?? $0 }
        case .server: return serverItems
        }
    }

    var categories: [String] {
        Set(source.compactMap(\.category)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    var hasFilters: Bool { !search.isEmpty || category != nil || aspect != .any || only4K || onlySound }

    var visible: [Wallpaper] {
        let text = search.trimmingCharacters(in: .whitespaces)
        return source.filter { w in
            (category == nil || w.category == category) && aspect.matches(w)
                && (!only4K || w.qualityBadge == "4K") && (!onlySound || w.hasSound)
                && (text.isEmpty || w.title.localizedCaseInsensitiveContains(text)
                    || (w.category ?? "").localizedCaseInsensitiveContains(text))
        }
    }

    func resetFilters() {
        search = ""; category = nil; aspect = .any; only4K = false; onlySound = false
    }

    var display: Display? { engine.displays.first { $0.id == selectedDisplay } ?? engine.displays.first }

    func resolved(_ item: Wallpaper) -> Wallpaper { library.onDisk(item) ?? item }

    // MARK: Сервер

    private func sectionChanged() {
        if section == .server { reloadServer() }
    }

    func reloadServer() {
        loadTask?.cancel()
        loadError = nil
        guard let serverURL else { serverItems = []; isLoading = false; return }
        isLoading = true
        loadTask = Task {
            do {
                let items = try await ServerCatalog.load(serverURL)
                guard !Task.isCancelled else { return }
                serverItems = items
            } catch {
                guard !Task.isCancelled else { return }
                if serverItems.isEmpty { loadError = error.localizedDescription } else { say(error.localizedDescription) }
            }
            isLoading = false
        }
    }

    /// Проверяет адрес и сохраняет, только если каталог там есть. Возвращает текст ошибки.
    func connectServer(_ text: String) async -> String? {
        guard let url = ServerCatalog.baseURL(from: text) else { return "Это не похоже на адрес сайта" }
        do { serverItems = try await ServerCatalog.load(url) } catch { return error.localizedDescription }
        serverURL = url
        loadError = nil
        JSONFile.write([url.absoluteString], to: serverFile)
        return nil
    }

    func disconnectServer() {
        loadTask?.cancel()
        serverURL = nil
        serverItems = []
        isLoading = false
        loadError = nil
        try? FileManager.default.removeItem(at: serverFile)
    }

    func prepareForServer() {
        Task {
            await library.rescan()
            do {
                let count = try await ServerCatalog.export(library.items, from: paths.videos)
                say("Готово, обоев в каталоге: \(count)")
                NSWorkspace.shared.open(paths.videos)
            } catch { say("Не удалось записать каталог") }
        }
    }

    func setCategory(_ item: Wallpaper, to name: String) {
        do { try library.setCategory(item.id, to: name) } catch { say("Не удалось переложить файл") }
    }

    // MARK: Действия

    func apply(_ item: Wallpaper, everywhere: Bool = false) {
        let targets = everywhere ? engine.displays.map(\.id) : [display?.id].compactMap { $0 }
        if let local = library.onDisk(item) {
            engine.apply(local, to: targets)
            rotator.restartClock()
        } else {
            download(item) { [weak self] saved in
                self?.engine.apply(saved, to: targets)
                self?.rotator.restartClock()
            }
        }
    }

    func download(_ item: Wallpaper, then: ((Wallpaper) -> Void)? = nil) {
        guard downloads[item.id] == nil, let url = item.remoteURL else { return }
        downloads[item.id] = 0
        downloadTasks[item.id] = Task { [weak self] in
            guard let self else { return }
            defer { downloads[item.id] = nil; downloadTasks[item.id] = nil }
            do {
                let report: @Sendable (Double) -> Void = { value in
                    Task { @MainActor in
                        guard let old = self.downloads[item.id], value - old >= 0.01 else { return }
                        self.downloads[item.id] = value
                    }
                }
                let temp: URL
                do { temp = try await Downloader.download(url, progress: report) } catch let error as AppError {
                    guard error.httpCode == 404, let other = ServerCatalog.alternative(url) else { throw error }
                    temp = try await Downloader.download(other, progress: report)
                }
                let saved = try await library.adopt(item, tempFile: temp)
                if let then { then(saved) } else { say("Скачано: \(saved.title)") }
            } catch is CancellationError {
            } catch { say(error.localizedDescription) }
        }
    }

    func cancelDownload(_ id: String) { downloadTasks[id]?.cancel() }

    func delete(_ item: Wallpaper) {
        do {
            if rotator.settings.ids.contains(item.id) { rotator.toggle(item.id) }
            // Удаляем то, что сейчас на столе, — автосмена сразу ставит другое.
            if rotator.settings.enabled, rotator.canRotate, engine.settings.assignments.values.contains(item.id) { rotator.advance() }
            engine.forget(item.id)
            try library.moveToTrash(item)
            if selected?.id == item.id && item.origin == .imported { selected = nil }
            say("Файл в Корзине")
        } catch { say("Не удалось удалить файл") }
    }

    func importVideos(_ urls: [URL]) {
        guard importStatus == nil, !urls.isEmpty else { return }
        importStatus = "Смотрю файлы…"
        // Открыта категория — новые видео попадут в неё.
        let target = section == .library ? category : nil
        Task {
            let result = await library.importVideos(urls, category: target) { [weak self] done, total in
                self?.importStatus = "Копирую \(done) из \(total)"
            }
            importStatus = nil
            if let first = result.added.first {
                section = .library
                selected = first
            }
            var parts = ["Добавлено: \(result.added.count)"]
            if result.duplicates > 0 { parts.append("уже были: \(result.duplicates)") }
            if result.failed > 0 { parts.append("не подошли: \(result.failed)") }
            say(parts.joined(separator: ", "))
        }
    }

    /// Скачивает видео по ссылке в папку с обоями. false — это не ссылка.
    @discardableResult
    func downloadLink(_ text: String) -> Bool {
        guard let link = LinkDownloader.link(from: text) else { return false }
        section = .library
        guard !linkJobs.contains(where: { $0.link == link && $0.error == nil }) else { return true }
        linkJobs.removeAll { $0.link == link }
        let job = LinkJob(link: link, category: category)
        linkJobs.append(job)
        linkTasks[job.id] = Task {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("mw-\(job.id.uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: folder); linkTasks[job.id] = nil }
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let file = try await LinkDownloader.download(link, to: folder) { stage in
                    Task { @MainActor in self.updateJob(job.id) { $0.stage = stage } }
                }
                let result = await library.importVideos([file], category: job.category)
                linkJobs.removeAll { $0.id == job.id }
                if let item = result.added.first {
                    selected = item
                    say("Скачано: \(item.title)")
                } else { say(result.duplicates > 0 ? "Это видео уже есть в папке" : "Не удалось сохранить видео") }
            } catch is CancellationError {
                linkJobs.removeAll { $0.id == job.id }
            } catch { updateJob(job.id) { $0.error = error.localizedDescription } }
        }
        return true
    }

    private func updateJob(_ id: UUID, _ change: (inout LinkJob) -> Void) {
        guard let i = linkJobs.firstIndex(where: { $0.id == id }) else { return }
        change(&linkJobs[i])
    }

    /// Останавливает загрузку или убирает строку с ошибкой.
    func dismissLink(_ id: UUID) {
        linkTasks[id]?.cancel()
        linkJobs.removeAll { $0.id == id }
    }

    func chooseVideos() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = [.mpeg4Movie, .quickTimeMovie, .movie]
        panel.message = "Выбери видео MP4, MOV, M4V или папку с ними"
        panel.prompt = "Добавить"
        if panel.runModal() == .OK { importVideos(panel.urls) }
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch { say("macOS не дала изменить автозапуск") }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func say(_ text: String) {
        toast = text
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { toast = nil }
        }
    }

    // MARK: Настроение окна

    private func follow() {
        if display?.id != selectedDisplay, let first = engine.displays.first { selectedDisplay = first.id }
        guard let item = display.flatMap({ engine.wallpaper(on: $0.id) }), item.id != moodID else { return }
        moodID = item.id
        Task {
            guard let image = await Thumbnails.shared.image(id: item.id, file: library.fileURL(for: item), remote: nil),
                  moodID == item.id else { return }
            withAnimation(.easeInOut(duration: 0.6)) { mood = Mood.from(image) }
        }
    }

    func displayPicked(_ id: String) {
        selectedDisplay = id
        follow()
    }
}
