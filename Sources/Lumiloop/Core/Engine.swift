import AppKit
import AVFoundation
import Combine

struct EngineSettings: Codable, Equatable {
    var pauseOnBattery = false
    var pauseOnLowBattery = true
    var pauseWhenCovered = true
    var muted = true
    var volume: Float = 0.5
    /// UUID дисплея → id обоев.
    var assignments: [String: String] = [:]
}

enum PauseReason: Equatable {
    case user, asleep, battery, lowBattery, covered

    var text: String {
        switch self {
        case .user: return "На паузе"
        case .asleep: return "Экран спит"
        case .battery: return "Пауза: работа от батареи"
        case .lowBattery: return "Пауза: низкий заряд"
        case .covered: return "Пауза: стол закрыт окнами"
        }
    }

    static func resolve(userPaused: Bool, asleep: Bool, onBattery: Bool, percent: Int,
                        covered: Bool, settings: EngineSettings) -> PauseReason? {
        if userPaused { return .user }
        if asleep { return .asleep }
        if settings.pauseOnBattery && onBattery { return .battery }
        if settings.pauseOnLowBattery && onBattery && percent <= 20 { return .lowBattery }
        if settings.pauseWhenCovered && covered { return .covered }
        return nil
    }
}

struct Display: Identifiable, Equatable {
    let id: String
    let name: String
    let frame: CGRect
}

/// Показывает видео под иконками рабочего стола, отдельно на каждом мониторе.
@MainActor
final class Engine: ObservableObject {
    @Published private(set) var displays: [Display] = []
    @Published private(set) var settings: EngineSettings
    @Published private(set) var userPaused = false
    @Published private(set) var reasons: [String: PauseReason] = [:]

    private let library: Library
    private let power = Power()
    private let stateURL: URL
    private let backdrop: SystemBackdrop
    private var surfaces: [String: Surface] = [:]
    private var screenAsleep = false
    private var locked = false
    private var bag: Set<AnyCancellable> = []

    init(library: Library, paths: Paths) {
        self.library = library
        backdrop = SystemBackdrop(paths: paths)
        stateURL = paths.support.appendingPathComponent("engine.json")
        settings = JSONFile.read(EngineSettings.self, from: stateURL) ?? EngineSettings()
        observe()
        sync()
    }

    // MARK: Управление

    func wallpaper(on display: String) -> Wallpaper? {
        settings.assignments[display].flatMap { library.local($0) }
    }

    func apply(_ item: Wallpaper, to displayIDs: [String]) {
        for id in displayIDs { settings.assignments[id] = item.id }
        userPaused = false
        commit()
    }

    /// Смена по расписанию: в отличие от apply, не снимает паузу пользователя.
    func assign(_ map: [String: String]) {
        settings.assignments.merge(map) { $1 }
        commit()
    }

    /// Вызывается, когда рабочий стол снова видно.
    var desktopSeen: () -> Void = {}
    var isDesktopVisible: Bool { !screenAsleep && !locked && surfaces.values.contains(where: \.isVisible) }

    func clear(_ displayID: String) {
        settings.assignments[displayID] = nil
        commit()
        backdrop.restore(displayID)
    }

    /// Снимает обои со всех мониторов, где они стоят.
    func forget(_ wallpaperID: String) {
        for (display, id) in settings.assignments where id == wallpaperID { clear(display) }
    }

    func togglePause() {
        userPaused.toggle()
        refreshPlayback()
    }

    func update(_ change: (inout EngineSettings) -> Void) {
        change(&settings)
        commit()
    }

    private func commit() {
        JSONFile.write(settings, to: stateURL)
        sync()
    }

    // MARK: Мониторы

    static func displayID(of screen: NSScreen) -> String? {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        else { return nil }
        // UUID, в отличие от номера, не меняется после переподключения монитора.
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue() else { return "\(number)" }
        return CFUUIDCreateString(nil, uuid) as String
    }

    private func sync() {
        var seen: Set<String> = []
        var list: [Display] = []
        for screen in NSScreen.screens {
            guard let id = Self.displayID(of: screen) else { continue }
            list.append(Display(id: id, name: screen.localizedName, frame: screen.frame))
            guard let item = wallpaper(on: id), let url = library.fileURL(for: item),
                  FileManager.default.fileExists(atPath: url.path) else { continue }
            seen.insert(id)
            let surface = surfaces[id] ?? {
                let s = Surface()
                surfaces[id] = s
                return s
            }()
            surface.show(url, frame: screen.frame)
            surface.setSound(muted: settings.muted, volume: settings.volume)
            updateBackdrop(id, url)
        }
        for (id, surface) in surfaces where !seen.contains(id) {
            surface.close()
            surfaces[id] = nil
        }
        if displays != list { displays = list }
        refreshPlayback()
    }

    private func updateBackdrop(_ display: String, _ url: URL) {
        backdrop.show(url, on: display) { [weak self] in
            guard let self, let item = self.wallpaper(on: display) else { return false }
            return self.library.fileURL(for: item) == url
        }
    }

    /// macOS хранит обои отдельно для каждого рабочего стола, а менять их даёт только на текущем.
    private func spaceChanged() {
        for (id, surface) in surfaces {
            if let url = surface.url { updateBackdrop(id, url) }
        }
        refreshPlayback()
    }

