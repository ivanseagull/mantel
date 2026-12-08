import AppKit

/// The island outline: square at the screen edge, round at the bottom, so it
/// reads as the notch growing rather than a window appearing.
struct NotchShape {
    let bounds: NSRect
    let corner: CGFloat

    var path: NSBezierPath {
        let path = NSBezierPath()
        let top = bounds.maxY
        let bottom = bounds.minY
        let left = bounds.minX
        let right = bounds.maxX

        path.move(to: NSPoint(x: left, y: top))
        path.line(to: NSPoint(x: left, y: bottom + corner))
        path.appendArc(
            withCenter: NSPoint(x: left + corner, y: bottom + corner),
            radius: corner,
            startAngle: 180,
            endAngle: 270
        )

        path.line(to: NSPoint(x: right - corner, y: bottom))
        path.appendArc(
            withCenter: NSPoint(x: right - corner, y: bottom + corner),
            radius: corner,
            startAngle: 270,
            endAngle: 360
        )

        path.line(to: NSPoint(x: right, y: top))
        path.close()
        return path
    }
}
