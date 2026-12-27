import Foundation

enum Origin: String, Codable, Sendable {
    case imported, server

    /// Незнакомые значения из прежних версий считаем обычными файлами.
    init(from decoder: Decoder) throws {
        self = Origin(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .imported
    }
}

struct Wallpaper: Identifiable, Hashable, Codable, Sendable {
    var id: String
    var title: String
    var origin: Origin
    /// Путь внутри папки библиотеки. Есть только у того, что уже лежит на диске.
    var fileName: String?
    /// Имя подпапки, в которой лежит видео.
    var category: String?
    var remoteURL: URL?
    var thumbURL: URL?
    var width: Int
    var height: Int
    var bytes: Int64
    var duration: Double
    var hasSound: Bool
    var addedAt: Date

    var ratio: AspectFilter { AspectFilter.classify(width: width, height: height) }

    var resolutionText: String { width > 0 && height > 0 ? "\(width) × \(height)" : "—" }

    var sizeText: String {
        bytes > 0 ? ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) : "—"
    }

    var durationText: String {
        let s = Int(duration.rounded())
        return s >= 60 ? "\(s / 60) мин \(s % 60) с" : "\(s) с"
    }

    var qualityBadge: String? {
        switch min(width, height) {
        case 2160...: return "4K"
        case 1440..<2160: return "2K"
        default: return nil
        }
    }
}

enum AspectFilter: String, CaseIterable, Identifiable, Codable {
    case any, standard, portrait, wide21, wide32

    var id: String { rawValue }

    var title: String {
        switch self {
        case .any: return "Любое"
        case .standard: return "Стандартное"
        case .portrait: return "Портрет"
        case .wide21: return "21:9"
        case .wide32: return "32:9"
        }
    }

    static func classify(width: Int, height: Int) -> AspectFilter {
        guard width > 0, height > 0 else { return .standard }
        let r = Double(width) / Double(height)
        if r < 1 { return .portrait }
        if r < 2.05 { return .standard }
        if r < 3 { return .wide21 }
        return .wide32
    }

    func matches(_ w: Wallpaper) -> Bool { self == .any || w.ratio == self }
}

enum Section: String, CaseIterable, Identifiable {
    case library, favorites, rotation, server

    var id: String { rawValue }

    var title: String {
        switch self {
        case .library: return "Мои обои"
        case .favorites: return "Избранное"
        case .rotation: return "Автосмена"
        case .server: return "Мой сервер"
        }
    }

    var icon: String {
        switch self {
        case .library: return "film.stack"
        case .favorites: return "heart"
        case .rotation: return "arrow.triangle.2.circlepath"
        case .server: return "cloud"
        }
    }
}

struct AppError: LocalizedError {
    let message: String
    var httpCode: Int?
    init(_ message: String, httpCode: Int? = nil) { self.message = message; self.httpCode = httpCode }
    var errorDescription: String? { message }
}
