import AppKit
import AVFoundation

/// Первый кадр видео в роли обычных обоев macOS. Их система показывает на экране входа,
/// до запуска приложения и после выхода из него.
@MainActor
final class SystemBackdrop {
    private struct State: Codable {
        /// Обои, стоявшие до нас: UUID дисплея → адрес файла.
        var originals: [String: URL] = [:]
    }

    private let dir: URL
    private let stateURL: URL
    private var state: State
    private var making: [String: Task<URL?, Never>] = [:]

    init(paths: Paths) {
        dir = paths.support.appendingPathComponent("Stills", isDirectory: true)
        stateURL = paths.support.appendingPathComponent("backdrop.json")
        state = JSONFile.read(State.self, from: stateURL) ?? State()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    /// `stillWanted` проверяется после подготовки кадра: за это время обои могли сменить.
    func show(_ video: URL, on displayID: String, stillWanted: @escaping () -> Bool) {
        // Проверочный запуск с другой папкой не должен менять настоящий рабочий стол.
        guard ProcessInfo.processInfo.environment["LUMILOOP_HOME"] == nil else { return }
        Task {
            guard let still = await still(for: video), stillWanted(),
                  let screen = NSScreen.screens.first(where: { Engine.displayID(of: $0) == displayID }) else { return }
            let current = NSWorkspace.shared.desktopImageURL(for: screen)
            guard current?.standardizedFileURL != still.standardizedFileURL else { return }
            if state.originals[displayID] == nil, let current, !isOurs(current) {
                state.originals[displayID] = current
                JSONFile.write(state, to: stateURL)
            }
            set(still, on: screen)
        }
    }

    /// Возвращает обои, которые стояли до первого запуска.
    func restore(_ displayID: String) {
        guard let original = state.originals[displayID],
              let screen = NSScreen.screens.first(where: { Engine.displayID(of: $0) == displayID }) else { return }
        state.originals[displayID] = nil
        JSONFile.write(state, to: stateURL)
        if FileManager.default.fileExists(atPath: original.path) { set(original, on: screen) }
    }

    private func isOurs(_ url: URL) -> Bool {
        url.deletingLastPathComponent().standardizedFileURL.path == dir.standardizedFileURL.path
    }

    private func set(_ url: URL, on screen: NSScreen) {
        try? NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [
            .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue, .allowClipping: true
        ])
    }

    private func still(for video: URL) async -> URL? {
        let size = (try? video.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        let target = dir.appendingPathComponent("\(video.deletingPathExtension().lastPathComponent)-\(size).jpg")
        if FileManager.default.fileExists(atPath: target.path) { return target }
        if let task = making[target.path] { return await task.value }
        let task = Task.detached(priority: .utility) { await Self.writeFirstFrame(of: video, to: target) ? target : nil }
        making[target.path] = task
        defer { making[target.path] = nil }
        return await task.value
    }

    nonisolated static func writeFirstFrame(of video: URL, to target: URL) async -> Bool {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: video))
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 10)
        guard let image = try? await generator.image(at: .zero).image,
              let jpeg = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.93])
        else { return false }
        return (try? jpeg.write(to: target, options: .atomic)) != nil
    }
}
