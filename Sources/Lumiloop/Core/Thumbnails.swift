import AppKit
import AVFoundation
import CoreImage

/// Обложки: кадр из видео для файлов на диске, картинка из сети для каталога.
actor Thumbnails {
    static let shared = Thumbnails(dir: Paths.standard.cache.appendingPathComponent("thumbs", isDirectory: true))

    private let dir: URL
    private let memory = NSCache<NSString, CGImage>()
    private var running: [String: Task<CGImage?, Never>] = [:]
    private let session: URLSession

    init(dir: URL) {
        self.dir = dir
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        memory.totalCostLimit = 120_000_000
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 0, diskCapacity: 300_000_000, directory: dir.appendingPathComponent("web"))
        session = URLSession(configuration: config)
    }

    func image(id: String, file: URL?, remote: URL?) async -> CGImage? {
        if let hit = memory.object(forKey: id as NSString) { return hit }
        if let task = running[id] { return await task.value }
        let dir = dir, session = session
        let task = Task.detached(priority: .userInitiated) { () -> CGImage? in
            if let file { return await Self.frame(of: file, cachedIn: dir) }
            guard let remote, let (data, _) = try? await session.data(from: remote) else { return nil }
            return Self.decode(data, maxSide: 900)
        }
        running[id] = task
        let image = await task.value
        running[id] = nil
        if let image { memory.setObject(image, forKey: id as NSString, cost: image.bytesPerRow * image.height) }
        return image
    }

    /// Окно закрыли — обложки в памяти больше не нужны, они есть на диске.
    func forget() { memory.removeAllObjects() }

    private static func frame(of file: URL, cachedIn dir: URL) async -> CGImage? {
        let values = try? file.resourceValues(forKeys: [.fileSizeKey])
        let name = file.lastPathComponent.replacingOccurrences(of: "/", with: "-") + "-\(values?.fileSize ?? 0).jpg"
        let cached = dir.appendingPathComponent(name)
        if let data = try? Data(contentsOf: cached), let image = decode(data, maxSide: 900) { return image }
        let asset = AVURLAsset(url: file)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 900, height: 900)
        // Первый кадр часто чёрный, берём чуть дальше.
        let length = (try? await asset.load(.duration).seconds) ?? 0
        let time = CMTime(seconds: min(1, max(0, length) / 3), preferredTimescale: 600)
        guard let image = try? await generator.image(at: time).image else { return nil }
        if let jpeg = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.85]) {
            try? jpeg.write(to: cached, options: .atomic)
        }
        return image
    }

    private static func decode(_ data: Data, maxSide: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSide
        ] as CFDictionary)
    }
}

/// Цвет и размытый фон, взятые из текущих обоев.
struct Mood {
    var backdrop: CGImage?
    var hue = 0.93
    var saturation = 0.55

    static func from(_ image: CGImage) -> Mood {
        let side = 24
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return Mood() }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        // Голосование по 12 секторам: побеждает самый заметный оттенок, а не серое среднее.
        var weight = [Double](repeating: 0, count: 12), hues = weight, sats = weight
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let color = NSColor(srgbRed: CGFloat(pixels[i]) / 255, green: CGFloat(pixels[i + 1]) / 255,
                                blue: CGFloat(pixels[i + 2]) / 255, alpha: 1)
            let h = Double(color.hueComponent), s = Double(color.saturationComponent), b = Double(color.brightnessComponent)
            let w = s * s * b, k = min(11, Int(h * 12))
            weight[k] += w; hues[k] += h * w; sats[k] += s * w
        }
        var mood = Mood(backdrop: context.makeImage())
        if let k = weight.indices.max(by: { weight[$0] < weight[$1] }), weight[k] > 3 {
            mood.hue = hues[k] / weight[k]
            mood.saturation = min(0.75, max(0.4, sats[k] / weight[k]))
        }
        return mood
    }
}
