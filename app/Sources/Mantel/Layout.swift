import AppKit

/// Which way a split divides the room it was given.
enum Axis: Codable, Equatable {
    /// Side by side, with a line down the middle.
    case across
    /// One above the other.
    case down
}

/// Where the keyboard goes when it is sent out of the pane it is in.
enum Direction {
    case left
    case right
    case up
    case down
}

/// The panes of one tab: a single shell, or two layouts sharing the room.
indirect enum Layout {
    case pane(TerminalSession)
    case split(Axis, Layout, Layout)

    /// The hairline between two panes.
    static let divider: CGFloat = 1

    /// Every pane in the order it was opened, with the room it gets.
    func panes(in rect: NSRect) -> [(session: TerminalSession, rect: NSRect)] {
        switch self {
        case .pane(let session):
            return [(session, rect)]
        case .split(let axis, let first, let second):
            let halves = axis.halves(of: rect)
            return first.panes(in: halves.first) + second.panes(in: halves.second)
        }
    }

    var sessions: [TerminalSession] {
        panes(in: .zero).map(\.session)
    }

    func holds(_ session: TerminalSession) -> Bool {
        sessions.contains { $0 === session }
    }

    /// Puts a fresh shell beside one of the panes.
    func dividing(_ session: TerminalSession, with fresh: TerminalSession, along axis: Axis) -> Layout {
        switch self {
        case .pane(let existing):
            existing === session ? .split(axis, self, .pane(fresh)) : self
        case .split(let existing, let first, let second):
            .split(
                existing,
                first.dividing(session, with: fresh, along: axis),
                second.dividing(session, with: fresh, along: axis)
            )
        }
    }

    /// Takes a pane out. Nothing left means that was the only one.
    func without(_ session: TerminalSession) -> Layout? {
        switch self {
        case .pane(let existing):
            return existing === session ? nil : self
        case .split(let axis, let first, let second):
            guard let left = first.without(session) else { return second }
            guard let right = second.without(session) else { return left }
            return .split(axis, left, right)
        }
    }
}

extension Axis {
    /// The two halves a split leaves, with the divider taken out between them.
    func halves(of rect: NSRect) -> (first: NSRect, second: NSRect) {
        switch self {
        case .across:
            let width = ((rect.width - Layout.divider) / 2).rounded(.down)
            return (
                NSRect(x: rect.minX, y: rect.minY, width: width, height: rect.height),
                NSRect(x: rect.maxX - width, y: rect.minY, width: width, height: rect.height)
            )
        case .down:
            let height = ((rect.height - Layout.divider) / 2).rounded(.down)
            // The first pane of a stack is the one on top.
            return (
                NSRect(x: rect.minX, y: rect.maxY - height, width: rect.width, height: height),
                NSRect(x: rect.minX, y: rect.minY, width: rect.width, height: height)
            )
        }
    }
}

/// One pane as the island draws it.
struct Pane {
    let rect: NSRect
    let screen: Screen
    let metrics: ScreenMetrics
    let focused: Bool
}

/// One tab: its panes, which of them has the keyboard, and what it is called.
@MainActor
final class Tab {
    private(set) var layout: Layout
    private(set) var focus: TerminalSession
    var title: String?

    init(session: TerminalSession) {
        layout = .pane(session)
        focus = session
    }

    /// A tab brought back from a saved arrangement.
    init?(layout: Layout) {
        guard let first = layout.sessions.first else { return nil }

        self.layout = layout
        focus = first
    }

    /// A tab is named after the pane in front, unless it was given a name.
    var name: String {
        title ?? focus.place
    }

    var sessions: [TerminalSession] {
        layout.sessions
    }

    func focus(_ session: TerminalSession) {
        guard layout.holds(session) else { return }
        focus = session
    }

    func divide(along axis: Axis, with fresh: TerminalSession) {
        layout = layout.dividing(focus, with: fresh, along: axis)
        focus = fresh
    }

    /// Takes a pane out. False means the tab has nothing left in it.
    func remove(_ session: TerminalSession) -> Bool {
        guard let left = layout.without(session) else { return false }

        layout = left
        if focus === session, let next = left.sessions.first {
            focus = next
        }
        return true
    }
}
