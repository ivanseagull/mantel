import AppKit

/// Keeps the island glued to the notch, through every screen change.
@MainActor
final class IslandController: NSObject, NSApplicationDelegate {
    private var panel: NotchPanel?
    private var session: TerminalSession?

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
            open(in: panel)
        }
    }

    private func open(in panel: NotchPanel) {
        guard let session = try? TerminalSession(metrics: panel.metrics) else { return }

        session.onChange = { [weak panel, weak session] in
            guard let panel, let session else { return }
            panel.show(session.screen)
        }
        panel.show(session.screen)
        panel.onInput = { [weak session] keys in
            session?.write(keys)
        }
        self.session = session
    }
}

extension NSScreen {
    static var withNotch: NSScreen? {
        screens.first { $0.safeAreaInsets.top > 0 }
    }
}
