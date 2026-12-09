import AppKit
import Carbon.HIToolbox

/// A system wide shortcut registered the old Carbon way, which asks for no
/// permission to watch the keyboard, unlike an event tap.
final class Hotkey {
    private var key: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let fire: @Sendable () -> Void

    init?(keyCode: UInt32, modifiers: UInt32, fire: @escaping @Sendable () -> Void) {
        self.fire = fire

        var wanted = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let me = Unmanaged.passUnretained(self).toOpaque()

        let installed = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, context in
                guard let context else { return noErr }
                Unmanaged<Hotkey>.fromOpaque(context).takeUnretainedValue().pressed()
                return noErr
            },
            1,
            &wanted,
            me,
            &handler
        )
        guard installed == noErr else { return nil }

        // The signature is only there to keep ids apart between apps.
        let id = EventHotKeyID(signature: OSType(0x4d_41_4e_54), id: 1)
        let registered = RegisterEventHotKey(
            keyCode,
            modifiers,
            id,
            GetApplicationEventTarget(),
            0,
            &key
        )
        guard registered == noErr else { return nil }
    }

    deinit {
        if let key {
            UnregisterEventHotKey(key)
        }
        if let handler {
            RemoveEventHandler(handler)
        }
    }

    private func pressed() {
        let fire = fire
        Task { @MainActor in fire() }
    }
}
