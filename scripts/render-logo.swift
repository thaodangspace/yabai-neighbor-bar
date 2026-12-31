#!/usr/bin/env swift
import AppKit

// Run with `swift scripts/render-logo.swift [output.png]`.
let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let output = CommandLine.arguments.dropFirst().first.map { URL(fileURLWithPath: $0) }
    ?? root.appendingPathComponent("assets/logo.png")
let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!

func color(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}

func tile(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat,
          radius: CGFloat, top: Int, bottom: Int) {
    let path = NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h),
                            xRadius: radius, yRadius: radius)
    NSGradient(starting: color(bottom), ending: color(top))!.draw(in: path, angle: 90)
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)!
NSGraphicsContext.current!.cgContext.clear(CGRect(x: 0, y: 0, width: 1024, height: 1024))
tile(100, 100, 824, 824, radius: 188, top: 0x263451, bottom: 0x091125)

// Two neighboring Spaces flank the active, underlined Space.
for x: CGFloat in [180, 690] {
    tile(x, 410, 154, 260, radius: 40, top: 0x849cc3, bottom: 0x48618a)
}
tile(374, 366, 276, 348, radius: 56, top: 0x94fff0, bottom: 0x21b9df)
tile(416, 278, 192, 36, radius: 18, top: 0x94fff0, bottom: 0x59e5ef)
NSGraphicsContext.restoreGraphicsState()

try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
try bitmap.representation(using: .png, properties: [:])!.write(to: output, options: .atomic)
print(output.path)
