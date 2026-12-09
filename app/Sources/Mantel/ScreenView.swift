import AppKit

/// Draws one screen of the terminal, span by span.
final class ScreenView: NSView {
    private let metrics: ScreenMetrics

    var screen: Screen? {
        didSet { needsDisplay = true }
    }

    init(metrics: ScreenMetrics) {
        self.metrics = metrics
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("the screen is built in code")
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let screen else { return }

        for (index, row) in screen.rows.enumerated() {
            let line = text(of: row)
            guard line.length > 0 else { continue }

            // Rows come top first, the view draws from the bottom up.
            let baseline = bounds.maxY - ScreenMetrics.padding
                - CGFloat(index + 1) * metrics.lineHeight
            line.draw(at: NSPoint(x: ScreenMetrics.padding, y: baseline))
        }
    }

    private func text(of row: Row) -> NSAttributedString {
        let line = NSMutableAttributedString()

        for span in row.spans {
            line.append(
                NSAttributedString(
                    string: span.text,
                    attributes: [
                        .font: ScreenMetrics.font,
                        .foregroundColor: Palette.resolve(
                            span.foreground,
                            fallback: Palette.foreground
                        ),
                        .backgroundColor: Palette.resolve(
                            span.background,
                            fallback: .clear
                        ),
                    ]
                )
            )
        }

        return line
    }
}
