import AppKit

/// How many cells of the terminal fit into the open island.
struct ScreenMetrics {
    static let padding: CGFloat = 14

    let font: NSFont
    let advance: CGFloat
    let lineHeight: CGFloat
    let columns: UInt16
    let rows: UInt16

    init(size: NSSize, fontSize: CGFloat) {
        font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        advance = ("M" as NSString).size(withAttributes: [.font: font]).width
        lineHeight = (font.ascender - font.descender + font.leading).rounded(.up)

        let inner = NSSize(
            width: size.width - ScreenMetrics.padding * 2,
            height: size.height - ScreenMetrics.padding * 2
        )
        columns = UInt16(max(20, (inner.width / advance).rounded(.down)))
        rows = UInt16(max(4, (inner.height / lineHeight).rounded(.down)))
    }
}
