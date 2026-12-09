import AppKit
import ServiceManagement

/// The settings panel: font size, how solid the island is and how much of
/// what shows through it is blurred, the shortcut that opens it, and whether
/// it should be there after a restart.
@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let fontValue = NSTextField(labelWithString: "")
    private let opacityValue = NSTextField(labelWithString: "")
    private let radiusValue = NSTextField(labelWithString: "")
    private weak var radius: NSSlider?

    func show() {
        if let window {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }

        let panel = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 330),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        panel.title = "Mantel Settings"
        panel.contentView = form()
        // The island floats above the status bar, and settings have to float
        // above the island or they open underneath it.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
        panel.center()
        panel.isReleasedWhenClosed = false
        panel.delegate = self

        window = panel
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
    }

    private func form() -> NSView {
        let size = NSSlider(
            value: Double(Settings.shared.fontSize),
            minValue: 9,
            maxValue: 20,
            target: self,
            action: #selector(fontChanged)
        )
        size.allowsTickMarkValuesOnly = true
        size.numberOfTickMarks = 12
        size.widthAnchor.constraint(equalToConstant: 160).isActive = true
        showFontSize()

        let opacity = NSSlider(
            value: Double(Settings.shared.opacity),
            minValue: 0,
            maxValue: 1,
            target: self,
            action: #selector(opacityChanged)
        )
        opacity.allowsTickMarkValuesOnly = true
        opacity.numberOfTickMarks = 21
        opacity.widthAnchor.constraint(equalToConstant: 160).isActive = true
        showOpacity()

        let blur = NSButton(
            checkboxWithTitle: "Blur what shows through",
            target: self,
            action: #selector(blurChanged)
        )
        blur.state = Settings.shared.blurs ? .on : .off

        let radius = NSSlider(
            value: Double(Settings.shared.blurRadius),
            minValue: 0,
            maxValue: 40,
            target: self,
            action: #selector(radiusChanged)
        )
        radius.allowsTickMarkValuesOnly = true
        radius.numberOfTickMarks = 9
        radius.isEnabled = Settings.shared.blurs
        radius.widthAnchor.constraint(equalToConstant: 160).isActive = true
        self.radius = radius
        showRadius()

        let shortcut = ShortcutField(shortcut: Settings.shared.hotkey)
        shortcut.onPick = { picked in
            Settings.shared.hotkey = picked
        }

        let login = NSButton(
            checkboxWithTitle: "Open at login",
            target: self,
            action: #selector(loginChanged)
        )
        login.state = Settings.shared.launchesAtLogin ? .on : .off

        let updates = NSButton(
            checkboxWithTitle: "Check for updates",
            target: self,
            action: #selector(updatesChanged)
        )
        updates.state = Settings.shared.checksForUpdates ? .on : .off

        let rows = NSStackView(views: [
            row("Font size", size, trailing: fontValue),
            row("Opacity", opacity, trailing: opacityValue),
            row("", blur),
            row("Radius", radius, trailing: radiusValue),
            row("Shortcut", shortcut),
            row("", login),
            row("", updates),
        ])
        rows.orientation = .vertical
        rows.alignment = .leading
        rows.spacing = 18
        rows.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView()
        content.addSubview(rows)
        NSLayoutConstraint.activate([
            rows.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            rows.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            rows.topAnchor.constraint(equalTo: content.topAnchor, constant: 24),
            rows.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -24),
        ])
        return content
    }

    private func row(_ title: String, _ control: NSView, trailing: NSView? = nil) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.alignment = .right
        label.widthAnchor.constraint(equalToConstant: 80).isActive = true

        let stack = NSStackView(views: [label, control] + (trailing.map { [$0] } ?? []))
        stack.orientation = .horizontal
        stack.spacing = 10
        return stack
    }

    private func showOpacity() {
        opacityValue.stringValue = "\(Int((Settings.shared.opacity * 100).rounded()))%"
    }

    @objc private func opacityChanged(_ sender: NSSlider) {
        Settings.shared.opacity = CGFloat(sender.doubleValue)
        showOpacity()
    }

    private func showRadius() {
        radiusValue.stringValue = "\(Int(Settings.shared.blurRadius))"
    }

    @objc private func blurChanged(_ sender: NSButton) {
        Settings.shared.blurs = sender.state == .on
        radius?.isEnabled = sender.state == .on
    }

    @objc private func radiusChanged(_ sender: NSSlider) {
        Settings.shared.blurRadius = CGFloat(sender.doubleValue)
        showRadius()
    }

    private func showFontSize() {
        fontValue.stringValue = "\(Int(Settings.shared.fontSize)) pt"
    }

    @objc private func fontChanged(_ sender: NSSlider) {
        Settings.shared.fontSize = CGFloat(sender.doubleValue.rounded())
        showFontSize()
    }

    @objc private func updatesChanged(_ sender: NSButton) {
        Settings.shared.checksForUpdates = sender.state == .on
    }

    @objc private func loginChanged(_ sender: NSButton) {
        let wanted = sender.state == .on
        Settings.shared.launchesAtLogin = wanted

        do {
            // An unsigned build can be refused here, and the checkbox should
            // not pretend otherwise.
            try wanted ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
        } catch {
            Settings.shared.launchesAtLogin = !wanted
            sender.state = wanted ? .off : .on
            NSAlert(error: error).runModal()
        }
    }
}
