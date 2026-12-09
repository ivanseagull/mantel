import AppKit

/// Turns a key press into the bytes a shell expects to read.
enum Keys {
    /// Physical keys, because a shortcut has to work on any layout and a
    /// russian keyboard reports the letter under the key, not its label.
    enum Code {
        static let escape: UInt16 = 53
        static let q: UInt16 = 12
        static let c: UInt16 = 8
        static let v: UInt16 = 9
        static let t: UInt16 = 17
        static let w: UInt16 = 13
        static let d: UInt16 = 2
        static let left: UInt16 = 123
        static let right: UInt16 = 124
        static let down: UInt16 = 125
        static let up: UInt16 = 126
        /// One through nine, in the order they sit on the keyboard.
        static let digits: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
    }

    static func sequence(for event: NSEvent) -> String? {
        if let special = special(event) {
            return special
        }

        guard let bare = event.charactersIgnoringModifiers, !bare.isEmpty else {
            return nil
        }

        if event.modifierFlags.contains(.control) {
            return control(bare)
        }

        if event.modifierFlags.contains(.option) {
            // A shell reads alt as an escape in front of the key itself.
            return "\u{1b}" + (event.characters ?? bare)
        }

        return event.characters
    }

    private static func special(_ event: NSEvent) -> String? {
        switch event.specialKey {
        case .upArrow: "\u{1b}[A"
        case .downArrow: "\u{1b}[B"
        case .rightArrow: "\u{1b}[C"
        case .leftArrow: "\u{1b}[D"
        case .home: "\u{1b}[H"
        case .end: "\u{1b}[F"
        case .pageUp: "\u{1b}[5~"
        case .pageDown: "\u{1b}[6~"
        case .deleteForward: "\u{1b}[3~"
        // The key labelled delete on a mac keyboard is a backspace.
        case .delete, .backspace: "\u{7f}"
        case .carriageReturn, .enter, .newline: "\r"
        case .tab: "\t"
        default: nil
        }
    }

    private static func control(_ characters: String) -> String? {
        guard let scalar = characters.unicodeScalars.first else { return nil }

        // Control strips the top bits, which is how ctrl-c becomes 3.
        let stripped: UInt32? = switch scalar.value {
        case 0x61...0x7a: scalar.value - 0x60
        case 0x40...0x5f: scalar.value - 0x40
        default: nil
        }

        return stripped.flatMap(UnicodeScalar.init).map(String.init)
    }
}
