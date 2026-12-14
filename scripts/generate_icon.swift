import AppKit
import CoreGraphics

let outputPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.icns"

let chunks: [(String, Int)] = [
    ("icp4", 16),
    ("ic11", 32),
    ("icp5", 32),
    ("ic12", 64),
    ("icp6", 64),
    ("ic07", 128),
    ("ic13", 256),
    ("ic08", 256),
    ("ic14", 512),
    ("ic09", 512),
    ("ic10", 1024),
]

func renderPNG(size: Int) -> Data? {
    let s = CGFloat(size)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    let inset = s * 0.08
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = rect.width * 0.225
    let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()

    let colors = [
        CGColor(red: 0.11, green: 0.36, blue: 0.78, alpha: 1.0),
        CGColor(red: 0.07, green: 0.62, blue: 0.72, alpha: 1.0)
    ] as CFArray
    if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            grad,
            start: CGPoint(x: rect.minX, y: rect.maxY),
            end: CGPoint(x: rect.maxX, y: rect.minY),
            options: []
        )
    }
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(path)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.22))
    ctx.setLineWidth(max(1, s * 0.015))
    ctx.strokePath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.95))
    ctx.setLineWidth(max(1.5, s * 0.075))
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)

    let y1 = s * 0.60
    let leftX = s * 0.28
    let rightX = s * 0.72
    let head = s * 0.11
    ctx.move(to: CGPoint(x: leftX, y: y1))
    ctx.addLine(to: CGPoint(x: rightX, y: y1))
    ctx.move(to: CGPoint(x: rightX - head, y: y1 + head))
    ctx.addLine(to: CGPoint(x: rightX, y: y1))
    ctx.addLine(to: CGPoint(x: rightX - head, y: y1 - head))

    let y2 = s * 0.40
    ctx.move(to: CGPoint(x: rightX, y: y2))
    ctx.addLine(to: CGPoint(x: leftX, y: y2))
    ctx.move(to: CGPoint(x: leftX + head, y: y2 + head))
    ctx.addLine(to: CGPoint(x: leftX, y: y2))
    ctx.addLine(to: CGPoint(x: leftX + head, y: y2 - head))

    ctx.strokePath()
    ctx.restoreGState()

    guard let image = ctx.makeImage() else { return nil }
    let rep = NSBitmapImageRep(cgImage: image)
    return rep.representation(using: .png, properties: [:])
}

var body = Data()
for (tag, px) in chunks {
    guard let png = renderPNG(size: px), let tagData = tag.data(using: .ascii) else { continue }
    var chunkLen = UInt32(8 + png.count).bigEndian
    body.append(tagData)
    withUnsafeBytes(of: &chunkLen) { body.append(contentsOf: $0) }
    body.append(png)
}

var icns = Data("icns".utf8)
var totalLen = UInt32(8 + body.count).bigEndian
withUnsafeBytes(of: &totalLen) { icns.append(contentsOf: $0) }
icns.append(body)

try icns.write(to: URL(fileURLWithPath: outputPath))
