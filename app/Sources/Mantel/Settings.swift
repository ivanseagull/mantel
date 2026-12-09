import AppKit
import Carbon.HIToolbox

/// A key and its modifiers, as Carbon wants them.
struct Shortcut: Equatable {
    var keyCode: UInt32
    var modifiers: UInt32

    static let `default` = Shortcut(
        keyCode: UInt32(kVK_Return),
        modifiers: UInt32(cmdKey | shiftKey)
    )
}

/// What the person has chosen, kept between launches.
@MainActor
final class Settings {
    static let shared = Settings()

    private let defaults = UserDefaults.standard
    private enum Key {
        static let fontSize = "fontSize"
        static let hotkeyCode = "hotkeyCode"
        static let hotkeyModifiers = "hotkeyModifiers"
        static let launchesAtLogin = "launchesAtLogin"
    }

    var onChange: (() -> Void)?

    private init() {}

    var fontSize: CGFloat {
        get {
            let stored = defaults.double(forKey: Key.fontSize)
            // Zero means nothing was ever stored.
            return stored == 0 ? 12 : CGFloat(stored)
        }
        set {
            defaults.set(Double(newValue.clamped(to: 9...20)), forKey: Key.fontSize)
            onChange?()
        }
    }

    var hotkey: Shortcut {
        get {
            let code = defaults.object(forKey: Key.hotkeyCode) as? Int
            let modifiers = defaults.object(forKey: Key.hotkeyModifiers) as? Int

            guard let code, let modifiers else { return .default }
            return Shortcut(keyCode: UInt32(code), modifiers: UInt32(modifiers))
        }
        set {
            defaults.set(Int(newValue.keyCode), forKey: Key.hotkeyCode)
            defaults.set(Int(newValue.modifiers), forKey: Key.hotkeyModifiers)
            onChange?()
        }
    }

    var launchesAtLogin: Bool {
        get { defaults.bool(forKey: Key.launchesAtLogin) }
        set {
            defaults.set(newValue, forKey: Key.launchesAtLogin)
            onChange?()
        }
    }
}

private extension CGFloat {
    func clamped(to range: ClosedRange<CGFloat>) -> CGFloat {
        Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}
