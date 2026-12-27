import AppKit
import Combine

struct RotationSettings: Codable, Equatable {
    var enabled = false
    /// Обои, отмеченные для автосмены.
    var ids: Set<String> = []
    /// Секунды между сменами.
    var interval: TimeInterval = 1800
    var shuffle = false
    var lastChange = Date.distantPast
    /// Что ещё не показывали в этом круге при случайном порядке.
    var bag: [String] = []

    static let intervals: [(title: String, seconds: TimeInterval)] = [
        ("1 мин", 60), ("5 мин", 300), ("10 мин", 600), ("30 мин", 1800),
        ("1 час", 3600), ("6 часов", 21_600), ("1 день", 86_400)
    ]

    /// Следующие обои для каждого монитора. `pool` — отмеченные обои в порядке библиотеки.
    mutating func next(from pool: [String], current: [String]) -> [String] {
        guard !pool.isEmpty else { return current }
        var picked: [String] = []
        if shuffle {
            bag = bag.filter(pool.contains)
            for _ in current {
                let avoid = Set(current + picked)
                if bag.allSatisfy(avoid.contains) {
                    // Круг закончился. Новый не начинаем с того, что уже на экране.
                    bag = pool.shuffled()
                }
                let i = bag.firstIndex { !avoid.contains($0) } ?? bag.firstIndex { !picked.contains($0) } ?? 0
                picked.append(bag.remove(at: i))
            }
        } else {
            var index = current.last.flatMap(pool.firstIndex) ?? -1
            for _ in current {
                index = (index + 1) % pool.count
                picked.append(pool[index])
            }
        }
        return picked
    }
}

/// Меняет обои по расписанию. Между сменами не делает ничего: один системный таймер, без опроса.
@MainActor
final class Rotator: ObservableObject {
    @Published private(set) var settings: RotationSettings

    private let engine: Engine
    private let library: Library
    private let fileURL: URL
    private var timer: Timer?
    /// Обои уже сменились, пока стол был закрыт. До следующего взгляда на стол менять снова незачем.
    private var unseen = false
    private var bag: Set<AnyCancellable> = []

    init(engine: Engine, library: Library, paths: Paths) {
        self.engine = engine
        self.library = library
        fileURL = paths.support.appendingPathComponent("rotation.json")
        settings = JSONFile.read(RotationSettings.self, from: fileURL) ?? RotationSettings()
        engine.desktopSeen = { [weak self] in
            guard let self, self.unseen else { return }
            self.unseen = false
            self.schedule()
        }
        // Во сне таймеры стоят, поэтому после пробуждения сверяемся с часами.
        let center = NSWorkspace.shared.notificationCenter
        center.publisher(for: NSWorkspace.didWakeNotification)
            .merge(with: center.publisher(for: NSWorkspace.screensDidWakeNotification))
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.schedule() }.store(in: &bag)
        library.$items.map { $0.map(\.id) }.removeDuplicates().dropFirst().receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.schedule() }.store(in: &bag)
        schedule()
    }

    /// Отмеченные обои, которые есть на диске.
    var pool: [String] { library.items.map(\.id).filter(settings.ids.contains) }
    var canRotate: Bool { pool.count > 1 }
    var nextChange: Date? { settings.enabled && canRotate ? settings.lastChange.addingTimeInterval(settings.interval) : nil }

    func update(_ change: (inout RotationSettings) -> Void) {
        change(&settings)
        save()
        schedule()
    }

    func setEnabled(_ on: Bool) {
        update {
            $0.enabled = on
            $0.lastChange = Date()
            if on && $0.ids.isEmpty { $0.ids = Set(library.items.map(\.id)) }
        }
        let shown = engine.settings.assignments.values
        if on, canRotate, !shown.contains(where: settings.ids.contains) { advance() }
    }

    func toggle(_ id: String) {
        update { if $0.ids.remove(id) == nil { $0.ids.insert(id) } }
    }

    /// Обои поставили вручную: отсчёт начинается заново.
    func restartClock() {
        guard settings.enabled else { return }
        update { $0.lastChange = Date() }
    }

    func advance() {
        let pool = pool
        guard !pool.isEmpty else { return }
        // Мониторы, с которых обои убрали, не трогаем. Если их нет нигде — ставим на все.
        let displays = engine.displays.map(\.id)
        let active = displays.filter { engine.settings.assignments[$0] != nil }
        let targets = active.isEmpty ? displays : active
        let current = targets.map { engine.settings.assignments[$0] ?? "" }
        let picked = settings.next(from: pool, current: current)
        settings.lastChange = Date()
        save()
        unseen = !engine.isDesktopVisible
        engine.assign(Dictionary(zip(targets, picked), uniquingKeysWith: { $1 }))
        schedule()
    }

    private func schedule() {
        timer?.invalidate()
        timer = nil
        guard let next = nextChange, !unseen else { return }
        let wait = max(0.2, next.timeIntervalSinceNow)
        let timer = Timer(timeInterval: wait, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.advance() }
        }
        // Допуск позволяет macOS совместить пробуждение с другими делами и сберечь заряд.
        timer.tolerance = min(30, wait * 0.05)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func save() { JSONFile.write(settings, to: fileURL) }
}
