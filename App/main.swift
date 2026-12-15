import AppKit
import FinderSync
import OSLog

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let log = Logger(subsystem: "io.github.leekasm.DesktopRefresh", category: "Flash")

// A non-activating window just above Finder icons, below ordinary windows.
func cover(_ screen: NSScreen) -> NSPanel? {
    let workspace = NSWorkspace.shared
    guard let url = workspace.desktopImageURL(for: screen),
          let image = NSImage(contentsOf: url),
          image.size.width > 0, image.size.height > 0 else {
        log.error("wallpaper unavailable")
        return nil
    }
    let options = workspace.desktopImageOptions(for: screen)
    let size = screen.frame.size
    let bounds = NSRect(origin: .zero, size: size)
    var rect = bounds
    let scaling = (options?[.imageScaling] as? NSNumber)?.uintValue
    if scaling != NSImageScaling.scaleAxesIndependently.rawValue {
        let x = size.width / image.size.width
        let y = size.height / image.size.height
        let clip = options?[.allowClipping] as? Bool ?? true
        var scale = clip ? max(x, y) : min(x, y)
        if scaling == NSImageScaling.scaleNone.rawValue { scale = 1 }
        if scaling == NSImageScaling.scaleProportionallyDown.rawValue { scale = min(1, scale) }
        let w = image.size.width * scale, h = image.size.height * scale
        rect = NSRect(x: (size.width-w)/2, y: (size.height-h)/2, width: w, height: h)
    }
    let fill = options?[.fillColor] as? NSColor ?? .black
    let view = NSImageView(frame: bounds)
    view.imageScaling = .scaleAxesIndependently
    view.image = NSImage(size: size, flipped: false) { _ in
        fill.setFill()
        bounds.fill()
        image.draw(in: rect)
        return true
    }
    let panel = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
    panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    panel.isFloatingPanel = false
    panel.hidesOnDeactivate = false
    panel.ignoresMouseEvents = true
    panel.hasShadow = false
    panel.animationBehavior = .none
    panel.collectionBehavior = [.stationary, .ignoresCycle, .transient]
    panel.contentView = view
    panel.setFrame(screen.frame, display: false)
    panel.display()
    return panel
}

if CommandLine.arguments.contains("--flash") {
    let panels = NSScreen.screens.compactMap(cover)
    guard !panels.isEmpty else { exit(0) }
    // Never change Finder preferences. Even a process crash removes these windows.
    DispatchQueue.global().asyncAfter(deadline: .now() + 1) { _exit(0) }
    panels.forEach { $0.orderFrontRegardless() }
    log.notice("flash started")
    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(80)) {
        panels.forEach { $0.orderOut(nil) }
        app.terminate(nil)
    }
    app.run()
} else {
    app.activate(ignoringOtherApps: true)
    let alert = NSAlert()
    alert.messageText = "DesktopRefresh · 闪烁测试版"
    alert.informativeText = (FIFinderSyncController.isExtensionEnabled
        ? "Finder 扩展已启用。"
        : "请在系统设置的 Finder 扩展中启用 DesktopRefresh。")
        + "\n关闭引导后，在桌面空白处右键选择“刷新”。建议先用静态图片壁纸测试。"
    alert.addButton(withTitle: "完成")
    alert.addButton(withTitle: "管理扩展")
    alert.addButton(withTitle: "测试闪烁")
    let response = alert.runModal()
    if response == .alertSecondButtonReturn {
        FIFinderSyncController.showExtensionManagementInterface()
    } else if response == .alertThirdButtonReturn {
        let config = NSWorkspace.OpenConfiguration()
        config.arguments = ["--flash"]
        config.activates = false
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) { _, _ in
            DispatchQueue.main.async { app.terminate(nil) }
        }
        app.run()
    }
}
