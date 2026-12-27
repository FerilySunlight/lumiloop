// Рисует иконку: swift Tools/make_icon.swift <папка .iconset>
import AppKit
let out = URL(fileURLWithPath: CommandLine.arguments[1])
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = base * scale, s = CGFloat(px)
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let body = NSRect(x: s * 0.1, y: s * 0.1, width: s * 0.8, height: s * 0.8)
        NSBezierPath(roundedRect: body, xRadius: s * 0.18, yRadius: s * 0.18).addClip()
        NSGradient(colors: [NSColor(srgbRed: 0.16, green: 0.09, blue: 0.3, alpha: 1), NSColor(srgbRed: 0.86, green: 0.27, blue: 0.5, alpha: 1),
                            NSColor(srgbRed: 1, green: 0.72, blue: 0.5, alpha: 1)])!.draw(in: body, angle: -90)
        NSColor(srgbRed: 1, green: 0.95, blue: 0.85, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: s * 0.38, y: s * 0.36, width: s * 0.24, height: s * 0.24)).fill()
        for (y, a) in [(0.44, 0.55), (0.35, 0.75), (0.26, 1.0)] as [(CGFloat, CGFloat)] {
            let w = NSBezierPath()
            w.move(to: NSPoint(x: 0, y: 0)); w.line(to: NSPoint(x: 0, y: s * y))
            w.curve(to: NSPoint(x: s, y: s * y), controlPoint1: NSPoint(x: s * 0.35, y: s * (y + 0.13)), controlPoint2: NSPoint(x: s * 0.65, y: s * (y - 0.13)))
            w.line(to: NSPoint(x: s, y: 0)); w.close()
            NSColor(srgbRed: 0.2, green: 0.08, blue: 0.3, alpha: a).setFill(); w.fill()
        }
        try! rep.representation(using: .png, properties: [:])!
            .write(to: out.appendingPathComponent("icon_\(base)x\(base)\(scale == 2 ? "@2x" : "").png"))
    }
}
