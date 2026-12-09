import AppKit

/// The menu behind both the status item and a right click on the island.
enum IslandMenu {
    static func make(settings: AnyObject?) -> NSMenu {
        let menu = NSMenu()
        let open = menu.addItem(
            withTitle: "Settings",
            action: #selector(IslandController.openSettings),
            keyEquivalent: ","
        )
        open.target = settings
        let update = menu.addItem(
            withTitle: "Check for updates",
            action: #selector(IslandController.checkForUpdates),
            keyEquivalent: ""
        )
        update.target = settings
        menu.addItem(.separator())
        menu.addItem(
            withTitle: "Quit Mantel",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        return menu
    }
}
