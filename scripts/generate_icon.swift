import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

let root = URL(fileURLWithPath: CommandLine.arguments[1])
let dest = root.appendingPathComponent("VideoLock/Assets.xcassets/AppIcon.appiconset")

func render(size: CGFloat) -> CGImage {
    let scale: CGFloat = 1
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let context = CGContext(
        data: nil,
        width: Int(size),
        height: Int(size),
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.scaleBy(x: scale, y: scale)
    context.translateBy(x: 0, y: size)
    context.scaleBy(x: 1, y: -1)

    let radius = size * 228 / 1024
    let bounds = CGRect(x: 0, y: 0, width: size, height: size)
    let squircle = CGPath(roundedRect: bounds, cornerWidth: radius, cornerHeight: radius, transform: nil)
    context.addPath(squircle)
    context.clip()

    let colors = [
        CGColor(srgbRed: 43 / 255, green: 43 / 255, blue: 48 / 255, alpha: 1),
        CGColor(srgbRed: 20 / 255, green: 20 / 255, blue: 22 / 255, alpha: 1)
    ] as CFArray
    let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0, 1])!
    context.drawLinearGradient(
        gradient,
        start: CGPoint(x: size / 2, y: 0),
        end: CGPoint(x: size / 2, y: size),
        options: []
    )

    let goldTop = CGColor(srgbRed: 244 / 255, green: 227 / 255, blue: 178 / 255, alpha: 1)
    let goldBottom = CGColor(srgbRed: 201 / 255, green: 162 / 255, blue: 39 / 255, alpha: 1)
    let markColors = [goldTop, goldBottom] as CFArray
    let markGradient = CGGradient(colorsSpace: colorSpace, colors: markColors, locations: [0, 1])!

    context.saveGState()
    context.setStrokeColor(goldBottom)
    let stroke = max(2, size * 36 / 1024)
    context.setLineWidth(stroke)
    context.setLineCap(.round)

    let cx = size / 2
    let cy = size / 2
    let ring = size * 168 / 1024
    context.addEllipse(in: CGRect(x: cx - ring, y: cy - ring, width: ring * 2, height: ring * 2))
    context.replacePathWithStrokedPath()
    context.clip()
    context.drawLinearGradient(markGradient, start: .zero, end: CGPoint(x: size, y: size), options: [])
    context.restoreGState()

    context.saveGState()
    context.setLineWidth(stroke)
    context.setLineCap(.round)
    let rayInner = size * 236 / 1024
    let rayOuter = size * 300 / 1024
    for i in 0..<8 {
        let angle = CGFloat(i) * .pi / 4
        let start = CGPoint(x: cx + cos(angle) * rayInner, y: cy + sin(angle) * rayInner)
        let end = CGPoint(x: cx + cos(angle) * rayOuter, y: cy + sin(angle) * rayOuter)
        context.move(to: start)
        context.addLine(to: end)
    }
    context.replacePathWithStrokedPath()
    context.clip()
    context.drawLinearGradient(markGradient, start: .zero, end: CGPoint(x: size, y: size), options: [])
    context.restoreGState()

    let core = size * 78 / 1024
    context.addEllipse(in: CGRect(x: cx - core, y: cy - core, width: core * 2, height: core * 2))
    context.clip()
    context.drawLinearGradient(markGradient, start: .zero, end: CGPoint(x: size, y: size), options: [])

    return context.makeImage()!
}

func writePNG(_ image: CGImage, to url: URL) {
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, image, nil)
    CGImageDestinationFinalize(dest)
}

let sizes: [(String, CGFloat)] = [
    ("AppIcon-16.png", 16),
    ("AppIcon-16@2x.png", 32),
    ("AppIcon-32.png", 32),
    ("AppIcon-32@2x.png", 64),
    ("AppIcon-128.png", 128),
    ("AppIcon-128@2x.png", 256),
    ("AppIcon-256.png", 256),
    ("AppIcon-256@2x.png", 512),
    ("AppIcon-512.png", 512),
    ("AppIcon-512@2x.png", 1024)
]

try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
for (name, size) in sizes {
    writePNG(render(size: size), to: dest.appendingPathComponent(name))
}

writePNG(render(size: 1024), to: dest.appendingPathComponent("AppIcon-1024.png"))
print("Wrote icons to \(dest.path)")
