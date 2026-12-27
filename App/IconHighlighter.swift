import AppKit
import OSLog

// 按图标透明轮廓绘制高亮，不截屏、不修改桌面文件。
func iconHighlights() -> [NSPanel] {
    guard finderAXTrusted(),
          let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first,
          let top = NSScreen.screens.first?.frame.maxY else { return [] }
    let ax = AXUIElementCreateApplication(finder.processIdentifier)
    AXUIElementSetMessagingTimeout(ax, 0.15)
    func children(_ item: AXUIElement) -> [AXUIElement] {
        axAttr(item, "AXChildren") as? [AXUIElement] ?? []
    }
    var panels = [NSPanel]()
    let windows = axAttr(ax, "AXWindows") as? [AXUIElement] ?? []
    for window in windows where axAttr(window, "AXRole") as? String == "AXScrollArea" {
        guard let desktop = axFrame(window, top: top),
              NSScreen.screens.contains(where: { desktop.contains($0.visibleFrame) }) else { continue }
        for group in children(window) where axAttr(group, "AXRole") as? String == "AXGroup" {
            for icon in children(group) where axAttr(icon, "AXRole") as? String == "AXImage" {
                guard let r = axFrame(icon, top: top), (12...160).contains(r.width), (12...160).contains(r.height),
                      desktop.contains(r), let url = axAttr(icon, "AXURL") as? URL, url.isFileURL else { continue }
                let image = NSWorkspace.shared.icon(forFile: url.path)
                let mask = NSImage(size: r.size, flipped: false) { bounds in
                    image.draw(in: bounds)
                    NSColor.white.setFill()
                    bounds.fill(using: .sourceIn)
                    return true
                }
                let view = NSImageView(frame: NSRect(origin: .zero, size: r.size))
                view.image = mask
                view.imageScaling = .scaleAxesIndependently
                let panel = NSPanel(contentRect: r, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
                panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 2)
                panel.isOpaque = false
                panel.backgroundColor = .clear
                panel.hasShadow = false
                panel.hidesOnDeactivate = false
                panel.ignoresMouseEvents = true
                panel.animationBehavior = .none
                panel.collectionBehavior = [.stationary, .ignoresCycle, .transient]
                panel.contentView = view
                panel.setFrame(r, display: false)
                panel.alphaValue = 0.88
                panels.append(panel)
            }
        }
    }
    return panels
}

func flashIcons(done: @escaping () -> Void) {
    guard finderAXTrusted() else {
        requestFinderAccessOnce()
        trace("flash aborted: finderUntrusted globalTrusted=\(AXIsProcessTrusted())")
        done()
        return
    }
    let started = Date()
    let panels = iconHighlights()
    let built = Date().timeIntervalSince(started) * 1000
    panels.forEach { $0.orderFrontRegardless() }
    log.notice("Icon pulse count: \(panels.count)")
    trace(String(format: "flash panels=%d build=%.0fms level=%d", panels.count, built, panels.first?.level.rawValue ?? 0))
    let hold: Double = 0.16
    let fade: Double = 0.18
    DispatchQueue.main.asyncAfter(deadline: .now() + hold) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = fade
            panels.forEach { $0.animator().alphaValue = 0 }
        } completionHandler: {
            panels.forEach { $0.orderOut(nil) }
            trace("flash done total=\(Int((Date().timeIntervalSince(started)) * 1000))ms")
            done()
        }
    }
}
