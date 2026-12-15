import AppKit
import FinderSync
import OSLog
import Darwin

final class FinderSync: FIFinderSync {
    private let log = Logger(subsystem: "io.github.leekasm.DesktopRefresh", category: "Menu")
    private var desktop: URL?

    override init() {
        super.init()
        // The sandbox home can point into Library/Containers.
        guard let home = getpwuid(getuid())?.pointee.pw_dir else {
            log.error("home unavailable")
            return
        }
        let url = URL(fileURLWithPath: String(cString: home), isDirectory: true)
            .appendingPathComponent("Desktop", isDirectory: true)
        desktop = url
        FIFinderSyncController.default().directoryURLs = [url]
        log.notice("registered Desktop")
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        guard menuKind == .contextualMenuForContainer else {
            log.debug("ignored non-container")
            return nil
        }
        guard let target = FIFinderSyncController.default().targetedURL() else {
            log.notice("container without target")
            return nil
        }
        guard let desktop = desktop, target.isFileURL,
              target.standardizedFileURL.path == desktop.standardizedFileURL.path else {
            log.notice("ignored different directory")
            return nil
        }
        let menu = NSMenu()
        let item = menu.addItem(withTitle: "刷新", action: #selector(refresh(_:)), keyEquivalent: "")
        item.target = self
        log.notice("returned menu")
        return menu
    }

    @objc private func refresh(_ sender: NSMenuItem) {
        log.notice("refresh clicked")
    }
}
