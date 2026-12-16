#!/usr/bin/env swift
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Renders a crisp astronomical reticle & Polaris star AppIcon.icns directly
// using Apple ICNS PNG chunk format (no external dependencies or iconutil required).
let args = CommandLine.arguments
let outIcnsPath = args.count > 1 ? args[1] : "dist/AppIcon.icns"
let outIcnsURL = URL(fileURLWithPath: outIcnsPath)

let icnsChunks: [(type: String, size: Int)] = [
    ("icp4", 16),
    ("icp5", 32),
    ("icp6", 64),
    ("ic07", 128),
    ("ic08", 256),
    ("ic09", 512),
    ("ic10", 1024),
    ("ic11", 32),
    ("ic12", 64),
    ("ic13", 256),
    ("ic14", 512),
]

func renderPNG(size: Int) throws -> Data {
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
    ) else {
        throw NSError(domain: "AppIcon", code: 1)
    }

    let rect = CGRect(x: 0, y: 0, width: s, height: s)
    let cardRect = rect.insetBy(dx: s * 0.06, dy: s * 0.06)
    let path = CGPath(roundedRect: cardRect, cornerWidth: s * 0.22, cornerHeight: s * 0.22, transform: nil)
    ctx.addPath(path)
    ctx.clip()

    let colors = [
        CGColor(red: 0.11, green: 0.20, blue: 0.42, alpha: 1.0),
        CGColor(red: 0.03, green: 0.06, blue: 0.14, alpha: 1.0)
    ] as CFArray
    let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 1.0])!
    let center = CGPoint(x: s * 0.5, y: s * 0.5)
    ctx.drawRadialGradient(grad, startCenter: center, startRadius: 0, endCenter: center, endRadius: s * 0.65, options: [.drawsAfterEndLocation])

    ctx.setStrokeColor(CGColor(red: 0.52, green: 0.78, blue: 1.0, alpha: 0.65))
    ctx.setLineWidth(max(1.0, s * 0.025))
    ctx.strokeEllipse(in: CGRect(x: s * 0.22, y: s * 0.22, width: s * 0.56, height: s * 0.56))
    ctx.setStrokeColor(CGColor(red: 0.68, green: 0.88, blue: 1.0, alpha: 0.35))
    ctx.setLineWidth(max(0.75, s * 0.015))
    ctx.strokeEllipse(in: CGRect(x: s * 0.33, y: s * 0.33, width: s * 0.34, height: s * 0.34))

    ctx.setStrokeColor(CGColor(red: 0.58, green: 0.82, blue: 1.0, alpha: 0.85))
    ctx.setLineWidth(max(1.0, s * 0.022))
    let ticks: [(CGPoint, CGPoint)] = [
        (CGPoint(x: s * 0.5, y: s * 0.14), CGPoint(x: s * 0.5, y: s * 0.36)),
        (CGPoint(x: s * 0.5, y: s * 0.64), CGPoint(x: s * 0.5, y: s * 0.86)),
        (CGPoint(x: s * 0.14, y: s * 0.5), CGPoint(x: s * 0.36, y: s * 0.5)),
        (CGPoint(x: s * 0.64, y: s * 0.5), CGPoint(x: s * 0.86, y: s * 0.5)),
    ]
    for (p1, p2) in ticks {
        ctx.move(to: p1)
        ctx.addLine(to: p2)
        ctx.strokePath()
    }

    ctx.setFillColor(CGColor(red: 1.0, green: 0.96, blue: 0.82, alpha: 1.0))
    let star = CGMutablePath()
    let rOuter = s * 0.14
    let rInner = s * 0.032
    for i in 0..<8 {
        let angle = CGFloat(i) * .pi / 4.0
        let r = (i % 2 == 0) ? rOuter : rInner
        let pt = CGPoint(x: s * 0.5 + r * cos(angle), y: s * 0.5 + r * sin(angle))
        if i == 0 { star.move(to: pt) } else { star.addLine(to: pt) }
    }
    star.closeSubpath()
    ctx.addPath(star)
    ctx.fillPath()

    let data = NSMutableData()
    guard let image = ctx.makeImage(),
          let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
        throw NSError(domain: "AppIcon", code: 2)
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else {
        throw NSError(domain: "AppIcon", code: 3)
    }
    return data as Data
}

func appendUInt32BigEndian(_ data: inout Data, _ value: UInt32) {
    var be = value.bigEndian
    withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
}

var cache: [Int: Data] = [:]
var body = Data()
for (chunkType, px) in icnsChunks {
    let png: Data
    if let existing = cache[px] {
        png = existing
    } else {
        png = try renderPNG(size: px)
        cache[px] = png
    }
    body.append(contentsOf: chunkType.utf8)
    appendUInt32BigEndian(&body, UInt32(8 + png.count))
    body.append(png)
}

var icns = Data("icns".utf8)
appendUInt32BigEndian(&icns, UInt32(8 + body.count))
icns.append(body)

try FileManager.default.createDirectory(at: outIcnsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
try icns.write(to: outIcnsURL, options: [.atomic])
print("Generated \(outIcnsURL.path) (\(icns.count) bytes)")
