import AppKit
import FinderSync
import OSLog
import Darwin

final class FinderSync: FIFinderSync {
    private let log = Logger(subsystem: "io.github.leekasm.AttachedRefresh", category: "Menu")
    private var roots = Set<URL>()

    override init() {
        super.init()
        // The sandbox home can point into Library/Containers.
        guard let home = getpwuid(getuid())?.pointee.pw_dir else {
            log.error("home unavailable")
            return
        }
        let url = URL(fileURLWithPath: String(cString: home), isDirectory: true)
            .appendingPathComponent("Desktop", isDirectory: true)
        roots = [url.standardizedFileURL, url.resolvingSymlinksInPath().standardizedFileURL]
        FIFinderSyncController.default().directoryURLs = roots
        log.notice("Registered desktop roots: \(self.roots.count)")
    }

    private func matches(_ url: URL) -> Bool {
        url.isFileURL && (roots.contains(url.standardizedFileURL) ||
            roots.contains(url.resolvingSymlinksInPath().standardizedFileURL) ||
            roots.contains(where: { $0.path == url.standardizedFileURL.path }))
    }

    override func beginObservingDirectory(at url: URL) {
        log.notice("Observing desktop: \(self.matches(url))")
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        let controller = FIFinderSyncController.default()
        let target = controller.targetedURL()
        let desktop = target.map(matches) ?? false
        let selection = controller.selectedItemURLs()?.count ?? -1
        log.notice("Menu kind=\(menuKind.rawValue) target=\(target != nil) desktop=\(desktop) selection=\(selection)")
        guard desktop, menuKind == .contextualMenuForContainer ||
            (menuKind == .contextualMenuForItems && selection == 0) else { return nil }
        let menu = NSMenu()
        let item = menu.addItem(withTitle: "刷新", action: #selector(refresh(_:)), keyEquivalent: "")
        item.target = self
        log.notice("returned menu")
        return menu
    }

    private var lastRefresh = -Double.infinity

    @objc private func refresh(_ sender: NSMenuItem) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastRefresh > 0.25 else { return }
        lastRefresh = now
        log.notice("refresh clicked")
        let host = Bundle.main.bundleURL.deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        guard host.pathExtension == "app" else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        guard let request = URL(string: "leekasm-attached-refresh://flash") else { return }
        NSWorkspace.shared.open([request], withApplicationAt: host, configuration: config) { [log] _, error in
            if let error = error {
                log.error("launch failed: \(error.localizedDescription, privacy: .private)")
            }
        }
    }
}
