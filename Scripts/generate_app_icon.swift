import AppKit
import CoreGraphics

let designSize: CGFloat = 1024

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: r, green: g, blue: b, alpha: a)
}

func gradient(_ colors: [CGColor], _ locations: [CGFloat], space: CGColorSpace) -> CGGradient {
    CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locations)!
}

func shieldPath() -> CGPath {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: 512, y: 780))
    path.addCurve(to: CGPoint(x: 738, y: 650),
                  control1: CGPoint(x: 660, y: 780),
                  control2: CGPoint(x: 720, y: 735))
    path.addCurve(to: CGPoint(x: 512, y: 240),
                  control1: CGPoint(x: 738, y: 480),
                  control2: CGPoint(x: 640, y: 340))
    path.addCurve(to: CGPoint(x: 286, y: 650),
                  control1: CGPoint(x: 384, y: 340),
                  control2: CGPoint(x: 286, y: 480))
    path.addCurve(to: CGPoint(x: 512, y: 780),
                  control1: CGPoint(x: 304, y: 735),
                  control2: CGPoint(x: 364, y: 780))
    path.closeSubpath()
    return path
}

func boltPath() -> CGPath {
    let points: [(CGFloat, CGFloat)] = [
        (535, 742),
        (305, 466),
        (512, 466),
        (489, 282),
        (719, 558),
        (512, 558)
    ]
    let path = CGMutablePath()
    path.move(to: CGPoint(x: points[0].0, y: points[0].1))
    for point in points.dropFirst() {
        path.addLine(to: CGPoint(x: point.0, y: point.1))
    }
    path.closeSubpath()
    return path
}

func drawIcon(pixelSize: Int) -> CGImage {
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

    let tile = CGPath(
        roundedRect: CGRect(x: 84, y: 84, width: 856, height: 856),
        cornerWidth: 205,
        cornerHeight: 205,
        transform: nil
    )

    context.saveGState()
    context.addPath(tile)
    context.clip()

    // Deep midnight background with a subtle warm/cool dual glow.
    let background = gradient(
        [color(0.15, 0.27, 0.47), color(0.05, 0.10, 0.20)],
        [0, 1],
        space: space
    )
    context.drawLinearGradient(
        background,
        start: CGPoint(x: 250, y: 930),
        end: CGPoint(x: 760, y: 110),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )

    let coolGlow = gradient(
        [color(0.30, 0.86, 0.60, 0.26), color(0.30, 0.86, 0.60, 0)],
        [0, 1],
        space: space
    )
    context.drawRadialGradient(
        coolGlow,
        startCenter: CGPoint(x: 420, y: 640),
        startRadius: 0,
        endCenter: CGPoint(x: 420, y: 640),
        endRadius: 390,
        options: []
    )

    let warmGlow = gradient(
        [color(1.0, 0.67, 0.30, 0.20), color(1.0, 0.67, 0.30, 0)],
        [0, 1],
        space: space
    )
    context.drawRadialGradient(
        warmGlow,
        startCenter: CGPoint(x: 620, y: 350),
        startRadius: 0,
        endCenter: CGPoint(x: 620, y: 350),
        endRadius: 360,
        options: []
    )

    // Faint pulse rings behind the shield.
    context.setStrokeColor(color(1, 1, 1, 0.07))
    context.setLineWidth(4)
    context.strokeEllipse(in: CGRect(x: 512 - 352, y: 512 - 352, width: 704, height: 704))
    context.setStrokeColor(color(1, 1, 1, 0.04))
    context.strokeEllipse(in: CGRect(x: 512 - 394, y: 512 - 394, width: 788, height: 788))

    // Protective shield silhouette.
    let shield = shieldPath()
    context.saveGState()
    context.addPath(shield)
    context.clip()
    let shieldFill = gradient(
        [color(1, 1, 1, 0.14), color(1, 1, 1, 0.035)],
        [0, 1],
        space: space
    )
    context.drawLinearGradient(
        shieldFill,
        start: CGPoint(x: 512, y: 780),
        end: CGPoint(x: 512, y: 240),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )
    context.restoreGState()

    context.addPath(shield)
    context.setStrokeColor(color(0.52, 0.93, 0.72, 0.58))
    context.setLineWidth(15)
    context.setLineJoin(.round)
    context.strokePath()

    // Glowing lightning bolt: cool mint at the top warming to amber at the bottom.
    context.saveGState()
    context.setShadow(offset: .zero, blur: 38, color: color(1.0, 0.74, 0.32, 0.62))
    let bolt = boltPath()
    context.addPath(bolt)
    context.clip()
    let boltFill = gradient(
        [color(0.32, 0.92, 0.58), color(1.0, 0.69, 0.28)],
        [0, 1],
        space: space
    )
    context.drawLinearGradient(
        boltFill,
        start: CGPoint(x: 512, y: 742),
        end: CGPoint(x: 512, y: 282),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )
    context.restoreGState()

    context.restoreGState()

    // Soft inner rim highlight.
    context.addPath(tile)
    context.setStrokeColor(color(1, 1, 1, 0.12))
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
    try savePNG(drawIcon(pixelSize: size), to: outputDirectory + "/" + name)
}
print("Generated iconset: \(outputDirectory)")
