import AppKit

@main
enum Mantel {
    @MainActor
    static func main() {
        let application = NSApplication.shared
        // An accessory app owns no dock icon and no menu bar of its own.
        application.setActivationPolicy(.accessory)

        let island = IslandController()
        application.delegate = island
        application.run()
    }
}
