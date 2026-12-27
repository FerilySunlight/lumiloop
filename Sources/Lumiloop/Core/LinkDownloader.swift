import Foundation

/// Скачивает видео по ссылке через установленный на Mac yt-dlp.
enum LinkDownloader {
    enum Stage: Equatable, Sendable { case starting, downloading(Double), converting }

    private static let toolFolders = [
        "/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin",
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin").path
    ]

    static func tool(_ name: String) -> URL? {
        toolFolders.map { URL(fileURLWithPath: $0).appendingPathComponent(name) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    static func link(from text: String) -> URL? {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.contains(where: \.isWhitespace), let url = URL(string: clean),
              ["http", "https"].contains(url.scheme?.lowercased()), url.host != nil else { return nil }
        return url
    }

    /// Возвращает файл внутри `folder`, который умеет играть macOS.
    static func download(_ link: URL, to folder: URL, stage: @escaping @Sendable (Stage) -> Void) async throws -> URL {
        guard let ytdlp = tool("yt-dlp") else {
            throw AppError("Не найден yt-dlp. Установи его командой: brew install yt-dlp")
        }
        let ffmpeg = tool("ffmpeg")
        var arguments = [
            "--ignore-config", "--no-playlist", "--playlist-items", "1", "--newline", "--no-mtime", "--progress",
            "--progress-template", "download:MW-PROGRESS %(progress._percent_str)s",
            "--print", "after_move:MW-FILE %(filepath)s",
            // Лучшее качество до 4K, а при равном качестве — кодек, который Mac играет без преобразования.
            "-S", "res:2160,vcodec:h265,ext:mp4:m4a",
            "-P", folder.path, "-o", "%(title).80B.%(ext)s"
        ]
        if let ffmpeg {
            arguments += ["--ffmpeg-location", ffmpeg.path, "--merge-output-format", "mp4/mkv"]
        } else {
            // Без ffmpeg склеить дорожки нечем, берём готовый файл.
            arguments += ["-f", "b[ext=mp4]/b"]
        }
        arguments += ["--", link.absoluteString]

        let result = FileBox()
        try await run(ytdlp, arguments) { line in
            if line.hasPrefix("MW-PROGRESS ") {
                let number = line.dropFirst(12).trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "%", with: "")
                if let value = Double(number) { stage(.downloading(value / 100)) }
            } else if line.hasPrefix("MW-FILE ") {
                result.path = String(line.dropFirst(8))
            }
        }
        guard let path = result.path else { throw AppError("По этой ссылке нет видео") }
        let file = URL(fileURLWithPath: path)
        if Library.videoExtensions.contains(file.pathExtension.lowercased()),
           await Library.describe(file, in: folder) != nil { return file }

        // VP9 и подобное macOS не играет: перекодируем на видеочипе.
        guard let ffmpeg else { throw AppError("Для этого видео нужен ffmpeg: brew install ffmpeg") }
        stage(.converting)
        let output = folder.appendingPathComponent("converted", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let target = output.appendingPathComponent(file.deletingPathExtension().lastPathComponent + ".mp4")
        try await run(ffmpeg, ["-nostdin", "-v", "error", "-y", "-i", file.path, "-map", "0:v:0", "-map", "0:a:0?",
                               "-c:v", "hevc_videotoolbox", "-q:v", "65", "-tag:v", "hvc1", "-c:a", "aac",
                               "-movflags", "+faststart", target.path]) { _ in }
        guard await Library.describe(target, in: output) != nil else { throw AppError("Видео не удалось преобразовать") }
        return target
    }

    private final class FileBox: @unchecked Sendable { var path: String? }

    private static func run(_ tool: URL, _ arguments: [String], line: @escaping (String) -> Void) async throws {
        try Task.checkCancellation()
        let process = Process(), out = Pipe()
        let errors = FileManager.default.temporaryDirectory.appendingPathComponent("mw-\(UUID().uuidString).log")
        FileManager.default.createFile(atPath: errors.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: errors) }
        process.executableURL = tool
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = out
        process.standardError = try FileHandle(forWritingTo: errors)
        // У приложений из Finder короткий PATH, а yt-dlp сам ищет свои помощники.
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = (toolFolders + ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]).joined(separator: ":")
        environment["PYTHONIOENCODING"] = "utf-8"
        environment["PYTHONUNBUFFERED"] = "1"
        process.environment = environment

        let finished = AsyncStream<Int32> { stream in
            process.terminationHandler = { stream.yield($0.terminationStatus); stream.finish() }
        }
        try process.run()
        try await withTaskCancellationHandler {
            for try await text in out.fileHandleForReading.bytes.lines { line(text) }
            var status: Int32 = -1
            for await code in finished { status = code }
            try Task.checkCancellation()
            if status != 0 { throw AppError(explain((try? String(contentsOf: errors, encoding: .utf8)) ?? "")) }
        } onCancel: { process.interrupt() }
    }

    /// Короткое объяснение вместо технического вывода yt-dlp.
    static func explain(_ log: String) -> String {
        let last = log.split(separator: "\n").last { $0.contains("ERROR") }.map(String.init) ?? ""
        let text = last.lowercased()
        if text.contains("unsupported url") { return "yt-dlp не нашёл видео по этой ссылке" }
        if text.contains("no video") { return "По этой ссылке нет видео" }
        if text.contains("private") { return "Это видео закрыто автором" }
        if text.contains("log in") || text.contains("login") || text.contains("sign in") || text.contains("cookies") {
            return "Сайт просит войти в аккаунт, поэтому видео не скачать"
        }
        if text.contains("not available") || text.contains("unavailable") || text.contains("404") { return "Видео недоступно или удалено" }
        if text.contains("resolve") || text.contains("timed out") || text.contains("connection") { return "Нет связи с сайтом" }
        let short = last.replacingOccurrences(of: "ERROR: ", with: "")
        return short.isEmpty ? "yt-dlp не смог скачать видео" : "yt-dlp: " + short.prefix(140)
    }
}
