// Generates the WakeyWake app icon as a .iconset of PNGs.
// Usage:  swift make_icon.swift [output.iconset]
// Then:   iconutil -c icns output.iconset -o AppIcon.icns
//
// Renders the SF Symbol "cup.and.saucer.fill" in white on a warm coffee
// gradient with rounded corners — no external assets required.

import AppKit

let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

func renderPNG(pixels: Int) -> Data {
    let px = CGFloat(pixels)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    // Rounded-rect background with a warm latte→espresso gradient.
    let inset = px * 0.045
    let rect = NSRect(x: inset, y: inset, width: px - 2 * inset, height: px - 2 * inset)
    let radius = rect.width * 0.2237  // macOS continuous-corner-ish ratio
    let bg = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    let top = NSColor(srgbRed: 0.96, green: 0.74, blue: 0.45, alpha: 1.0)
    let bottom = NSColor(srgbRed: 0.43, green: 0.26, blue: 0.15, alpha: 1.0)
    NSGradient(starting: top, ending: bottom)!.draw(in: bg, angle: -90)

    // White cup, centered, with a soft shadow for depth.
    let config = NSImage.SymbolConfiguration(pointSize: px * 0.5, weight: .regular)
        .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
    if let symbol = NSImage(systemSymbolName: "cup.and.saucer.fill", accessibilityDescription: nil)?
        .withSymbolConfiguration(config) {
        let target = px * 0.52
        let s = symbol.size
        let scale = target / max(s.width, s.height)
        let w = s.width * scale, h = s.height * scale
        let drawRect = NSRect(x: (px - w) / 2, y: (px - h) / 2 + px * 0.01, width: w, height: h)

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.22)
        shadow.shadowOffset = NSSize(width: 0, height: -px * 0.012)
        shadow.shadowBlurRadius = px * 0.02
        shadow.set()
        symbol.draw(in: drawRect)
        NSGraphicsContext.restoreGraphicsState()
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for (name, pixels) in specs {
    let data = renderPNG(pixels: pixels)
    try! data.write(to: URL(fileURLWithPath: "\(outDir)/\(name)"))
    print("  • \(name) (\(pixels)px)")
}
print("✓ Wrote \(specs.count) PNGs to \(outDir)")
