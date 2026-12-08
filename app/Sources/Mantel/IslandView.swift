import AppKit

final class IslandView: NSView {
    /// A notch has barely any height to round, the open island has plenty.
    private var corner: CGFloat { min(26, bounds.height / 3) }

    var notch: Notch {
        didSet { needsDisplay = true }
    }

    init(notch: Notch) {
        self.notch = notch
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("the island is built in code")
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        NotchShape(bounds: bounds, corner: corner).path.fill()
    }
}
