import AppKit

/// The pill as plain layers inside the island: a marker and the command on the
/// left of the camera, the status on its right. Closing slides both halves
/// under the notch, where the island clips them away.
final class PillLayer: CALayer {
    private static let font = NSFont.systemFont(ofSize: 11, weight: .medium)
    private static let margin: CGFloat = 12
    private static let dot: CGFloat = 6

    private let left = CALayer()
    private let right = CALayer()
    private let marker = CALayer()
    private let command = CATextLayer()
    private let status = CATextLayer()
    // Anything that reaches the notch is behind the camera, so it is cut out.
    private let hole = CAShapeLayer()

    override init() {
        super.init()

        marker.cornerRadius = PillLayer.dot / 2
        left.addSublayer(marker)
        left.addSublayer(command)
        right.addSublayer(status)
        addSublayer(left)
        addSublayer(right)

        for text in [command, status] {
            text.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
            text.truncationMode = .end
        }
        command.alignmentMode = .left
        status.alignmentMode = .right

        hole.fillRule = .evenOdd
        mask = hole
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("the pill is built in code")
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    func show(_ pill: Pill) {
        command.string = text(pill.command ?? "", color: NSColor(white: 0.92, alpha: 1))
        status.string = text(pill.status, color: pill.tint)
        marker.backgroundColor = pill.tint.cgColor
    }

    /// Lays the halves out beside the notch, or sucks them into it. The pill
    /// keeps its width either way, only the halves travel.
    func place(height: CGFloat, notchWidth: CGFloat, open: Bool) {
        let line = PillLayer.font.ascender - PillLayer.font.descender
        let width = PillLayer.openWidth(notchWidth)
        let side = max((width - notchWidth) / 2 - PillLayer.margin, 1)
        let middle = width / 2

        bounds = CGRect(x: 0, y: 0, width: width, height: height)
        hole.path = cutout(width: width, height: height, notchWidth: notchWidth)

        for half in [left, right] {
            half.bounds = CGRect(x: 0, y: 0, width: side, height: height)
        }

        marker.frame = CGRect(
            x: 0,
            y: (height - PillLayer.dot) / 2,
            width: PillLayer.dot,
            height: PillLayer.dot
        )
        command.frame = CGRect(
            x: marker.frame.maxX + 7,
            y: (height - line) / 2,
            width: max(side - marker.frame.maxX - 7, 1),
            height: line
        )
        status.frame = CGRect(x: 0, y: (height - line) / 2, width: side, height: line)

        // Open, a half sits beside the notch. Closed, both ride into it and
        // vanish behind the camera.
        let away = open ? notchWidth / 2 + side / 2 + PillLayer.margin : 0
        left.position = CGPoint(x: middle - away, y: height / 2)
        right.position = CGPoint(x: middle + away, y: height / 2)
    }

    private func cutout(width: CGFloat, height: CGFloat, notchWidth: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.addRect(CGRect(x: 0, y: 0, width: width, height: height))
        path.addRect(
            CGRect(x: (width - notchWidth) / 2, y: 0, width: notchWidth, height: height)
        )
        return path
    }

    static func openWidth(_ notchWidth: CGFloat) -> CGFloat {
        notchWidth + Notch.peekMargin * 2
    }

    private func text(_ string: String, color: NSColor) -> NSAttributedString {
        NSAttributedString(
            string: string,
            attributes: [.font: PillLayer.font, .foregroundColor: color]
        )
    }

}
