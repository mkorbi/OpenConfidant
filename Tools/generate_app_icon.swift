#!/usr/bin/env swift
//
// Generates OpenConfidant's app icon: a white waveform on a blue "squircle",
// rendered at every macOS AppIcon size. Reproducible — no external art.
//
// Usage: swift Tools/generate_app_icon.swift <AppIcon.appiconset dir>
//
import AppKit

func makeIcon(px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: s, height: s)

    NSGraphicsContext.saveGraphicsState()
    let gctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = gctx
    let cg = gctx.cgContext

    cg.clear(CGRect(x: 0, y: 0, width: s, height: s))

    // Rounded-rect "squircle" with macOS icon padding.
    let pad = s * 0.095
    let rect = CGRect(x: pad, y: pad, width: s - 2 * pad, height: s - 2 * pad)
    let radius = rect.width * 0.2237
    let squircle = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    cg.saveGState()
    cg.addPath(squircle)
    cg.clip()

    // Vertical gradient background.
    let colors = [
        CGColor(red: 0.31, green: 0.55, blue: 1.00, alpha: 1),
        CGColor(red: 0.15, green: 0.33, blue: 0.92, alpha: 1),
    ] as CFArray
    let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
    cg.drawLinearGradient(gradient,
                          start: CGPoint(x: rect.midX, y: rect.maxY),
                          end: CGPoint(x: rect.midX, y: rect.minY),
                          options: [])

    // White waveform bars.
    let heights: [CGFloat] = [0.40, 0.64, 0.88, 1.00, 0.88, 0.64, 0.40]
    let usableW = rect.width * 0.60
    let spacing = usableW / CGFloat(heights.count)
    let barW = spacing * 0.44
    let maxH = rect.height * 0.52
    let startX = rect.midX - usableW / 2 + (spacing - barW) / 2
    cg.setFillColor(CGColor(gray: 1, alpha: 1))
    for (i, factor) in heights.enumerated() {
        let h = maxH * factor
        let x = startX + CGFloat(i) * spacing
        let bar = CGRect(x: x, y: rect.midY - h / 2, width: barW, height: h)
        cg.addPath(CGPath(roundedRect: bar, cornerWidth: barW / 2, cornerHeight: barW / 2, transform: nil))
        cg.fillPath()
    }
    cg.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

guard CommandLine.arguments.count > 1 else {
    FileHandle.standardError.write(Data("error: output dir required\n".utf8))
    exit(1)
}
let outDir = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

let entries: [(name: String, px: Int)] = [
    ("icon_16", 16), ("icon_16@2x", 32),
    ("icon_32", 32), ("icon_32@2x", 64),
    ("icon_128", 128), ("icon_128@2x", 256),
    ("icon_256", 256), ("icon_256@2x", 512),
    ("icon_512", 512), ("icon_512@2x", 1024),
]

var cache: [Int: Data] = [:]
for entry in entries {
    let data = cache[entry.px] ?? makeIcon(px: entry.px)
    cache[entry.px] = data
    let url = outDir.appendingPathComponent("\(entry.name).png")
    try data.write(to: url)
    print("wrote \(entry.name).png (\(entry.px)px, \(data.count) bytes)")
}
