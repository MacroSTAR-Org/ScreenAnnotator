import AppKit
import CoreGraphics

func renderIcon(size: Int) -> NSImage {
    let s = CGFloat(size)
    let img = NSImage(size: NSSize(width: s, height: s))
    img.lockFocus()
    guard let ctx = NSGraphicsContext.current?.cgContext else {
        img.unlockFocus()
        return img
    }

    let inset = s * 0.08
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = rect.width * 0.225
    let squircle = CGPath(roundedRect: rect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bgColors = [
        NSColor(srgbRed: 0.08, green: 0.11, blue: 0.20, alpha: 1.0).cgColor,
        NSColor(srgbRed: 0.14, green: 0.20, blue: 0.36, alpha: 1.0).cgColor
    ] as CFArray
    if let grad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(grad, start: CGPoint(x: rect.minX, y: rect.minY), end: CGPoint(x: rect.maxX, y: rect.maxY), options: [])
    }

    // Subtle math grid
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.07).cgColor)
    ctx.setLineWidth(max(1.0, s * 0.004))
    let step = rect.width / 6.0
    for i in 1..<6 {
        let offset = CGFloat(i) * step
        ctx.move(to: CGPoint(x: rect.minX + offset, y: rect.minY))
        ctx.addLine(to: CGPoint(x: rect.minX + offset, y: rect.maxY))
        ctx.move(to: CGPoint(x: rect.minX, y: rect.minY + offset))
        ctx.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + offset))
    }
    ctx.strokePath()

    // Cyan math sine wave
    ctx.setStrokeColor(NSColor(srgbRed: 0.22, green: 0.85, blue: 0.96, alpha: 0.82).cgColor)
    ctx.setLineWidth(max(1.5, s * 0.022))
    ctx.setLineCap(.round)
    let waveStartX = rect.minX + rect.width * 0.12
    let waveEndX = rect.maxX - rect.width * 0.12
    let waveMidY = rect.minY + rect.height * 0.34
    let waveAmp = rect.height * 0.11
    for i in 0...80 {
        let t = CGFloat(i) / 80.0
        let x = waveStartX + (waveEndX - waveStartX) * t
        let y = waveMidY + sin(t * .pi * 2.0) * waveAmp
        if i == 0 { ctx.move(to: CGPoint(x: x, y: y)) } else { ctx.addLine(to: CGPoint(x: x, y: y)) }
    }
    ctx.strokePath()

    // Vibrant coral-red soft brush sweep
    ctx.setStrokeColor(NSColor(srgbRed: 1.0, green: 0.36, blue: 0.28, alpha: 0.95).cgColor)
    ctx.setLineWidth(max(2.0, s * 0.048))
    ctx.setLineCap(.round)
    ctx.move(to: CGPoint(x: rect.minX + rect.width * 0.18, y: rect.minY + rect.height * 0.56))
    ctx.addCurve(
        to: CGPoint(x: rect.minX + rect.width * 0.62, y: rect.minY + rect.height * 0.68),
        control1: CGPoint(x: rect.minX + rect.width * 0.32, y: rect.minY + rect.height * 0.74),
        control2: CGPoint(x: rect.minX + rect.width * 0.48, y: rect.minY + rect.height * 0.50)
    )
    ctx.strokePath()

    // Sleek angled brush / stylus body
    ctx.saveGState()
    let pivot = CGPoint(x: rect.minX + rect.width * 0.63, y: rect.minY + rect.height * 0.68)
    ctx.translateBy(x: pivot.x, y: pivot.y)
    ctx.rotate(by: -0.68)

    let tipPath = CGMutablePath()
    let tipLen = s * 0.12
    let halfW = s * 0.045
    tipPath.move(to: CGPoint(x: 0, y: 0))
    tipPath.addLine(to: CGPoint(x: tipLen, y: halfW))
    tipPath.addLine(to: CGPoint(x: tipLen, y: -halfW))
    tipPath.closeSubpath()
    ctx.setFillColor(NSColor(srgbRed: 1.0, green: 0.80, blue: 0.32, alpha: 1.0).cgColor)
    ctx.addPath(tipPath)
    ctx.fillPath()

    let bodyRect = CGRect(x: tipLen - 1, y: -halfW, width: s * 0.34, height: halfW * 2)
    let bodyPath = CGPath(roundedRect: bodyRect, cornerWidth: halfW * 0.35, cornerHeight: halfW * 0.35, transform: nil)
    ctx.setFillColor(NSColor(srgbRed: 0.95, green: 0.96, blue: 0.99, alpha: 1.0).cgColor)
    ctx.addPath(bodyPath)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.20).cgColor)
    ctx.setLineWidth(max(1.0, s * 0.01))
    ctx.addPath(squircle)
    ctx.strokePath()

    ctx.restoreGState()
    img.unlockFocus()
    return img
}

func pngData(size px: Int) -> Data {
    let image = renderIcon(size: px)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    rep.size = NSSize(width: px, height: px)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let iconsetPath = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    .appendingPathComponent("AppIcon.iconset").path
try? FileManager.default.removeItem(atPath: iconsetPath)
try! FileManager.default.createDirectory(atPath: iconsetPath, withIntermediateDirectories: true)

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
    ("icon_512x512@2x.png", 1024)
]

for (name, px) in specs {
    let png = pngData(size: px)
    let url = URL(fileURLWithPath: iconsetPath).appendingPathComponent(name)
    try! png.write(to: url)
}
print("Generated iconset at \(iconsetPath)")
