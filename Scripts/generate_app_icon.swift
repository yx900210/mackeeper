import AppKit
import CoreGraphics

let designSize: CGFloat = 1024
typealias RGB = (r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat)

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> RGB {
    (r, g, b, a)
}

func color(_ value: RGB) -> CGColor {
    CGColor(red: value.r, green: value.g, blue: value.b, alpha: value.a)
}

func mixed(_ a: RGB, _ b: RGB, _ t: CGFloat) -> RGB {
    (a.r + (b.r - a.r) * t,
     a.g + (b.g - a.g) * t,
     a.b + (b.b - a.b) * t,
     a.a + (b.a - a.a) * t)
}

func gradient(_ colors: [RGB], _ locations: [CGFloat], space: CGColorSpace) -> CGGradient {
    CGGradient(colorsSpace: space, colors: colors.map(color) as CFArray, locations: locations)!
}

func tilePath() -> CGPath {
    CGPath(
        roundedRect: CGRect(x: 84, y: 84, width: 856, height: 856),
        cornerWidth: 205,
        cornerHeight: 205,
        transform: nil
    )
}

func boltPath(scale: CGFloat, centerX: CGFloat, centerY: CGFloat) -> CGPath {
    let grid: [(CGFloat, CGFloat)] = [(13, 2), (3, 14), (12, 14), (11, 22), (21, 10), (12, 10)]
    let path = CGMutablePath()
    for (index, point) in grid.enumerated() {
        let mapped = CGPoint(
            x: centerX + (point.0 - 12) * scale,
            y: centerY + (12 - point.1) * scale
        )
        if index == 0 {
            path.move(to: mapped)
        } else {
            path.addLine(to: mapped)
        }
    }
    path.closeSubpath()
    return path
}

func fillTileBackground(
    _ context: CGContext,
    tile: CGPath,
    space: CGColorSpace
) {
    context.saveGState()
    context.addPath(tile)
    context.clip()
    context.drawLinearGradient(
        gradient([rgb(0.07, 0.29, 0.42), rgb(0.03, 0.08, 0.16)], [0, 1], space: space),
        start: CGPoint(x: 300, y: 940),
        end: CGPoint(x: 720, y: 110),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )
    context.drawRadialGradient(
        gradient([rgb(0.35, 0.90, 0.70, 0.24), rgb(0.35, 0.90, 0.70, 0)], [0, 1], space: space),
        startCenter: CGPoint(x: 512, y: 700),
        startRadius: 0,
        endCenter: CGPoint(x: 512, y: 700),
        endRadius: 430,
        options: []
    )
    context.drawRadialGradient(
        gradient([rgb(1.0, 0.70, 0.32, 0.18), rgb(1.0, 0.70, 0.32, 0)], [0, 1], space: space),
        startCenter: CGPoint(x: 512, y: 380),
        startRadius: 0,
        endCenter: CGPoint(x: 512, y: 380),
        endRadius: 380,
        options: []
    )
    context.restoreGState()
}

func strokeVerticalGradient(
    _ context: CGContext,
    path: CGPath,
    lineWidth: CGFloat,
    yBottom: CGFloat,
    yTop: CGFloat,
    bottom: RGB,
    top: RGB
) {
    let bands = 40
    for index in 0..<bands {
        let t0 = CGFloat(index) / CGFloat(bands)
        let t1 = CGFloat(index + 1) / CGFloat(bands)
        let y0 = yBottom + (yTop - yBottom) * t0
        let y1 = yBottom + (yTop - yBottom) * t1
        context.saveGState()
        context.clip(to: CGRect(x: 0, y: y0 - 0.4, width: designSize, height: (y1 - y0) + 0.8))
        context.addPath(path)
        context.setLineWidth(lineWidth)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.setStrokeColor(color(mixed(bottom, top, (t0 + t1) / 2)))
        context.strokePath()
        context.restoreGState()
    }
}

func fillGlowingBolt(
    _ context: CGContext,
    space: CGColorSpace,
    path: CGPath,
    top: RGB,
    bottom: RGB,
    yTop: CGFloat,
    yBottom: CGFloat,
    glow: RGB
) {
    context.saveGState()
    context.setShadow(offset: .zero, blur: 36, color: color(glow))
    context.addPath(path)
    context.clip()
    context.drawLinearGradient(
        gradient([top, bottom], [0, 1], space: space),
        start: CGPoint(x: 512, y: yTop),
        end: CGPoint(x: 512, y: yBottom),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )
    context.restoreGState()

    context.saveGState()
    context.addPath(path)
    context.clip()
    context.drawLinearGradient(
        gradient([rgb(1, 1, 1, 0.22), rgb(1, 1, 1, 0)], [0, 1], space: space),
        start: CGPoint(x: 512, y: yTop),
        end: CGPoint(x: 512, y: yTop - (yTop - yBottom) * 0.45),
        options: []
    )
    context.restoreGState()
}

