import AppKit

/// The hole in the screen, or where to pretend one is when a display has none.
struct Notch {
    /// How big the island grows once it is open.
    static let openSize = NSSize(width: 620, height: 340)

    /// How far the pill reaches past the notch on each side.
    static let peekMargin: CGFloat = 150

    /// The strip beside the camera, which the terminal has to stay out of.
    var headerHeight: CGFloat { height }

    /// The row of sessions along the bottom.
    static let tabsHeight: CGFloat = 32

    /// What is left of an open island once the header is taken out.
    var screenSize: NSSize {
        NSSize(
            width: min(Notch.openSize.width, room),
            height: Notch.openSize.height - headerHeight - Notch.tabsHeight
        )
    }

    let width: CGFloat
    let height: CGFloat
    /// The island cannot be wider than the display it hangs from.
    let room: CGFloat

    init(screen: NSScreen) {
        room = screen.frame.width
        let inset = screen.safeAreaInsets.top

        guard inset > 0,
              let left = screen.auxiliaryTopLeftArea,
              let right = screen.auxiliaryTopRightArea
        else {
            // An external display still deserves an island, just a made up one.
            width = 200
            height = 32
            return
        }

        width = screen.frame.width - left.width - right.width
        height = inset
    }
}
