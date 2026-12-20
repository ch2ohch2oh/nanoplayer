// Draws the app icon: a play mark as a low sun, the only warm thing in a night-blue scene.
// Usage: swift Tools/icon.swift Resources/AppIcon.icns
import AppKit
import SwiftUI

let space = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [CGFloat(hex >> 16 & 255) / 255, CGFloat(hex >> 8 & 255) / 255, CGFloat(hex & 255) / 255, alpha])!
}

/// A vertical gradient; stops are (y, color) from the top down.
func fade(_ g: CGContext, _ stops: [(CGFloat, CGColor)]) {
    let top = stops.first!.0, bottom = stops.last!.0
    let gradient = CGGradient(colorsSpace: space, colors: stops.map(\.1) as CFArray, locations: stops.map { (top - $0.0) / (top - bottom) })!
    g.drawLinearGradient(gradient, start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: bottom), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

/// A rounded play mark around its visual centre.
func playMark(_ center: CGPoint, reach: CGFloat, corner: CGFloat) -> CGPath {
    let p = (0..<3).map { i -> CGPoint in
        let a = CGFloat(i) * 2 * .pi / 3
        return CGPoint(x: center.x + reach * cos(a), y: center.y + reach * sin(a))
    }
    let path = CGMutablePath()
    path.move(to: CGPoint(x: (p[2].x + p[0].x) / 2, y: (p[2].y + p[0].y) / 2))
    for i in 0..<3 { path.addArc(tangent1End: p[i], tangent2End: p[(i + 1) % 3], radius: corner) }
    path.closeSubpath()
    return path
}

func icon(_ pixels: Int) -> CGImage {
    let g = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let k = CGFloat(pixels) / 1024
    g.scaleBy(x: k, y: k)
    let tiny = pixels <= 32
    let tile = RoundedRectangle(cornerRadius: 185, style: .continuous).path(in: CGRect(x: 100, y: 100, width: 824, height: 824)).cgPath
    let horizon: CGFloat = tiny ? 320 : 356

    g.saveGState()
    g.setShadow(offset: CGSize(width: 0, height: -10 * k), blur: 24 * k, color: color(0, 0.3))
    g.addPath(tile); g.setFillColor(color(0x1B2540)); g.fillPath()
    g.restoreGState()

    g.addPath(tile); g.clip()
    // Sky and water never overlap, so no sky shows through at the bottom edge.
    g.saveGState()
    g.clip(to: CGRect(x: 0, y: horizon, width: 1024, height: 1024))
    fade(g, [(924, color(0x222B3C)), (horizon, color(0x4C5C78))])

    let mark = playMark(CGPoint(x: tiny ? 478 : 480, y: tiny ? 530 : 552), reach: tiny ? 310 : 256, corner: tiny ? 60 : 54)
    g.restoreGState()

    g.saveGState()
    g.clip(to: CGRect(x: 0, y: 0, width: 1024, height: horizon))
    fade(g, [(horizon, color(0x1C2433)), (100, color(0x131925))])
    if !tiny {
        for (y, width, alpha) in [(306, 250, 0.85), (254, 170, 0.6), (202, 92, 0.38)] as [(CGFloat, CGFloat, CGFloat)] {
            g.addPath(CGPath(roundedRect: CGRect(x: 512 - width / 2, y: y, width: width, height: 20), cornerWidth: 10, cornerHeight: 10, transform: nil))
            g.setFillColor(color(0xFFCB8C, alpha)); g.fillPath()
        }
    }
    g.restoreGState()

    g.saveGState()
    g.addPath(mark); g.clip()
    fade(g, [(780, color(0xFFE3B8)), (330, color(0xFFCB8C))])
    g.restoreGState()

    // A thin edge of light.
    g.addPath(tile); g.setLineWidth(5); g.replacePathWithStrokedPath(); g.clip()
    fade(g, [(924, color(0xFFFFFF, 0.34)), (420, color(0xFFFFFF, 0.06))])
    return g.makeImage()!
}

let output = URL(fileURLWithPath: CommandLine.arguments[1])
let set = FileManager.default.temporaryDirectory.appendingPathComponent("NanoPlayer-\(ProcessInfo.processInfo.processIdentifier).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        try NSBitmapImageRep(cgImage: icon(size * scale)).representation(using: .png, properties: [:])!.write(to: set.appendingPathComponent(name))
    }
}
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", set.path, "-o", output.path]
try tool.run()
tool.waitUntilExit()
try FileManager.default.removeItem(at: set)
exit(tool.terminationStatus)
