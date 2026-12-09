import AppKit

/// The menu behind both the status item and a right click on the island.
enum IslandMenu {
    static func make() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(
            withTitle: "Quit Mantel",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        return menu
    }
}
