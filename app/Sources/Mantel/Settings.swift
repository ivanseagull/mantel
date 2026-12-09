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
        static let opacity = "opacity"
        static let blurs = "blurs"
        static let blurRadius = "blurRadius"
        static let hotkeyCode = "hotkeyCode"
        static let hotkeyModifiers = "hotkeyModifiers"
        static let launchesAtLogin = "launchesAtLogin"
        static let checksForUpdates = "checksForUpdates"
        static let checkedAt = "checkedAt"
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

    /// How solid the open island is, from nothing but the text to flat black.
    var opacity: CGFloat {
        get {
            // Zero is a legal value here, so the absence of one is asked for.
            guard let stored = defaults.object(forKey: Key.opacity) as? Double else { return 1 }
            return CGFloat(stored)
        }
        set {
            defaults.set(Double(newValue.clamped(to: 0...1)), forKey: Key.opacity)
            onChange?()
        }
    }

    /// Whether what shows through the island is blurred, and by how much.
    var blurs: Bool {
        get { defaults.object(forKey: Key.blurs) as? Bool ?? true }
        set {
            defaults.set(newValue, forKey: Key.blurs)
            onChange?()
        }
    }

    var blurRadius: CGFloat {
        get {
            let stored = defaults.double(forKey: Key.blurRadius)
            return stored == 0 ? 20 : CGFloat(stored)
        }
        set {
            defaults.set(Double(newValue.clamped(to: 0...40)), forKey: Key.blurRadius)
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

    var checksForUpdates: Bool {
        get {
            // Nothing stored means nobody said no.
            defaults.object(forKey: Key.checksForUpdates) as? Bool ?? true
        }
        set {
            defaults.set(newValue, forKey: Key.checksForUpdates)
            onChange?()
        }
    }

    var checkedAt: Date? {
        get { defaults.object(forKey: Key.checkedAt) as? Date }
        set { defaults.set(newValue, forKey: Key.checkedAt) }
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
