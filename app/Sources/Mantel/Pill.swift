import AppKit

/// What the island says about the shell while nobody is looking at it.
struct Pill {
    enum Outcome {
        case running
        case ok
        case failed(Int32)
        case stopped
    }

    var command: String?
    var outcome: Outcome?
    var startedAt: Date?
    var took: TimeInterval?

    var isRunning: Bool {
        if case .running = outcome { return true }
        return false
    }

    /// The right hand side of the pill: how long it has run, or how it ended.
    var status: String {
        switch outcome {
        case .running: String(format: "%.1fs", Date().timeIntervalSince(startedAt ?? Date()))
        case .ok: String(format: "done %.1fs", took ?? 0)
        case .failed(let code): "exit \(code)"
        case .stopped: "stopped"
        case nil: ""
        }
    }

    var tint: NSColor {
        switch outcome {
        case .running: NSColor(srgbRed: 0.40, green: 0.63, blue: 0.91, alpha: 1)
        case .ok: NSColor(srgbRed: 0.45, green: 0.78, blue: 0.47, alpha: 1)
        case .failed: NSColor(srgbRed: 0.91, green: 0.35, blue: 0.35, alpha: 1)
        case .stopped, nil: NSColor(white: 0.6, alpha: 1)
        }
    }
}
