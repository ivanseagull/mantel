import AppKit

/// Looks at the releases on GitHub and offers the newest one. Sparkle would do
/// this too, but it wants a signed build, and this one is not signed yet.
@MainActor
enum Updates {
    private static let latest = URL(
        string: "https://api.github.com/repos/ivanseagull/mantel/releases/latest"
    )!

    struct Release {
        let version: String
        let page: URL
    }

    static var current: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    /// Returns a release only when it is newer than the one running.
    static func check() async -> Release? {
        var request = URLRequest(url: latest)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")

        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = body["tag_name"] as? String,
              let page = (body["html_url"] as? String).flatMap(URL.init(string:))
        else {
            return nil
        }

        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard isNewer(version, than: current) else { return nil }

        return Release(version: version, page: page)
    }

    static func offer(_ release: Release) {
        let alert = NSAlert()
        alert.messageText = "Mantel \(release.version) is out"
        alert.informativeText = "You are running \(current)."
        alert.addButton(withTitle: "Open the release")
        alert.addButton(withTitle: "Later")

        if run(alert) == .alertFirstButtonReturn {
            NSWorkspace.shared.open(release.page)
        }
    }

    static func tellUpToDate() {
        let alert = NSAlert()
        alert.messageText = "Mantel is up to date"
        alert.informativeText = "Version \(current) is the newest one."
        run(alert)
    }

    // An alert raises its own window when the modal loop starts and overwrites
    // whatever level was set before, so the level is set once it is up.
    @discardableResult
    private static func run(_ alert: NSAlert) -> NSApplication.ModalResponse {
        NSApp.activate(ignoringOtherApps: true)

        Task { @MainActor in
            NSApp.modalWindow?.level = NSWindow.Level(
                rawValue: NSWindow.Level.statusBar.rawValue + 2
            )
            NSApp.modalWindow?.orderFrontRegardless()
        }

        return alert.runModal()
    }

    // Version numbers compare piece by piece, so 0.10.0 beats 0.9.0.
    private static func isNewer(_ one: String, than other: String) -> Bool {
        let left = one.split(separator: ".").map { Int($0) ?? 0 }
        let right = other.split(separator: ".").map { Int($0) ?? 0 }

        for index in 0..<max(left.count, right.count) {
            let a = index < left.count ? left[index] : 0
            let b = index < right.count ? right[index] : 0
            if a != b {
                return a > b
            }
        }

        return false
    }
}
