import AppKit

/// Blurs whatever is behind a window. The system has done this since Leopard
/// and has never published the call, so it is looked up by name the way every
/// translucent terminal on this platform does it.
enum Backdrop {
    private typealias Connection = @convention(c) () -> Int32
    private typealias SetRadius = @convention(c) (Int32, Int32, Int32) -> Int32

    private static let library = dlopen(
        "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight",
        RTLD_LAZY
    )

    private static let connection: Int32? = {
        guard let library, let symbol = dlsym(library, "CGSMainConnectionID") else { return nil }
        return unsafeBitCast(symbol, to: Connection.self)()
    }()

    private static let setRadius: SetRadius? = {
        guard let library,
              let symbol = dlsym(library, "CGSSetWindowBackgroundBlurRadius")
        else { return nil }
        return unsafeBitCast(symbol, to: SetRadius.self)
    }()

    /// A radius of zero takes the blur off again.
    static func blur(_ window: NSWindow, radius: Int) {
        guard let connection, let setRadius, window.windowNumber > 0 else { return }

        _ = setRadius(connection, Int32(window.windowNumber), Int32(radius))
    }
}
