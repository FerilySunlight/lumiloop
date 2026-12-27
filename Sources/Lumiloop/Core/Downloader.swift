import Foundation

enum Downloader {
    /// Скачивает файл во временную папку. Отмена Task останавливает загрузку.
    static func download(_ url: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let box = Box()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let task = URLSession.shared.downloadTask(with: url) { temp, response, error in
                    box.observation = nil
                    if let error {
                        let cancelled = (error as? URLError)?.code == .cancelled
                        continuation.resume(throwing: cancelled ? CancellationError() : AppError("Не удалось скачать: проверь интернет"))
                        return
                    }
                    let code = (response as? HTTPURLResponse)?.statusCode ?? 200
                    guard let temp, code == 200 else {
                        continuation.resume(throwing: AppError(code == 404 ? "Файла нет на сервере" : "Сервер вернул ошибку \(code)", httpCode: code))
                        return
                    }
                    // Система удалит temp сразу после выхода отсюда, поэтому переносим.
                    let kept = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
                    do {
                        try FileManager.default.moveItem(at: temp, to: kept)
                        continuation.resume(returning: kept)
                    } catch { continuation.resume(throwing: error) }
                }
                box.observation = task.progress.observe(\.fractionCompleted) { p, _ in progress(p.fractionCompleted) }
                box.task = task
                task.resume()
                if Task.isCancelled { task.cancel() }
            }
        } onCancel: { box.task?.cancel() }
    }

    private final class Box: @unchecked Sendable {
        var task: URLSessionDownloadTask?
        var observation: NSKeyValueObservation?
    }
}
