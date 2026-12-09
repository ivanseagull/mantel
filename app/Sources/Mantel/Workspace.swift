import AppKit

/// One saved session: what it is called and where it was.
struct Workspace: Codable, Equatable {
    var name: String?
    var directory: String?
}

/// The sessions the island had last time, so it can lay the table the same way.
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
