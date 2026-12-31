#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

/// 程序化生成 泊斯终端 · Berth 图标：深海石板蓝渐变底 + 极简停泊港湾提示符 `>_` 与锚点脉冲。
let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent()
let resourcesDir = root.appendingPathComponent("Resources", isDirectory: true)
let docsDir = root.appendingPathComponent("docs", isDirectory: true)
let iconsetDir = FileManager.default.temporaryDirectory.appendingPathComponent("Berth-\(UUID().uuidString).iconset", isDirectory: true)
let outputICNS = resourcesDir.appendingPathComponent("AppIcon.icns")
try FileManager.default.createDirectory(at: resourcesDir, withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: docsDir, withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: iconsetDir, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconsetDir) }

func renderIcon(pixels: Int) -> CGImage {
    let size = CGFloat(pixels)
    let space = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(
        data: nil,
        width: pixels,
        height: pixels,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!

    let inset = size * 0.088
    let card = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let cardPath = CGPath(
        roundedRect: card,
        cornerWidth: card.width * 0.2237,
        cornerHeight: card.width * 0.2237,
        transform: nil
    )

    // 卡片投影
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -size * 0.015), blur: size * 0.03, color: CGColor(gray: 0, alpha: 0.28))
    ctx.setFillColor(CGColor(colorSpace: space, components: [0.08, 0.14, 0.26, 1])!)
    ctx.addPath(cardPath)
    ctx.fillPath()
    ctx.restoreGState()

    // 深海蓝渐变背景 + 顶部玻璃内描边
    ctx.saveGState()
    ctx.addPath(cardPath)
    ctx.clip()

    let bgGrad = CGGradient(
        colorsSpace: space,
        colors: [
            CGColor(colorSpace: space, components: [0.11, 0.22, 0.42, 1])!,
            CGColor(colorSpace: space, components: [0.05, 0.09, 0.19, 1])!,
        ] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawLinearGradient(
        bgGrad,
        start: CGPoint(x: card.midX, y: card.maxY),
        end: CGPoint(x: card.midX, y: card.minY),
        options: []
    )

    // 内部柔和屏幕光晕
    let glowCenter = CGPoint(x: card.midX, y: card.maxY - card.height * 0.24)
    let glowGrad = CGGradient(
        colorsSpace: space,
        colors: [
            CGColor(colorSpace: space, components: [0.22, 0.68, 0.96, 0.26])!,
            CGColor(colorSpace: space, components: [0.22, 0.68, 0.96, 0.0])!,
        ] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawRadialGradient(
        glowGrad,
        startCenter: glowCenter,
        startRadius: 0,
        endCenter: glowCenter,
        endRadius: card.width * 0.65,
        options: []
    )

    // 内层终端窗口框（细玻璃边框）
    let innerFrame = card.insetBy(dx: card.width * 0.135, dy: card.height * 0.155)
    let innerPath = CGPath(
        roundedRect: innerFrame,
        cornerWidth: card.width * 0.11,
        cornerHeight: card.width * 0.11,
        transform: nil
    )
    ctx.setFillColor(CGColor(colorSpace: space, components: [0.04, 0.07, 0.15, 0.62])!)
    ctx.addPath(innerPath)
    ctx.fillPath()
    ctx.setStrokeColor(CGColor(colorSpace: space, components: [0.55, 0.82, 1.0, 0.32])!)
    ctx.setLineWidth(max(1.0, size * 0.012))
    ctx.addPath(innerPath)
    ctx.strokePath()

    // `>` 提示符箭头（圆角粗线，Dock 小尺寸下同样锐利）
    let strokeW = max(2.0, card.width * 0.078)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.setLineWidth(strokeW)

    let chevLeft = innerFrame.minX + innerFrame.width * 0.18
    let chevRight = innerFrame.minX + innerFrame.width * 0.42
    let chevMidY = innerFrame.midY + innerFrame.height * 0.02
    let chevSpan = innerFrame.height * 0.17

    ctx.setStrokeColor(CGColor(colorSpace: space, components: [0.32, 0.86, 0.98, 1])!)
    ctx.move(to: CGPoint(x: chevLeft, y: chevMidY + chevSpan))
    ctx.addLine(to: CGPoint(x: chevRight, y: chevMidY))
    ctx.addLine(to: CGPoint(x: chevLeft, y: chevMidY - chevSpan))
    ctx.strokePath()

    // `_` 光标横线（纯白高对比）
    let barLeft = innerFrame.minX + innerFrame.width * 0.52
    let barRight = innerFrame.minX + innerFrame.width * 0.80
    let barY = chevMidY - chevSpan
    ctx.setStrokeColor(CGColor(gray: 0.98, alpha: 1))
    ctx.move(to: CGPoint(x: barLeft, y: barY))
    ctx.addLine(to: CGPoint(x: barRight, y: barY))
    ctx.strokePath()

    // 右上角停泊连接绿点（在线连接意象）
    let dotR = max(1.5, card.width * 0.044)
    let dotCenter = CGPoint(
        x: innerFrame.maxX - innerFrame.width * 0.13,
        y: innerFrame.maxY - innerFrame.height * 0.16
    )
    ctx.setFillColor(CGColor(colorSpace: space, components: [0.22, 0.88, 0.56, 1])!)
    ctx.fillEllipse(in: CGRect(x: dotCenter.x - dotR, y: dotCenter.y - dotR, width: dotR * 2, height: dotR * 2))

    // 外卡玻璃高光描边
    ctx.addPath(cardPath)
    ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.24))
    ctx.setLineWidth(max(1.0, size * 0.009))
    ctx.strokePath()

    ctx.restoreGState()
    return ctx.makeImage()!
}

for (name, px) in [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024),
] {
    try NSBitmapImageRep(cgImage: renderIcon(pixels: px))
        .representation(using: .png, properties: [:])!
        .write(to: iconsetDir.appendingPathComponent(name), options: .atomic)
}

let docsIcon = docsDir.appendingPathComponent("icon.png")
try NSBitmapImageRep(cgImage: renderIcon(pixels: 512))
    .representation(using: .png, properties: [:])!
    .write(to: docsIcon, options: .atomic)

let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconsetDir.path, "-o", outputICNS.path]
try p.run()
p.waitUntilExit()
guard p.terminationStatus == 0 else { exit(p.terminationStatus) }
print("Generated \(outputICNS.path) and \(docsIcon.path)")
