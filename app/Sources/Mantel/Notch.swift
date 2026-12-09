import AppKit

/// The hole in the screen, or where to pretend one is when a display has none.
struct Notch {
    /// How big the island grows once it is open.
    static let openSize = NSSize(width: 620, height: 340)

    /// How far the pill reaches past the notch on each side.
    static let peekMargin: CGFloat = 150

    let width: CGFloat
    let height: CGFloat

    init(screen: NSScreen) {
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
