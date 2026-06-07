import AppKit
import Darwin
import Foundation

private func main() throws {
    let outputURL: URL
    if CommandLine.arguments.count > 1 {
        outputURL = URL(fileURLWithPath: CommandLine.arguments[1])
    } else {
        outputURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("AppIcon.icns")
    }

    let temporaryRoot = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("github-widget-icon-\(UUID().uuidString)")
    let iconsetURL = temporaryRoot.appendingPathComponent("AppIcon.iconset")

    try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)
    defer {
        if ProcessInfo.processInfo.environment["GITHUB_WIDGET_KEEP_ICONSET"] != "1" {
            try? FileManager.default.removeItem(at: temporaryRoot)
        } else {
            print("Kept iconset at \(iconsetURL.path)")
        }
    }

    let variants: [(points: Int, scale: Int, name: String)] = [
        (16, 1, "icon_16x16.png"),
        (16, 2, "icon_16x16@2x.png"),
        (32, 1, "icon_32x32.png"),
        (32, 2, "icon_32x32@2x.png"),
        (128, 1, "icon_128x128.png"),
        (128, 2, "icon_128x128@2x.png"),
        (256, 1, "icon_256x256.png"),
        (256, 2, "icon_256x256@2x.png"),
        (512, 1, "icon_512x512.png"),
        (512, 2, "icon_512x512@2x.png")
    ]

    for variant in variants {
        let pixels = variant.points * variant.scale
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixels,
            pixelsHigh: pixels,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )

        guard let rep else {
            throw CocoaError(.fileWriteUnknown)
        }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        drawIcon(size: CGFloat(pixels))
        NSGraphicsContext.current?.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()

        guard let png = rep.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }

        try png.write(to: iconsetURL.appendingPathComponent(variant.name))
    }

    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    process.arguments = ["-c", "icns", "-o", outputURL.path, iconsetURL.path]
    try process.run()
    process.waitUntilExit()

    if process.terminationStatus != 0 {
        throw CocoaError(.fileWriteUnknown)
    }
}

private func drawIcon(size: CGFloat) {
    let rect = NSRect(x: 0, y: 0, width: size, height: size)

    NSColor(calibratedRed: 0.07, green: 0.08, blue: 0.10, alpha: 1).setFill()
    NSBezierPath(roundedRect: rect, xRadius: size * 0.20, yRadius: size * 0.20).fill()

    NSColor(calibratedRed: 0.12, green: 0.28, blue: 0.52, alpha: 1).setFill()
    NSBezierPath(
        roundedRect: rect.insetBy(dx: size * 0.12, dy: size * 0.12),
        xRadius: size * 0.14,
        yRadius: size * 0.14
    ).fill()

    NSColor(calibratedRed: 0.58, green: 0.95, blue: 0.72, alpha: 1).setFill()
    let dotSize = size * 0.18
    NSBezierPath(ovalIn: NSRect(x: size * 0.62, y: size * 0.20, width: dotSize, height: dotSize)).fill()

    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = .center
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: size * 0.36, weight: .bold),
        .foregroundColor: NSColor.white,
        .paragraphStyle: paragraph
    ]
    ("PR" as NSString).draw(
        in: NSRect(x: 0, y: size * 0.31, width: size, height: size * 0.42),
        withAttributes: attributes
    )
}

do {
    try main()
    exit(0)
} catch {
    fputs("GenerateAppIcon failed: \(error.localizedDescription)\n", stderr)
    exit(1)
}
