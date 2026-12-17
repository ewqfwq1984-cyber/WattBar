import AppKit

let outDir = CommandLine.arguments[1]
let sizes: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png")
]

func renderIcon(px: Int) -> Data? {
    let s = CGFloat(px)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext

    let inset = s * 0.08
    let cardRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = cardRect.width * 0.225
    let path = CGPath(roundedRect: cardRect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // Deep sleek charcoal-emerald gradient background
    cg.saveGState()
    cg.addPath(path)
    cg.clip()
    let bgColors = [
        NSColor(calibratedRed: 0.07, green: 0.11, blue: 0.10, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.10, green: 0.18, blue: 0.15, alpha: 1.0).cgColor
    ] as CFArray
    if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: bgColors, locations: [0, 1]) {
        cg.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: s, y: s), options: [])
    }

    // Subtle glowing radial aura behind bolt
    let center = CGPoint(x: s * 0.5, y: s * 0.5)
    let glowColors = [
        NSColor(calibratedRed: 0.20, green: 0.90, blue: 0.48, alpha: 0.32).cgColor,
        NSColor(calibratedRed: 0.20, green: 0.90, blue: 0.48, alpha: 0.0).cgColor
    ] as CFArray
    if let glow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: glowColors, locations: [0, 1]) {
        cg.drawRadialGradient(glow, startCenter: center, startRadius: 0, endCenter: center, endRadius: s * 0.42, options: [])
    }
    cg.restoreGState()

    // Subtle border
    cg.saveGState()
    cg.addPath(path)
    cg.setStrokeColor(NSColor(calibratedWhite: 1.0, alpha: 0.14).cgColor)
    cg.setLineWidth(max(1.0, s * 0.014))
    cg.strokePath()
    cg.restoreGState()

    // Power ring arc
    cg.saveGState()
    let ringRadius = s * 0.29
    cg.setStrokeColor(NSColor(calibratedRed: 0.28, green: 0.92, blue: 0.54, alpha: 0.85).cgColor)
    cg.setLineWidth(max(1.5, s * 0.042))
    cg.setLineCap(.round)
    cg.addArc(center: center, radius: ringRadius, startAngle: .pi * 0.72, endAngle: .pi * 2.28, clockwise: false)
    cg.strokePath()
    cg.restoreGState()

    // Crisp lightning bolt centered
    let bolt = CGMutablePath()
    let bx = s * 0.5
    let by = s * 0.5
    let bw = s * 0.19
    let bh = s * 0.24
    bolt.move(to: CGPoint(x: bx + bw * 0.12, y: by + bh))
    bolt.addLine(to: CGPoint(x: bx - bw * 0.75, y: by - bh * 0.08))
    bolt.addLine(to: CGPoint(x: bx - bw * 0.06, y: by - bh * 0.08))
    bolt.addLine(to: CGPoint(x: bx - bw * 0.16, y: by - bh))
    bolt.addLine(to: CGPoint(x: bx + bw * 0.75, y: by + bh * 0.10))
    bolt.addLine(to: CGPoint(x: bx + bw * 0.05, y: by + bh * 0.10))
    bolt.closeSubpath()

    cg.saveGState()
    cg.addPath(bolt)
    cg.clip()
    let boltColors = [
        NSColor(calibratedRed: 0.35, green: 0.98, blue: 0.58, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.72, green: 1.00, blue: 0.62, alpha: 1.0).cgColor
    ] as CFArray
    if let bGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: boltColors, locations: [0, 1]) {
        cg.drawLinearGradient(bGrad, start: CGPoint(x: bx, y: by - bh), end: CGPoint(x: bx, y: by + bh), options: [])
    }
    cg.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

for (px, filename) in sizes {
    if let data = renderIcon(px: px) {
        let url = URL(fileURLWithPath: outDir).appendingPathComponent(filename)
        try? data.write(to: url)
    }
}
