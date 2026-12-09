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

/// The panes of one tab: a single shell, or two layouts sharing the room in
/// some proportion.
indirect enum Layout {
    case pane(TerminalSession)
    case split(Axis, Layout, Layout, CGFloat)

    /// The hairline between two panes.
    static let divider: CGFloat = 1
    /// How far either side of it still counts as grabbing it.
    static let grab: CGFloat = 3
    /// No pane is dragged smaller than this.
    static let smallest: CGFloat = 80

    /// Every pane in the order it was opened, with the room it gets.
    func panes(in rect: NSRect) -> [(session: TerminalSession, rect: NSRect)] {
        switch self {
        case .pane(let session):
            return [(session, rect)]
        case .split(let axis, let first, let second, let ratio):
            let halves = axis.halves(of: rect, at: ratio)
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
            existing === session ? .split(axis, self, .pane(fresh), 0.5) : self
        case .split(let existing, let first, let second, let ratio):
            .split(
                existing,
                first.dividing(session, with: fresh, along: axis),
                second.dividing(session, with: fresh, along: axis),
                ratio
            )
        }
    }

    /// Takes a pane out. Nothing left means that was the only one.
    func without(_ session: TerminalSession) -> Layout? {
        switch self {
        case .pane(let existing):
            return existing === session ? nil : self
        case .split(let axis, let first, let second, let ratio):
            guard let left = first.without(session) else { return second }
            guard let right = second.without(session) else { return left }
            return .split(axis, left, right, ratio)
        }
    }
}

extension Layout {
    /// Every divider of the tree, in the order the tree is walked.
    func dividers(in rect: NSRect) -> [Divider] {
        var next = 0
        return gather(in: rect, counting: &next)
    }

    /// Moves one divider, leaving every other proportion alone.
    func resizing(_ divider: Int, to ratio: CGFloat) -> Layout {
        var next = 0
        return moving(divider, to: ratio, counting: &next)
    }

    private func gather(in rect: NSRect, counting next: inout Int) -> [Divider] {
        guard case .split(let axis, let first, let second, let ratio) = self else { return [] }

        let mine = next
        next += 1
        let halves = axis.halves(of: rect, at: ratio)

        return [Divider(index: mine, axis: axis, room: rect, bar: axis.bar(of: rect, at: ratio))]
            + first.gather(in: halves.first, counting: &next)
            + second.gather(in: halves.second, counting: &next)
    }

    private func moving(_ divider: Int, to ratio: CGFloat, counting next: inout Int) -> Layout {
        guard case .split(let axis, let first, let second, let kept) = self else { return self }

        let mine = next
        next += 1

        return .split(
            axis,
            first.moving(divider, to: ratio, counting: &next),
            second.moving(divider, to: ratio, counting: &next),
            mine == divider ? ratio : kept
        )
    }
}

/// The line between two panes, and the room the two of them share.
struct Divider {
    let index: Int
    let axis: Axis
    let room: NSRect
    let bar: NSRect
}

extension Axis {
    /// The two halves a split leaves, with the divider taken out between them.
    /// The ratio is how much of the room the first of them gets.
    func halves(of rect: NSRect, at ratio: CGFloat) -> (first: NSRect, second: NSRect) {
        switch self {
        case .across:
            let width = (span(of: rect) * ratio).rounded(.down)
            return (
                NSRect(x: rect.minX, y: rect.minY, width: width, height: rect.height),
                NSRect(
                    x: rect.minX + width + Layout.divider,
                    y: rect.minY,
                    width: rect.width - width - Layout.divider,
                    height: rect.height
                )
            )
        case .down:
            let height = (span(of: rect) * ratio).rounded(.down)
            // The first pane of a stack is the one on top.
            return (
                NSRect(x: rect.minX, y: rect.maxY - height, width: rect.width, height: height),
                NSRect(
                    x: rect.minX,
                    y: rect.minY,
                    width: rect.width,
                    height: rect.height - height - Layout.divider
                )
            )
        }
    }

    /// Where the divider itself sits.
    func bar(of rect: NSRect, at ratio: CGFloat) -> NSRect {
        let taken = (span(of: rect) * ratio).rounded(.down)

        return switch self {
        case .across:
            NSRect(x: rect.minX + taken, y: rect.minY, width: Layout.divider, height: rect.height)
        case .down:
            NSRect(
                x: rect.minX,
                y: rect.maxY - taken - Layout.divider,
                width: rect.width,
                height: Layout.divider
            )
        }
    }

    /// What a pointer at this point makes of the proportion, kept far enough
    /// from either end to leave both panes usable.
    func ratio(of rect: NSRect, at point: NSPoint) -> CGFloat {
        let room = span(of: rect)
        guard room > Layout.smallest * 2 else { return 0.5 }

        let taken = switch self {
        case .across: point.x - rect.minX
        case .down: rect.maxY - point.y
        }
        let edge = Layout.smallest / room

        return min(max(taken / room, edge), 1 - edge)
    }

    private func span(of rect: NSRect) -> CGFloat {
        switch self {
        case .across: rect.width - Layout.divider
        case .down: rect.height - Layout.divider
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

    func resize(_ divider: Int, to ratio: CGFloat) {
        layout = layout.resizing(divider, to: ratio)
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
