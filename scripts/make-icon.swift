import AppKit

// The icon is the pill: a dark plate, the island across it, the status dot lit
// beside the command. Drawn in code so the repository keeps no binary.
func draw(size: CGFloat) -> Data {
    let pixels = Int(size)
    let bitmap = NSBitmapImageRep(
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
    )!

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)

    // Everything is laid out on a 1024 grid and scaled to the size asked for.
    let unit = size / 1024
    func scaled(_ value: CGFloat) -> CGFloat { value * unit }

    let plate = NSBezierPath(
        roundedRect: NSRect(x: 0, y: 0, width: size, height: size),
        xRadius: scaled(230),
        yRadius: scaled(230)
    )
    NSColor(srgbRed: 0.043, green: 0.047, blue: 0.059, alpha: 1).setFill()
    plate.fill()

    // The grid counts from the top, the drawing counts from the bottom.
    let island = NSRect(
        x: scaled(96),
        y: size - scaled(300 + 424),
        width: scaled(832),
        height: scaled(424)
    )
    let islandPath = NSBezierPath(
        roundedRect: island,
        xRadius: scaled(212),
        yRadius: scaled(212)
    )
    NSGraphicsContext.current?.saveGraphicsState()
    islandPath.addClip()
    NSGradient(
        starting: NSColor(srgbRed: 0.169, green: 0.188, blue: 0.224, alpha: 1),
        ending: NSColor(srgbRed: 0.090, green: 0.102, blue: 0.125, alpha: 1)
    )?.draw(in: island, angle: -90)
    NSGraphicsContext.current?.restoreGraphicsState()

    let dot = NSRect(
        x: scaled(200),
        y: size - scaled(438 + 148),
        width: scaled(148),
        height: scaled(148)
    )
    let glow = NSColor(srgbRed: 0.455, green: 0.784, blue: 0.467, alpha: 1)
    NSGradient(
        colors: [glow.withAlphaComponent(0.45), glow.withAlphaComponent(0)]
    )?.draw(
        fromCenter: NSPoint(x: dot.midX, y: dot.midY),
        radius: scaled(74),
        toCenter: NSPoint(x: dot.midX, y: dot.midY),
        radius: scaled(190),
        options: []
    )
    glow.setFill()
    NSBezierPath(ovalIn: dot).fill()

    let line = NSRect(
        x: scaled(412),
        y: size - scaled(476 + 72),
        width: scaled(412),
        height: scaled(72)
    )
    NSColor(white: 1, alpha: 0.9).setFill()
    NSBezierPath(roundedRect: line, xRadius: scaled(36), yRadius: scaled(36)).fill()

    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])!
}

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.removeItem(at: folder)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

for side in [16, 32, 128, 256, 512] {
    try draw(size: CGFloat(side)).write(to: folder.appending(path: "icon_\(side)x\(side).png"))
    try draw(size: CGFloat(side * 2))
        .write(to: folder.appending(path: "icon_\(side)x\(side)@2x.png"))
}
