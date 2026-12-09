import AppKit

// The installer background: the notch across the top, the drag in the middle,
// and the one command an unsigned first launch needs at the bottom. Drawn in
// code for the same reason as the icon, so the repository keeps no binary.
let width: CGFloat = 640
let height: CGFloat = 400

// The window is laid out from its top edge, the drawing from its bottom one.
func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect {
    NSRect(x: x, y: height - y - h, width: w, height: h)
}

func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
    NSPoint(x: x, y: height - y)
}

func centered(_ text: String, _ font: NSFont, _ color: NSColor, y: CGFloat) -> NSRect {
    let string = NSAttributedString(
        string: text,
        attributes: [.font: font, .foregroundColor: color]
    )
    let size = string.size()
    let rect = box((width - size.width) / 2, y, size.width, size.height)
    string.draw(in: rect)
    return rect
}

func draw(scale: CGFloat, version: String) -> Data {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: Int(width * scale),
        pixelsHigh: Int(height * scale),
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    // Past this transform everything is in points, at either density.
    let zoom = NSAffineTransform()
    zoom.scale(by: scale)
    zoom.concat()

    NSGradient(
        starting: NSColor(srgbRed: 0.086, green: 0.094, blue: 0.114, alpha: 1),
        ending: NSColor(srgbRed: 0.039, green: 0.043, blue: 0.055, alpha: 1)
    )?.draw(in: box(0, 0, width, height), angle: -90)

    // A trace of the status light, so the plate is not flat black.
    let glow = NSColor(srgbRed: 0.455, green: 0.784, blue: 0.467, alpha: 1)
    NSGradient(colors: [glow.withAlphaComponent(0.12), glow.withAlphaComponent(0)])?
        .draw(
            fromCenter: point(width / 2, 0),
            radius: 0,
            toCenter: point(width / 2, 0),
            radius: 300,
            options: []
        )

    // The notch itself: straight across the top, round where it ends.
    let notch = box((width - 236) / 2, 0, 236, 38)
    let corner: CGFloat = 19
    let shape = NSBezierPath()
    shape.move(to: NSPoint(x: notch.minX, y: notch.maxY))
    shape.line(to: NSPoint(x: notch.minX, y: notch.minY + corner))
    shape.appendArc(
        withCenter: NSPoint(x: notch.minX + corner, y: notch.minY + corner),
        radius: corner,
        startAngle: 180,
        endAngle: 270
    )
    shape.line(to: NSPoint(x: notch.maxX - corner, y: notch.minY))
    shape.appendArc(
        withCenter: NSPoint(x: notch.maxX - corner, y: notch.minY + corner),
        radius: corner,
        startAngle: 270,
        endAngle: 360
    )
    shape.line(to: NSPoint(x: notch.maxX, y: notch.maxY))
    shape.close()
    NSColor.black.setFill()
    shape.fill()

    // Inside it, the pill the app actually shows: the dot and the command.
    glow.setFill()
    NSBezierPath(ovalIn: box(notch.minX + 30, 13, 12, 12)).fill()
    NSColor(white: 1, alpha: 0.82).setFill()
    NSBezierPath(roundedRect: box(notch.minX + 58, 14.5, 96, 9), xRadius: 4.5, yRadius: 4.5).fill()

    _ = centered(
        "Mantel",
        .systemFont(ofSize: 15, weight: .semibold),
        NSColor(white: 1, alpha: 0.9),
        y: 54
    )
    if !version.isEmpty {
        _ = centered(
            version,
            .systemFont(ofSize: 10.5, weight: .regular),
            NSColor(white: 1, alpha: 0.3),
            y: 76
        )
    }

    // Two wells where Finder will park the icons, and the drag between them.
    for x: CGFloat in [168, 472] {
        let well = box(x - 68, 132, 136, 136)
        let path = NSBezierPath(roundedRect: well, xRadius: 32, yRadius: 32)
        NSColor(white: 1, alpha: 0.03).setFill()
        path.fill()
        NSColor(white: 1, alpha: 0.06).setStroke()
        path.lineWidth = 1
        path.stroke()
    }

    let arrow = NSBezierPath()
    arrow.move(to: point(252, 200))
    arrow.line(to: point(388, 200))
    arrow.move(to: point(376, 191))
    arrow.line(to: point(388, 200))
    arrow.line(to: point(376, 209))
    arrow.lineWidth = 2
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    NSColor(white: 1, alpha: 0.2).setStroke()
    arrow.stroke()

    _ = centered(
        "Drag Mantel to Applications",
        .systemFont(ofSize: 12.5, weight: .medium),
        NSColor(white: 1, alpha: 0.5),
        y: 304
    )
    _ = centered(
        "The build is not signed, so the first launch needs",
        .systemFont(ofSize: 11, weight: .regular),
        NSColor(white: 1, alpha: 0.3),
        y: 332
    )

    // The command on a chip, so it reads as something to type.
    let command = NSAttributedString(
        string: "xattr -dr com.apple.quarantine /Applications/Mantel.app",
        attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 10.5, weight: .regular),
            .foregroundColor: NSColor(white: 1, alpha: 0.45),
        ]
    )
    let text = command.size()
    let chip = box((width - text.width - 28) / 2, 352, text.width + 28, 24)
    NSColor(white: 1, alpha: 0.05).setFill()
    NSBezierPath(roundedRect: chip, xRadius: 12, yRadius: 12).fill()
    command.draw(in: box(chip.minX + 14, 352 + (24 - text.height) / 2, text.width, text.height))

    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])!
}

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
let version = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : ""
try? FileManager.default.removeItem(at: folder)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
try draw(scale: 1, version: version).write(to: folder.appending(path: "background.png"))
try draw(scale: 2, version: version).write(to: folder.appending(path: "background@2x.png"))
