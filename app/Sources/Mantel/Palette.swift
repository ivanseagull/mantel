import AppKit

/// Turns the colours the terminal states into colours the screen can draw.
enum Palette {
    static let foreground = NSColor(white: 0.93, alpha: 1)
    static let background = NSColor.black
    static let selection = NSColor(srgbRed: 0.26, green: 0.34, blue: 0.48, alpha: 1)

    static func resolve(_ color: Color, fallback: NSColor) -> NSColor {
        switch color {
        case .default:
            fallback
        case .rgb(let red, let green, let blue):
            NSColor(
                srgbRed: CGFloat(red) / 255,
                green: CGFloat(green) / 255,
                blue: CGFloat(blue) / 255,
                alpha: 1
            )
        case .indexed(let index):
            indexed(index)
        }
    }

    private static func indexed(_ index: UInt8) -> NSColor {
        switch index {
        case 0..<16:
            basic[Int(index)]
        case 16..<232:
            // The middle of the palette is a 6 by 6 by 6 cube.
            cube(Int(index) - 16)
        default:
            // The tail is a ramp of greys, from near black to near white.
            NSColor(white: (8 + CGFloat(Int(index) - 232) * 10) / 255, alpha: 1)
        }
    }

    private static func cube(_ offset: Int) -> NSColor {
        let steps: [CGFloat] = [0, 95, 135, 175, 215, 255]
        return NSColor(
            srgbRed: steps[offset / 36] / 255,
            green: steps[(offset % 36) / 6] / 255,
            blue: steps[offset % 6] / 255,
            alpha: 1
        )
    }

    private static let basic: [NSColor] = [
        NSColor(srgbRed: 0.18, green: 0.19, blue: 0.21, alpha: 1),
        NSColor(srgbRed: 0.91, green: 0.35, blue: 0.35, alpha: 1),
        NSColor(srgbRed: 0.45, green: 0.78, blue: 0.47, alpha: 1),
        NSColor(srgbRed: 0.90, green: 0.73, blue: 0.40, alpha: 1),
        NSColor(srgbRed: 0.40, green: 0.63, blue: 0.91, alpha: 1),
        NSColor(srgbRed: 0.76, green: 0.53, blue: 0.89, alpha: 1),
        NSColor(srgbRed: 0.39, green: 0.78, blue: 0.80, alpha: 1),
        NSColor(srgbRed: 0.85, green: 0.86, blue: 0.88, alpha: 1),
        NSColor(srgbRed: 0.42, green: 0.44, blue: 0.47, alpha: 1),
        NSColor(srgbRed: 0.95, green: 0.47, blue: 0.47, alpha: 1),
        NSColor(srgbRed: 0.56, green: 0.87, blue: 0.58, alpha: 1),
        NSColor(srgbRed: 0.96, green: 0.83, blue: 0.52, alpha: 1),
        NSColor(srgbRed: 0.52, green: 0.73, blue: 0.96, alpha: 1),
        NSColor(srgbRed: 0.85, green: 0.65, blue: 0.95, alpha: 1),
        NSColor(srgbRed: 0.51, green: 0.87, blue: 0.89, alpha: 1),
        NSColor(srgbRed: 0.98, green: 0.98, blue: 0.99, alpha: 1),
    ]
}
