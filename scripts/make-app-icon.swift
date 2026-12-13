#!/usr/bin/env swift
// Draws the VoiceBar app icon and writes Resources/AppIcon.icns.
//
//   swift scripts/make-app-icon.swift [output.icns] [preview.png]
//
// The icon follows Apple's macOS template: a 1024 canvas with an 824-point continuous-corner body, so macOS 26+
// shows it as-is instead of shrinking it onto a grey tile. Colours come from docs/design (dark background, blue
// accent). The waveform is drawn here rather than taken from SF Symbols, whose licence excludes app icons.

import AppKit
import SwiftUI

let canvas: CGFloat = 1024
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let cornerRadius: CGFloat = 185.4

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

func drawIcon(in context: CGContext) {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).path(in: body).cgPath

    // Soft shadow under the body, as in Apple's template.
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -10), blur: 28, color: color(0x000000, 0.35))
    context.addPath(shape)
    context.setFillColor(color(0x121317))
    context.fillPath()
    context.restoreGState()

    // Body: dark vertical gradient, lighter at the top.
    context.saveGState()
    context.addPath(shape)
    context.clip()
    let background = CGGradient(
        colorsSpace: space,
        colors: [color(0x2A2D36), color(0x121317)] as CFArray,
        locations: [0, 1]
    )!
    context.drawLinearGradient(
        background,
        start: CGPoint(x: body.midX, y: body.maxY),
        end: CGPoint(x: body.midX, y: body.minY),
        options: []
    )

    // A faint blue glow behind the waveform.
    let glow = CGGradient(
        colorsSpace: space,
        colors: [color(0x2F6FE8, 0.28), color(0x2F6FE8, 0)] as CFArray,
        locations: [0, 1]
    )!
    context.drawRadialGradient(
        glow,
        startCenter: CGPoint(x: body.midX, y: body.midY), startRadius: 0,
        endCenter: CGPoint(x: body.midX, y: body.midY), endRadius: 460,
        options: []
    )
    context.restoreGState()

    // Hairline highlight along the edge so the icon holds its shape on dark backgrounds.
    context.saveGState()
    context.addPath(shape)
    context.clip()
    context.addPath(RoundedRectangle(cornerRadius: cornerRadius - 3, style: .continuous)
        .path(in: body.insetBy(dx: 3, dy: 3)).cgPath)
    context.setLineWidth(6)
    context.setStrokeColor(color(0xFFFFFF, 0.08))
    context.strokePath()
    context.restoreGState()

    // Waveform: rounded bars, brighter blue at the top.
    let heights: [CGFloat] = [0.30, 0.58, 0.86, 1.0, 0.70, 0.44]
    let barWidth: CGFloat = 76
    let gap: CGFloat = 46
    let maxHeight: CGFloat = 640
    let totalWidth = CGFloat(heights.count) * barWidth + CGFloat(heights.count - 1) * gap
    var x = body.midX - totalWidth / 2

    let bars = CGMutablePath()
    for height in heights {
        let h = maxHeight * height
        let rect = CGRect(x: x, y: body.midY - h / 2, width: barWidth, height: h)
        bars.addRoundedRect(in: rect, cornerWidth: barWidth / 2, cornerHeight: barWidth / 2)
        x += barWidth + gap
    }

    context.saveGState()
    context.setShadow(offset: .zero, blur: 48, color: color(0x2F6FE8, 0.55))
    context.addPath(bars)
    context.setFillColor(color(0x2F6FE8))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(bars)
    context.clip()
    let barGradient = CGGradient(
        colorsSpace: space,
        colors: [color(0x6FA5FF), color(0x4C8DFF), color(0x2F6FE8)] as CFArray,
        locations: [0, 0.45, 1]
    )!
    context.drawLinearGradient(
        barGradient,
        start: CGPoint(x: body.midX, y: body.midY + maxHeight / 2),
        end: CGPoint(x: body.midX, y: body.midY - maxHeight / 2),
        options: []
    )
    context.restoreGState()
}

func png(pixels: Int) -> Data {
    let context = CGContext(
        data: nil,
        width: pixels,
        height: pixels,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.interpolationQuality = .high
    context.scaleBy(x: CGFloat(pixels) / canvas, y: CGFloat(pixels) / canvas)
    drawIcon(in: context)
    let rep = NSBitmapImageRep(cgImage: context.makeImage()!)
    return rep.representation(using: .png, properties: [:])!
}

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let arguments = CommandLine.arguments.dropFirst()
let output = arguments.first.map { URL(fileURLWithPath: $0) }
    ?? root.appendingPathComponent("Resources/AppIcon.icns")
let preview = arguments.dropFirst().first.map { URL(fileURLWithPath: $0) }

let fileManager = FileManager.default
let iconset = fileManager.temporaryDirectory
    .appendingPathComponent(UUID().uuidString)
    .appendingPathComponent("AppIcon.iconset")
try fileManager.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? fileManager.removeItem(at: iconset.deletingLastPathComponent()) }

for points in [16, 32, 128, 256, 512] {
    try png(pixels: points).write(to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
    try png(pixels: points * 2).write(to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}
if let preview {
    try png(pixels: 1024).write(to: preview)
}

try fileManager.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", output.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else {
    FileHandle.standardError.write("iconutil failed\n".data(using: .utf8)!)
    exit(1)
}
print("Wrote \(output.path)")
