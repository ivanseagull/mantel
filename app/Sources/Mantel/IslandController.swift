import AppKit

/// Keeps the island glued to the notch, through every screen change.
@MainActor
final class IslandController: NSObject, NSApplicationDelegate {
    private var panel: NotchPanel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        place()

        // Plugging in a display, changing resolution or opening the lid all
        // move the notch out from under the panel.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    @objc private func screensChanged() {
        place()
    }

    private func place() {
        guard let screen = NSScreen.withNotch ?? NSScreen.main else { return }
        let notch = Notch(screen: screen)

        if let panel {
            panel.settle(on: screen, notch: notch)
        } else {
            let panel = NotchPanel(screen: screen, notch: notch)
            panel.orderFrontRegardless()
            self.panel = panel
        }
    }
}

extension NSScreen {
    static var withNotch: NSScreen? {
        screens.first { $0.safeAreaInsets.top > 0 }
    }
}
