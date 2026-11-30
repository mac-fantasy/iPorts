import AppKit

/// Original iPorts mark: a USB-C receptacle connected to three telemetry nodes.
/// The same vector geometry produces the application, panel and menu bar icons.
@MainActor
enum BrandIcon {
    static let menuBarSize = NSSize(width: 24, height: 20)
    private static let applicationMark = markPath(compact: false)
    private static let menuBarMark = markPath(compact: true)

    static func applicationImage(size: CGFloat = 40) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            context.scaleBy(x: rect.width / 1_024, y: rect.height / 1_024)
            drawApplication(in: context)
            context.restoreGState()
            return true
        }
    }

    static func menuBarImage() -> NSImage {
        let image = NSImage(size: menuBarSize)
        for scale in [1, 2, 3] {
            if let bitmap = try? bitmap(size: menuBarSize, scale: scale, drawing: drawMenuBar) {
                image.addRepresentation(bitmap)
            }
        }
        // Keep the requested white appearance instead of macOS recoloring a template.
        image.isTemplate = false
        image.accessibilityDescription = "iPorts · 端口连接与功率监测"
        return image
    }

    static func bitmap(
        size: NSSize, scale: Int = 1, drawing: (CGContext) -> Void
    ) throws -> NSBitmapImageRep {
        guard
            let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale,
                pixelsHigh: Int(size.height) * scale,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            ), let graphics = NSGraphicsContext(bitmapImageRep: bitmap)
        else { throw CocoaError(.fileWriteUnknown) }
        bitmap.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        graphics.cgContext.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        drawing(graphics.cgContext)
        NSGraphicsContext.restoreGraphicsState()
        return bitmap
    }

    static func drawApplication(in context: CGContext) {
        context.saveGState()
        let background = CGPath(
            roundedRect: CGRect(x: 60, y: 60, width: 904, height: 904),
            cornerWidth: 202, cornerHeight: 202, transform: nil)
        context.setShadow(
            offset: CGSize(width: 0, height: -8), blur: 18,
            color: NSColor.black.withAlphaComponent(0.2).cgColor)
        context.setFillColor(color(0x10242C).cgColor)
        context.addPath(background)
        context.fillPath()
        context.setShadow(offset: .zero, blur: 0)
        context.saveGState()
        context.addPath(background)
        context.clip()
        gradient(
            in: context, colors: [color(0x25454B), color(0x0A171F)],
            from: CGPoint(x: 180, y: 980), to: CGPoint(x: 850, y: 70))
        context.restoreGState()
        context.addPath(background)
        context.setStrokeColor(NSColor.white.withAlphaComponent(0.13).cgColor)
        context.setLineWidth(2)
        context.strokePath()

        context.translateBy(x: 160, y: 224)
        context.scaleBy(x: 32, y: 32)
        let mark = applicationMark
        context.addPath(mark)
        context.setFillColor(color(0x78EBC9).cgColor)
        context.fillPath()
        context.addPath(mark)
        context.clip()
        gradient(
            in: context, colors: [color(0xB2FFE6), color(0x53DAB6), color(0x39B7BE)],
            from: CGPoint(x: 3, y: 17), to: CGPoint(x: 21, y: 0))
        context.restoreGState()
    }

    static func drawMenuBar(in context: CGContext) {
        context.saveGState()
        context.translateBy(x: 1, y: 1)
        context.addPath(menuBarMark)
        context.setFillColor(NSColor.white.cgColor)
        context.fillPath()
        context.restoreGState()
    }

    static func svg(application: Bool) -> String {
        let mark = svgPath(application ? applicationMark : menuBarMark)
        if !application {
            return """
                <svg xmlns="http://www.w3.org/2000/svg" width="24" height="20" viewBox="0 0 24 20">
                  <title>iPorts — monochrome white menu bar icon</title>
                  <path transform="translate(1 1)" fill="#fff" d="\(mark)"/>
                </svg>
                """
        }
        return """
            <svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
              <title>iPorts — port connections and power telemetry</title>
              <defs>
                <linearGradient id="surface" x1="180" y1="44" x2="850" y2="954" gradientUnits="userSpaceOnUse">
                  <stop stop-color="#25454b"/><stop offset="1" stop-color="#0a171f"/>
                </linearGradient>
                <linearGradient id="mark" x1="3" y1="17" x2="21" y2="0" gradientUnits="userSpaceOnUse">
                  <stop stop-color="#b2ffe6"/><stop offset=".5" stop-color="#53dab6"/><stop offset="1" stop-color="#39b7be"/>
                </linearGradient>
              </defs>
              <rect x="60" y="60" width="904" height="904" rx="202" fill="url(#surface)" stroke="#fff" stroke-opacity=".13" stroke-width="2"/>
              <path transform="translate(160 800) scale(32 -32)" fill="url(#mark)" d="\(mark)"/>
            </svg>
            """
    }

    private static func markPath(compact: Bool) -> CGPath {
        let port = CGPath(
            roundedRect: CGRect(x: 1.5, y: 4.5, width: 11, height: 9),
            cornerWidth: 4.5, cornerHeight: 4.5, transform: nil)
        var result = port.copy(
            strokingWithWidth: compact ? 1.6 : 1.7,
            lineCap: .round, lineJoin: .round, miterLimit: 1)
        let branches = CGMutablePath()
        branches.move(to: CGPoint(x: 12.5, y: 9))
        branches.addLine(to: CGPoint(x: 20.3, y: 9))
        for direction: CGFloat in [-1, 1] {
            branches.move(to: CGPoint(x: 13, y: 9))
            branches.addLine(to: CGPoint(x: 14.4, y: 9))
            branches.addCurve(
                to: CGPoint(x: 16.4, y: 9 + direction * 2),
                control1: CGPoint(x: 15.7, y: 9),
                control2: CGPoint(x: 16.4, y: 9 + direction * 0.7))
            branches.addLine(to: CGPoint(x: 16.4, y: 9 + direction * 3.6))
            branches.addCurve(
                to: CGPoint(x: 18.4, y: 9 + direction * 5.6),
                control1: CGPoint(x: 16.4, y: 9 + direction * 4.9),
                control2: CGPoint(x: 17.1, y: 9 + direction * 5.6))
            branches.addLine(to: CGPoint(x: 20.3, y: 9 + direction * 5.6))
        }
        result = result.union(
            branches.copy(
                strokingWithWidth: compact ? 1.5 : 1.6,
                lineCap: .round, lineJoin: .round, miterLimit: 1))
        result = result.union(
            CGPath(
                roundedRect: CGRect(x: 4, y: 8.1, width: 6, height: 1.8),
                cornerWidth: 0.9, cornerHeight: 0.9, transform: nil))
        for y: CGFloat in [3.4, 9, 14.6] {
            result = result.union(
                CGPath(
                    ellipseIn: CGRect(x: 19, y: y - 1.3, width: 2.6, height: 2.6),
                    transform: nil))
        }
        return result
    }

    private static func gradient(in context: CGContext, colors: [NSColor], from: CGPoint, to: CGPoint) {
        guard
            let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors.map(\.cgColor) as CFArray, locations: nil)
        else { return }
        context.drawLinearGradient(
            gradient, start: from, end: to,
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    private static func color(_ rgb: UInt32) -> NSColor {
        NSColor(
            calibratedRed: CGFloat((rgb >> 16) & 255) / 255,
            green: CGFloat((rgb >> 8) & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }

    private static func svgPath(_ path: CGPath) -> String {
        var commands: [String] = []
        func point(_ value: CGPoint) -> String { "\(value.x) \(value.y)" }
        path.applyWithBlock { element in
            let element = element.pointee
            switch element.type {
            case .moveToPoint: commands.append("M\(point(element.points[0]))")
            case .addLineToPoint: commands.append("L\(point(element.points[0]))")
            case .addQuadCurveToPoint:
                commands.append("Q\(point(element.points[0])) \(point(element.points[1]))")
            case .addCurveToPoint:
                commands.append(
                    "C\(point(element.points[0])) \(point(element.points[1])) \(point(element.points[2]))")
            case .closeSubpath: commands.append("Z")
            @unknown default: break
            }
        }
        return commands.joined(separator: " ")
    }
}