func drawChosenIcon(pixelSize: Int) -> CGImage {
    let space = CGColorSpaceCreateDeviceRGB()
    let context = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.scaleBy(x: CGFloat(pixelSize) / designSize, y: CGFloat(pixelSize) / designSize)

    let tile = tilePath()
    fillTileBackground(context, tile: tile, space: space)

    context.saveGState()
    context.addPath(tile)
    context.clip()

    // Laptop base: a soft rounded bar beneath the glowing screen.
    let base = CGPath(
        roundedRect: CGRect(x: 205, y: 280, width: 614, height: 64),
        cornerWidth: 32,
        cornerHeight: 32,
        transform: nil
    )
    context.saveGState()
    context.addPath(base)
    context.clip()
    context.drawLinearGradient(
        gradient([rgb(0.26, 0.46, 0.61), rgb(0.10, 0.21, 0.32)], [0, 1], space: space),
        start: CGPoint(x: 512, y: 344),
        end: CGPoint(x: 512, y: 280),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )
    context.restoreGState()
    context.addPath(base)
    context.setStrokeColor(color(rgb(1, 1, 1, 0.16)))
    context.setLineWidth(4)
    context.strokePath()

    // Screen: dark glass framed by a mint-to-amber luminous outline.
    let screen = CGPath(
        roundedRect: CGRect(x: 282, y: 340, width: 460, height: 410),
        cornerWidth: 58,
        cornerHeight: 58,
        transform: nil
    )
    context.addPath(screen)
    context.setStrokeColor(color(rgb(0.38, 0.92, 0.70, 0.14)))
    context.setLineWidth(46)
    context.strokePath()

    context.saveGState()
    context.addPath(screen)
    context.clip()
    context.drawLinearGradient(
        gradient([rgb(0.07, 0.13, 0.22), rgb(0.02, 0.05, 0.10)], [0, 1], space: space),
        start: CGPoint(x: 512, y: 750),
        end: CGPoint(x: 512, y: 340),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )
    context.drawLinearGradient(
        gradient([rgb(1, 1, 1, 0.08), rgb(1, 1, 1, 0)], [0, 1], space: space),
        start: CGPoint(x: 360, y: 720),
        end: CGPoint(x: 620, y: 520),
        options: []
    )
    context.restoreGState()

    strokeVerticalGradient(
        context,
        path: screen,
        lineWidth: 18,
        yBottom: 340,
        yTop: 750,
        bottom: rgb(1.0, 0.70, 0.30, 0.92),
        top: rgb(0.42, 0.94, 0.70, 0.92)
    )

    // Lightning bolt inside the screen, mint at the top warming to amber.
    let bolt = boltPath(scale: 15, centerX: 512, centerY: 555)
    fillGlowingBolt(
        context,
        space: space,
        path: bolt,
        top: rgb(0.42, 0.94, 0.68),
        bottom: rgb(1.0, 0.70, 0.30),
        yTop: 705,
        yBottom: 405,
        glow: rgb(1.0, 0.76, 0.34, 0.62)
    )

    context.restoreGState()

    // Subtle inner rim highlight.
    context.addPath(tile)
    context.setStrokeColor(color(rgb(1, 1, 1, 0.14)))
    context.setLineWidth(5)
    context.strokePath()

    return context.makeImage()!
}

func savePNG(_ image: CGImage, to path: String) throws {
    let representation = NSBitmapImageRep(cgImage: image)
    guard let data = representation.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "MacKeeperIcon", code: 1)
    }
    try data.write(to: URL(fileURLWithPath: path))
}

let arguments = CommandLine.arguments
guard arguments.count == 2 else {
    fputs("Usage: swift Scripts/generate_app_icon.swift <iconset-directory>\n", stderr)
    exit(2)
}
let outputDirectory = arguments[1]
let sizes: [(String, Int)] = [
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

try FileManager.default.createDirectory(atPath: outputDirectory, withIntermediateDirectories: true)
for (name, size) in sizes {
    try savePNG(drawChosenIcon(pixelSize: size), to: outputDirectory + "/" + name)
}
print("Generated iconset: \(outputDirectory)")