    private func refreshPlayback() {
        var next: [String: PauseReason] = [:]
        for (id, surface) in surfaces {
            let reason = PauseReason.resolve(
                userPaused: userPaused, asleep: screenAsleep || locked,
                onBattery: power.onBattery, percent: power.percent,
                covered: !surface.isVisible, settings: settings)
            surface.setPlaying(reason == nil)
            next[id] = reason
        }
        if next != reasons { reasons = next }
        if isDesktopVisible { desktopSeen() }
    }

    private func observe() {
        let main = NotificationCenter.default
        let workspace = NSWorkspace.shared.notificationCenter
        let distributed = DistributedNotificationCenter.default()

        main.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.sync() }.store(in: &bag)
        main.publisher(for: NSWindow.didChangeOcclusionStateNotification)
            .filter { $0.object is DesktopWindow }
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshPlayback() }.store(in: &bag)

        workspace.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
            .debounce(for: .milliseconds(400), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.spaceChanged() }.store(in: &bag)

        func sleep(_ center: NotificationCenter, _ name: Notification.Name, _ apply: @escaping (Engine) -> Void) {
            center.publisher(for: name).receive(on: RunLoop.main).sink { [weak self] _ in
                guard let self else { return }
                apply(self)
                self.refreshPlayback()
            }.store(in: &bag)
        }
        sleep(workspace, NSWorkspace.screensDidSleepNotification) { $0.screenAsleep = true }
        sleep(workspace, NSWorkspace.screensDidWakeNotification) { $0.screenAsleep = false }
        sleep(distributed, .init("com.apple.screenIsLocked")) { $0.locked = true }
        sleep(distributed, .init("com.apple.screenIsUnlocked")) { $0.locked = false }

        power.objectWillChange.receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshPlayback() }.store(in: &bag)
        // Библиотека могла подгрузиться позже движка.
        library.$items.dropFirst().receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.sync() }.store(in: &bag)
    }
}

// MARK: - Окно на одном мониторе

final class DesktopWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    // Не даём системе сдвигать окно из-под строки меню.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Один зацикленный ролик в своём слое.
@MainActor
private final class Clip {
    let url: URL
    let layer = AVPlayerLayer()
    private let player = AVQueuePlayer()
    private var looper: AVPlayerLooper?

    init(_ url: URL) {
        self.url = url
        // Обои не должны мешать экрану засыпать.
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.isMuted = true
        layer.player = player
        layer.videoGravity = .resizeAspectFill
        layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
    }

    func setPlaying(_ on: Bool) {
        if on, player.rate == 0 { player.play() } else if !on, player.rate != 0 { player.pause() }
    }

    func setSound(muted: Bool, volume: Float) {
        player.isMuted = muted
        player.volume = volume
    }

    func close() {
        looper?.disableLooping()
        looper = nil
        player.pause()
        player.removeAllItems()
        layer.removeFromSuperlayer()
    }
}

@MainActor
private final class Surface {
    private let window: DesktopWindow
    private let root = CALayer()
    private var clip: Clip?
    /// Новый ролик, который ещё готовит первый кадр. До этого на экране остаётся прежний.
    private var incoming: Clip?
    private var ready: NSKeyValueObservation?
    private var isPlaying = false
    private var muted = true
    private var volume: Float = 0

    var url: URL? { (incoming ?? clip)?.url }
    var isVisible: Bool { window.occlusionState.contains(.visible) }

    init() {
        window = DesktopWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        // Вплотную под иконками. На обычном слое рабочего стола обои закрывает служебное окно macOS,
        // которое появляется, например, при переносе виджетов.
        window.level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopIconWindow)) - 1)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.hasShadow = false
        window.canHide = false
        window.backgroundColor = .black
        window.animationBehavior = .none
        let view = NSView()
        view.layer = root
        view.wantsLayer = true
        window.contentView = view
    }

    func show(_ url: URL, frame: CGRect) {
        if window.frame != frame { window.setFrame(frame, display: true) }
        if self.url != url { load(url) }
        if !window.isVisible { window.orderFrontRegardless() }
    }

    private func load(_ url: URL) {
        incoming?.close()
        let next = Clip(url)
        incoming = next
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        next.layer.frame = root.bounds
        next.layer.opacity = clip == nil ? 1 : 0
        root.addSublayer(next.layer)
        CATransaction.commit()
        next.setSound(muted: muted, volume: volume)
        next.setPlaying(isPlaying)
        ready = next.layer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self, weak next] layer, _ in
            guard layer.isReadyForDisplay else { return }
            DispatchQueue.main.async { if let next { self?.reveal(next) } }
        }
        // Испорченный файл может так и не показать кадр: не держим два плеера вечно.
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self, weak next] in
            if let next { self?.reveal(next) }
        }
    }

    private func reveal(_ next: Clip) {
        guard incoming === next else { return }
        ready = nil
        incoming = nil
        let old = clip
        clip = next
        old?.setSound(muted: true, volume: 0)
        CATransaction.begin()
        CATransaction.setAnimationDuration(old != nil && isVisible ? 1 : 0)
        CATransaction.setCompletionBlock { old?.close() }
        next.layer.opacity = 1
        CATransaction.commit()
    }

    func setPlaying(_ on: Bool) {
        isPlaying = on
        clip?.setPlaying(on)
        incoming?.setPlaying(on)
    }

    func setSound(muted: Bool, volume: Float) {
        self.muted = muted
        self.volume = volume
        clip?.setSound(muted: muted || incoming != nil, volume: volume)
        incoming?.setSound(muted: muted, volume: volume)
    }

    func close() {
        ready = nil
        incoming?.close()
        clip?.close()
        incoming = nil
        clip = nil
        window.close()
    }
}
