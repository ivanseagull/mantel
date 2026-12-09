import AppKit

/// A tab's panes as they are written down: the tree, with a directory at
/// every leaf.
indirect enum SavedPanes: Codable, Equatable {
    case pane(String?)
    /// An arrangement written down before panes could be resized carries no
    /// proportion, and comes back split evenly.
    case split(Axis, SavedPanes, SavedPanes, CGFloat?)
}

/// One saved tab: what it is called and how its panes were arranged. The
/// directory is what earlier versions wrote instead of an arrangement, and is
/// still read so that they are not lost.
struct Workspace: Codable, Equatable {
    var name: String?
    var directory: String?
    var panes: SavedPanes?
}

/// The tabs the island had last time, so it can lay the table the same way.
@MainActor
enum Workspaces {
    private static let key = "workspaces"

    static func load() -> [Workspace] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let saved = try? JSONDecoder().decode([Workspace].self, from: data)
        else {
            return []
        }

        return saved
    }

    static func save(_ workspaces: [Workspace]) {
        guard let data = try? JSONEncoder().encode(workspaces) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}
