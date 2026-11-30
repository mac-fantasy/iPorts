import AppKit
import Foundation

@main
@MainActor
struct CreateIcon {
    static func main() throws {
        guard (2...3).contains(CommandLine.arguments.count) else {
            fatalError("Usage: create-icon <output.iconset> [export-directory]")
        }
        let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for size in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let pixels = size * scale
                let bitmap = try applicationBitmap(pixels: pixels)
                let suffix = scale == 2 ? "@2x" : ""
                try save(bitmap, to: directory.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
            }
        }
        if CommandLine.arguments.count == 3 {
            try export(to: URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true))
        }
    }

    private static func applicationBitmap(pixels: Int) throws -> NSBitmapImageRep {
        try BrandIcon.bitmap(size: NSSize(width: pixels, height: pixels)) { context in
            context.scaleBy(x: CGFloat(pixels) / 1_024, y: CGFloat(pixels) / 1_024)
            BrandIcon.drawApplication(in: context)
        }
    }

    private static func save(_ bitmap: NSBitmapImageRep, to url: URL) throws {
        guard let png = bitmap.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try png.write(to: url, options: .atomic)
    }

    private static func export(to directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try save(applicationBitmap(pixels: 1_024), to: directory.appendingPathComponent("app-icon.png"))
        try BrandIcon.svg(application: true).write(
            to: directory.appendingPathComponent("app-icon.svg"),
            atomically: true, encoding: .utf8)
        try BrandIcon.svg(application: false).write(
            to: directory.appendingPathComponent("menu-bar-white.svg"),
            atomically: true, encoding: .utf8)
        for scale in [1, 2, 3] {
            let bitmap = try BrandIcon.bitmap(
                size: BrandIcon.menuBarSize, scale: scale,
                drawing: BrandIcon.drawMenuBar)
            let suffix = scale == 1 ? "" : "@\(scale)x"
            try save(bitmap, to: directory.appendingPathComponent("menu-bar-white\(suffix).png"))
        }
        try save(preview(), to: directory.appendingPathComponent("preview.png"))
    }

    private static func preview() throws -> NSBitmapImageRep {
        try BrandIcon.bitmap(size: NSSize(width: 1_200, height: 800)) { context in
            NSColor(calibratedRed: 0.045, green: 0.065, blue: 0.08, alpha: 1).setFill()
            NSBezierPath(rect: NSRect(x: 0, y: 0, width: 1_200, height: 800)).fill()
            text("iPorts", at: NSPoint(x: 80, y: 704), size: 38, color: .white, weight: .semibold)
            text("端口连接 · 拓扑 · 功率", at: NSPoint(x: 82, y: 662), size: 18, color: .lightGray)
            BrandIcon.applicationImage(size: 420).draw(in: NSRect(x: 75, y: 202, width: 420, height: 420))
            text("应用图标", at: NSPoint(x: 95, y: 154), size: 20, color: .white, weight: .medium)
            text("1024 × 1024 · PNG / SVG / ICNS", at: NSPoint(x: 95, y: 118), size: 14, color: .lightGray)

            NSColor(calibratedRed: 0.07, green: 0.10, blue: 0.12, alpha: 1).setFill()
            NSBezierPath(
                roundedRect: NSRect(x: 584, y: 112, width: 540, height: 510),
                xRadius: 26, yRadius: 26
            ).fill()
            text("菜单栏版本", at: NSPoint(x: 626, y: 560), size: 20, color: .white, weight: .medium)
            text("纯白 · 透明背景 · 保留同一图形轮廓", at: NSPoint(x: 626, y: 526), size: 14, color: .lightGray)
            context.saveGState()
            context.translateBy(x: 724, y: 298)
            context.scaleBy(x: 11, y: 11)
            BrandIcon.drawMenuBar(in: context)
            context.restoreGState()
            for (index, scale) in [1, 2, 3].enumerated() {
                let x = CGFloat(642 + index * 145)
                context.saveGState()
                context.translateBy(x: x, y: 228)
                BrandIcon.drawMenuBar(in: context)
                context.restoreGState()
                text("@\(scale)x", at: NSPoint(x: x + 38, y: 227), size: 13, color: .lightGray)
            }
            text("24 × 20 pt · PNG / SVG", at: NSPoint(x: 626, y: 162), size: 14, color: .lightGray)
            text(
                "原创矢量标识 / Original vector artwork", at: NSPoint(x: 80, y: 44), size: 12,
                color: NSColor.white.withAlphaComponent(0.4))
        }
    }

    private static func text(
        _ value: String, at point: NSPoint, size: CGFloat, color: NSColor,
        weight: NSFont.Weight = .regular
    ) {
        (value as NSString).draw(
            at: point,
            withAttributes: [
                .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color,
            ])
    }
}
