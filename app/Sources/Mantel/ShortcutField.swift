import AppKit
import Carbon.HIToolbox

/// A field that records the next key combination pressed into it.
final class ShortcutField: NSView {
    private let label = NSTextField(labelWithString: "")
    private var recording = false {
        didSet { refresh() }
    }

    var shortcut: Shortcut {
        didSet { refresh() }
    }

    var onPick: ((Shortcut) -> Void)?

    init(shortcut: Shortcut) {
        self.shortcut = shortcut
        super.init(frame: .zero)

        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.separatorColor.cgColor

        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            widthAnchor.constraint(greaterThanOrEqualToConstant: 150),
            heightAnchor.constraint(equalToConstant: 26),
        ])

        refresh()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("the field is built in code")
    }

    override var acceptsFirstResponder: Bool { true }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        recording = true
    }

    override func resignFirstResponder() -> Bool {
        recording = false
        return true
    }

    override func keyDown(with event: NSEvent) {
        guard recording else {
            super.keyDown(with: event)
            return
        }

        // A combination without a modifier would swallow a plain key system
        // wide, which is never what someone means here.
        let modifiers = carbonModifiers(event.modifierFlags)
        guard modifiers != 0 else {
            NSSound.beep()
            return
        }

        shortcut = Shortcut(keyCode: UInt32(event.keyCode), modifiers: modifiers)
        recording = false
        onPick?(shortcut)
    }

    private func refresh() {
        label.stringValue = recording ? "Press a combination" : ShortcutName.of(shortcut)
        layer?.borderColor = recording
            ? NSColor.controlAccentColor.cgColor
            : NSColor.separatorColor.cgColor
    }

    private func carbonModifiers(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        var modifiers: UInt32 = 0
        if flags.contains(.command) { modifiers |= UInt32(cmdKey) }
        if flags.contains(.shift) { modifiers |= UInt32(shiftKey) }
        if flags.contains(.option) { modifiers |= UInt32(optionKey) }
        if flags.contains(.control) { modifiers |= UInt32(controlKey) }
        return modifiers
    }
}

/// Spells a shortcut the way a menu would.
enum ShortcutName {
    static func of(_ shortcut: Shortcut) -> String {
        var name = ""
        if shortcut.modifiers & UInt32(controlKey) != 0 { name += "⌃" }
        if shortcut.modifiers & UInt32(optionKey) != 0 { name += "⌥" }
        if shortcut.modifiers & UInt32(shiftKey) != 0 { name += "⇧" }
        if shortcut.modifiers & UInt32(cmdKey) != 0 { name += "⌘" }
        return name + key(shortcut.keyCode)
    }

    private static func key(_ code: UInt32) -> String {
        switch Int(code) {
        case kVK_Return: "↩"
        case kVK_Space: "Space"
        case kVK_Tab: "⇥"
        case kVK_Escape: "⎋"
        case kVK_ANSI_Period: "."
        case kVK_ANSI_Comma: ","
        case kVK_ANSI_Slash: "/"
        default: letter(code)
        }
    }

    // The letter printed on the key, whatever layout happens to be active.
    private static func letter(_ code: UInt32) -> String {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?
            .takeRetainedValue(),
            let data = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else {
            return "?"
        }

        let layout = unsafeBitCast(CFDataGetBytePtr(
            Unmanaged<CFData>.fromOpaque(data).takeUnretainedValue()
        ), to: UnsafePointer<UCKeyboardLayout>.self)

        var dead: UInt32 = 0
        var length = 0
        var characters = [UniChar](repeating: 0, count: 4)
        let status = UCKeyTranslate(
            layout,
            UInt16(code),
            UInt16(kUCKeyActionDisplay),
            0,
            UInt32(LMGetKbdType()),
            OptionBits(kUCKeyTranslateNoDeadKeysBit),
            &dead,
            characters.count,
            &length,
            &characters
        )

        guard status == noErr, length > 0 else { return "?" }
        return String(utf16CodeUnits: characters, count: length).uppercased()
    }
}
