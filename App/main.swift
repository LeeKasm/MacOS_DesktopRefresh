import AppKit
import FinderSync
import OSLog

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let log = Logger(subsystem: "io.github.leekasm.AttachedRefresh", category: "Flash")
let osVersion = ProcessInfo.processInfo.operatingSystemVersion
let isSystemAppProtectionModel = osVersion.majorVersion > 27 ||
    (osVersion.majorVersion == 27 && osVersion.minorVersion >= 3)
let traceURL = URL(fileURLWithPath: NSHomeDirectory() + "/Library/Logs/DesktopRefresh-trace.log")
func trace(_ s: String) {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    let line = formatter.string(from: Date()) + " " + s + "\n"
    let data = Data(line.utf8)
    if let h = try? FileHandle(forWritingTo: traceURL) {
        h.seekToEndOfFile()
        h.write(data)
        try? h.close()
    } else {
        try? data.write(to: traceURL, options: .atomic)
    }
}

// String values of kAXTrustedCheckOptionPrompt / kAXTrustedCheckOptionTargetBundleIdentifier.
// Literals keep the build working with pre-27.3 SDKs (e.g. GitHub Actions' macOS 15 image).
let axPromptKey = "AXTrustedCheckOptionPrompt"
let axTargetKey = "AXTrustedCheckOptionTargetBundleIdentifier"

// macOS 27.3 introduced per-target authorization: "System & App Protection Override"
// can grant control of Finder only. AXIsProcessTrusted() is too coarse here, so ask
// specifically whether Finder is allowed.
func finderAXTrusted() -> Bool {
    guard isSystemAppProtectionModel else { return AXIsProcessTrusted() }
    let options: [String: Any] = [axTargetKey: ["com.apple.finder"]]
    return AXIsProcessTrustedWithOptions(options as CFDictionary)
}

// Prompt uses the same target list, so 27.3+ shows the new per-app permission UI.
func requestFinderAXAccess() -> Bool {
    var options: [String: Any] = [axPromptKey: true]
    if isSystemAppProtectionModel { options[axTargetKey] = ["com.apple.finder"] }
    return AXIsProcessTrustedWithOptions(options as CFDictionary)
}

// Quartz screen coordinates (top-left origin), same space as CGWindow bounds.
func axRawFrame(_ item: AXUIElement) -> CGRect? {
    guard let raw = axAttr(item, "AXFrame"), CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
    var rect = CGRect.zero
    guard AXValueGetValue(raw as! AXValue, .cgRect, &rect) else { return nil }
    return rect
}
func axAttr(_ item: AXUIElement, _ key: String) -> CFTypeRef? {
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(item, key as CFString, &value)
    return value
}
func axFrame(_ item: AXUIElement, top: CGFloat) -> CGRect? {
    guard let raw = axAttr(item, "AXFrame"), CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
    var rect = CGRect.zero
    guard AXValueGetValue(raw as! AXValue, .cgRect, &rect) else { return nil }
    return CGRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height)
}

// Only draw a translucent highlight inside the alpha mask of each Finder icon.
// No desktop image, screen capture, Finder settings or changes to files.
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
private var requestedIconAccess = false
func flashIcons(done: @escaping () -> Void) {
    guard finderAXTrusted() else {
        if !requestedIconAccess {
            requestedIconAccess = true
            _ = requestFinderAXAccess()
            log.notice("Icon pulse requires control of Finder (System & App Protection Override / Accessibility)")
        }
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
            trace("flash done total=\(Int((Date().timeIntervalSince(started) + hold + fade) * 1000))ms")
            done()
        }
    }
}

// An independent, nonactivating row. Finder owns and tracks the entire native menu.
final class RefreshRow: NSButton {
    private var hover = false
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { hover = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { resetHover() }
    func resetHover() { hover = false; needsDisplay = true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { performClick(nil) }
    override func draw(_ dirtyRect: NSRect) {
        if hover {
            NSColor.selectedContentBackgroundColor.setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 6, dy: 2), xRadius: 7, yRadius: 7).fill()
        }
        let color: NSColor = hover ? .selectedMenuItemTextColor : .labelColor
        let font = NSFont.menuFont(ofSize: 0)
        let label = NSAttributedString(string: title, attributes: [.font: font, .foregroundColor: color])
        label.draw(at: NSPoint(x: 31, y: round((bounds.height - label.size().height) / 2)))
        if let image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(paletteColors: [color])) {
            image.draw(in: NSRect(x: 10, y: (bounds.height - 15) / 2, width: 15, height: 15))
        }
    }
}
// macOS 27 menu windows wrap the visible card in a 75pt transparent margin
// (Liquid Glass shadow/backdrop). CGWindow bounds are 375x409 while the card
// the user sees is 225x259. Measured from a Retina screenshot: uniform 75pt.
let menuWindowVisualInset: CGFloat = osVersion.majorVersion >= 27 ? 75 : 0
let refreshRowSize = CGSize(width: 225, height: 24)

func placement(_ menu: CGRect, screenFrame: CGRect, visibleFrame: CGRect) -> CGRect? {
    let gap: CGFloat = 0
    let size = refreshRowSize
    // Align the row to the visible menu card's exact horizontal footprint and
    // touch its top edge so it reads as part of the same menu.
    let above = CGRect(x: menu.minX, y: menu.maxY + gap, width: size.width, height: size.height)
    let below = CGRect(x: menu.minX, y: menu.minY - gap - size.height, width: size.width, height: size.height)
    func verticalFit(_ rect: CGRect) -> Bool {
        rect.minY >= visibleFrame.minY && rect.maxY <= visibleFrame.maxY + 0.5
    }
    for rect in [above, below] where verticalFit(rect) &&
        rect.minX >= min(screenFrame.minX, menu.minX) - 0.5 &&
        rect.maxX <= max(screenFrame.maxX, menu.maxX) + 0.5 {
        return rect
    }
    // Fallback: compact button beside the top of the menu, kept on screen.
    let y = min(max(menu.maxY - size.height, visibleFrame.minY), visibleFrame.maxY - size.height)
    for sx in [menu.minX - 90, menu.maxX + gap] {
        let rect = CGRect(x: sx, y: y, width: 88, height: size.height)
        if rect.minX >= screenFrame.minX && rect.maxX <= screenFrame.maxX && verticalFit(rect) { return rect }
    }
    return nil
}

let desktopMenuKeywords = [
    "新建文件夹", "New Folder", "新增檔案夾", "使用叠放", "Use Stacks", "使用堆疊",
    "更改墙纸", "Change Wallpaper", "更改桌布", "排序方式", "Sort By", "显示简介", "Get Info"
]
let fileMenuKeywords = [
    "打开", "Open", "拷贝", "Copy", "删除", "Delete", "重命名", "Rename", "共享", "Share", "移到废纸篓", "Move to Trash"
]
func isDesktopMenuTitles(_ titles: [String], strict: Bool) -> Bool {
    guard !titles.isEmpty else { return false }
    let desktopHits = titles.filter { desktopMenuKeywords.contains($0) }.count
    let fileHits = titles.filter { fileMenuKeywords.contains($0) }.count
    return desktopHits >= 1 && fileHits == 0
}

func diagnosticReport() -> String {
    let trusted = AXIsProcessTrusted()
    let finderTrusted = finderAXTrusted()
    var lines = [
        "DesktopRefresh 0.2.6 诊断",
        "系统: macOS \(osVersion.majorVersion).\(osVersion.minorVersion).\(osVersion.patchVersion) (\(isSystemAppProtectionModel ? "系统与 App 保护覆盖模型" : "经典辅助功能模型"))",
        "全局 AX 权限: \(trusted ? "已授权" : "未授权")",
        "控制 Finder 权限: \(finderTrusted ? "已授权" : "未授权")"
    ]
    if let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first {
        let ax = AXUIElementCreateApplication(finder.processIdentifier)
        AXUIElementSetMessagingTimeout(ax, 0.2)
        var v: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(ax, "AXWindows" as CFString, &v)
        lines.append("Finder(pid=\(finder.processIdentifier)) AXWindows: err=\(err.rawValue), count=\((v as? [AXUIElement])?.count ?? -1)")
    }
    let menuWindows = (CGWindowListCopyWindowInfo(.optionOnScreenOnly, 0) as? [[String: Any]] ?? []).filter {
        ($0["kCGWindowLayer"] as? Int) == NSWindow.Level.popUpMenu.rawValue
    }
    lines.append("当前菜单层(\(NSWindow.Level.popUpMenu.rawValue))窗口数: \(menuWindows.count)")
    if isSystemAppProtectionModel {
        lines.append("授权路径: 系统设置 → 隐私与安全性 → 系统与 App 保护覆盖 → 添加 DesktopRefresh → 允许控制 Finder → 任何时候；修改后重启应用")
    } else {
        lines.append("授权路径: 系统设置 → 隐私与安全性 → 辅助功能 → 勾选 DesktopRefresh；修改后重启应用")
    }
    return lines.joined(separator: "\n")
}

// Collect menu titles from Finder's AX tree first, falling back to the original
// system-wide hit test. 27.3's scoped authorization can break the latter when
// the hit element's owner is not reported as Finder.
func menuTitles(_ r: CGRect, _ pid: pid_t, system: AXUIElement) -> [String] {
    var titles = [String]()
    guard finderAXTrusted() else { return titles }
    let ax = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(ax, 0.1)
    func walk(_ e: AXUIElement, _ depth: Int) {
        guard depth < 5 else { return }
        if let t = axAttr(e, "AXTitle") as? String, !t.isEmpty { titles.append(t) }
        let kids = axAttr(e, "AXChildren") as? [AXUIElement] ?? []
        guard kids.count <= 80 else { return }
        for k in kids { walk(k, depth + 1) }
    }
    for window in axAttr(ax, "AXWindows") as? [AXUIElement] ?? [] {
        let role = axAttr(window, "AXRole") as? String ?? ""
        guard ["AXMenu", "AXMenuBar", "AXGroup", "AXWindow"].contains(role) else { continue }
        if let f = axRawFrame(window),
           (abs(f.minX - r.minX) > 40 || abs(f.minY - r.minY) > 40) { continue }
        walk(window, 0)
    }
    if titles.isEmpty {
        var hit: AXUIElement?
        if AXUIElementCopyElementAtPosition(system, Float(r.midX), Float(r.minY + 14), &hit) == .success,
           let item = hit {
            var owner: pid_t = 0
            AXUIElementGetPid(item, &owner)
            if owner == pid || owner == 0,
               let v = axAttr(item, "AXParent"), CFGetTypeID(v) == AXUIElementGetTypeID() {
                let kids = axAttr(v as! AXUIElement, "AXChildren") as? [AXUIElement] ?? []
                titles += kids.compactMap { axAttr($0, "AXTitle") as? String }
            }
        }
    }
    return Array(Set(titles))
}
func verifyMenu(_ r: CGRect, _ pid: pid_t, system: AXUIElement) -> Bool {
    let trusted = finderAXTrusted()
    // macOS 27.3.1 measured desktop menu: 375x409. 0.2.2's 120...250x235...380 was too narrow.
    let widthRange: ClosedRange<CGFloat> = trusted ? 110...560 : 110...460
    let heightRange: ClosedRange<CGFloat> = trusted ? 140...1000 : 140...900
    guard widthRange.contains(r.width), heightRange.contains(r.height) else { return false }
    guard trusted else { return true }
    let titles = menuTitles(r, pid, system: system)
    if titles.isEmpty { return true } // AX unavailable under scoped authorization: geometry fallback
    return isDesktopMenuTitles(titles, strict: true)
}

final class Companion: NSObject, NSApplicationDelegate {
    let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let row = RefreshRow(title: "刷新", target: nil, action: nil)
    var timer: Timer?
    var monitor: Any?
    var flashing = false
    let system = AXUIElementCreateSystemWide()
    let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let mode = NSMenuItem(title: "在桌面菜单旁显示刷新", action: #selector(toggle), keyEquivalent: "")
    func application(_ application: NSApplication, open urls: [URL]) {
        if urls.contains(where: { $0.absoluteString == "leekasm-attached-refresh://flash" }) { refresh() }
    }
    override init() {
        super.init()
        panel.level = .popUpMenu
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.transient, .canJoinAllSpaces, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        let bg = NSVisualEffectView(frame: NSRect(origin: .zero, size: refreshRowSize))
        bg.material = .menu
        bg.state = .active
        bg.blendingMode = .behindWindow
        bg.wantsLayer = true
        bg.layer?.cornerRadius = 12
        bg.layer?.cornerCurve = .continuous
        bg.layer?.masksToBounds = true
        bg.layer?.borderWidth = 0.5
        bg.layer?.borderColor = NSColor.white.withAlphaComponent(0.28).cgColor
        panel.setContentSize(bg.frame.size)
        panel.contentView = bg
        row.frame = bg.bounds
        row.autoresizingMask = [.width, .height]
        row.isBordered = false
        row.target = self
        row.action = #selector(clicked)
        bg.addSubview(row)
        status.button?.image = NSApp.applicationIconImage.copy() as? NSImage
        status.button?.image?.size = NSSize(width: 21, height: 21)
        status.button?.toolTip = "桌面刷新 · 原生菜单"
        let menu = NSMenu()
        menu.addItem(withTitle: "刷新桌面", action: #selector(refresh), keyEquivalent: "").target = self
        mode.target = self
        menu.addItem(mode)
        menu.addItem(withTitle: "权限诊断…", action: #selector(showDiagnosis), keyEquivalent: "").target = self
        menu.addItem(withTitle: "图标闪烁权限…", action: #selector(precision), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出桌面刷新", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        status.menu = menu
        mode.state = UserDefaults.standard.bool(forKey: "hideRow") ? .off : .on
        AXUIElementSetMessagingTimeout(system, 0.06)
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown, .otherMouseDown]) { [weak self] e in
            guard let self = self else { return }
            let p = NSEvent.mouseLocation
            if e.type == .leftMouseDown && self.panel.isVisible && self.panel.frame.contains(p) {
                self.clicked()
                return
            }
            self.hide()
            guard self.mode.state == .on, !e.modifierFlags.contains(.option),
                  e.type == .rightMouseDown || (e.type == .leftMouseDown && e.modifierFlags.contains(.control)) else { return }
            trace("global mouse down type=\(e.type.rawValue) at (\(Int(p.x)),\(Int(p.y)))")
            self.watch(p)
        }
        log.notice("Attached mode started (0.2.6, finderTrusted=\(finderAXTrusted(), privacy: .public))")
        trace("start v0.2.6 os=\(osVersion.majorVersion).\(osVersion.minorVersion).\(osVersion.patchVersion) finderTrusted=\(finderAXTrusted()) globalTrusted=\(AXIsProcessTrusted()) hideRow=\(mode.state == .off)")
    }
    @objc func showDiagnosis() {
        let alert = NSAlert()
        alert.messageText = finderAXTrusted() ? "权限已就绪" : "尚未允许控制「访达」"
        alert.informativeText = diagnosticReport()
        alert.addButton(withTitle: "打开隐私与安全性")
        alert.addButton(withTitle: "关闭")
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security")!)
        }
    }
    @objc func precision() {
        trace("precision finderTrusted=\(finderAXTrusted()) globalTrusted=\(AXIsProcessTrusted())")
        if finderAXTrusted() {
            let alert = NSAlert()
            alert.messageText = "已允许图标闪烁"
            alert.informativeText = "当前已可控制「访达」，点击「刷新」会高亮闪烁桌面图标。"
            alert.runModal()
        } else {
            // 27.3+ uses per-target authorization; the old Privacy_Accessibility deep link is unreliable.
            let result = requestFinderAXAccess()
            trace("precision request returned=\(result)")
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security")!)
            let alert = NSAlert()
            alert.messageText = "请允许 DesktopRefresh 控制「访达」"
            alert.informativeText = isSystemAppProtectionModel
                ? "隐私与安全性 → 系统与 App 保护覆盖 → 点按 + 选择 DesktopRefresh → 只勾选「访达」→ 设为「任何时候」。完成后退出并重新打开 DesktopRefresh。"
                : "隐私与安全性 → 辅助功能 → 勾选 DesktopRefresh。完成后退出并重新打开 DesktopRefresh。"
            alert.runModal()
        }
    }
    @objc func toggle() {
        hide()
        mode.state = mode.state == .on ? .off : .on
        UserDefaults.standard.set(mode.state == .off, forKey: "hideRow")
    }
    func hide() {
        if timer != nil || panel.isVisible { trace("hide timer=\(timer != nil) visible=\(panel.isVisible)") }
        timer?.invalidate()
        timer = nil
        panel.orderOut(nil)
        row.resetHover()
    }
    @objc func clicked() {
        guard timer != nil else { return }
        trace("row clicked")
        hide()
        refresh()
    }
    func watch(_ point: NSPoint) {
        guard let screen = NSScreen.screens.first(where: { $0.visibleFrame.contains(point) }),
              let top = NSScreen.screens.first?.frame.maxY,
              let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.processIdentifier else { return }
        let q = CGPoint(x: point.x, y: top - point.y)
        var id: Int?
        let start = ProcessInfo.processInfo.systemUptime
        var lastCheck = start
        var loggedCandidate = false
        trace("watch begin point=(\(Int(point.x)),\(Int(point.y))) q=(\(Int(q.x)),\(Int(q.y))) pid=\(pid)")
        func poll() {
            let now = ProcessInfo.processInfo.systemUptime
            guard let rows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, 0) as? [[String: Any]] else { hide(); return }
            var found: (Int, CGRect)?
            for entry in rows {
                guard let layer = entry["kCGWindowLayer"] as? Int,
                      let b = entry["kCGWindowBounds"] as? [String: Any],
                      let rect = CGRect(dictionaryRepresentation: b as CFDictionary) else { continue }
                if layer == 0 && rect.contains(q) { hide(); return }
                guard entry["kCGWindowOwnerPID"] as? Int == Int(pid),
                      layer == NSWindow.Level.popUpMenu.rawValue,
                      let n = entry["kCGWindowNumber"] as? Int,
                      id == nil || id == n, rect.width > 90, rect.height > 100,
                      rect.insetBy(dx: -15, dy: -15).contains(q) else { continue }
                found = (n, rect)
            }
            guard let (n, r) = found else {
                if id != nil || now - start > 0.55 { hide() }
                return
            }
            if id == nil {
                if !loggedCandidate {
                    loggedCandidate = true
                    let candidateTitles = menuTitles(r, pid, system: system)
                    let visible = r.insetBy(dx: menuWindowVisualInset, dy: menuWindowVisualInset)
                    trace("menu candidate win=\(n) raw=\(Int(r.minX)),\(Int(r.minY)) \(Int(r.width))x\(Int(r.height)) visual=\(Int(visible.minX)),\(Int(visible.minY)) \(Int(visible.width))x\(Int(visible.height)) titles=[\(candidateTitles.prefix(15).joined(separator: " | "))]")
                }
                guard verifyMenu(r, pid, system: system) else { if now - start > 0.35 { hide() }; return }
                id = n
            }
            let visible = r.insetBy(dx: menuWindowVisualInset, dy: menuWindowVisualInset)
            let menu = CGRect(x: visible.minX, y: top - visible.maxY, width: visible.width, height: visible.height)
            guard let frame = placement(menu, screenFrame: screen.frame, visibleFrame: screen.visibleFrame) else { hide(); return }
            if panel.frame != frame { panel.setFrame(frame, display: true) }
            if !panel.isVisible {
                panel.orderFrontRegardless()
                log.notice("Attached row displayed")
                trace("row shown frame=\(Int(frame.minX)),\(Int(frame.minY)) \(Int(frame.width))x\(Int(frame.height))")
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { _ in
            let now = ProcessInfo.processInfo.systemUptime
            if id != nil && now - lastCheck < 0.045 { return }
            lastCheck = now
            poll()
        }
        poll()
    }
    func pulseStatusItem() {
        guard let button = status.button else { return }
        let original = button.image
        button.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { button.image = original }
    }
    var noticePanel: NSPanel?
    @objc func refresh() {
        guard !flashing else { return }
        flashing = true
        trace("refresh finderTrusted=\(finderAXTrusted()) globalTrusted=\(AXIsProcessTrusted())")
        pulseStatusItem()
        if finderAXTrusted() {
            flashIcons { self.flashing = false }
            return
        }
        if !requestedIconAccess {
            requestedIconAccess = true
            let result = requestFinderAXAccess()
            trace("request finder access returned=\(result)")
        }
        waitForFinderAccessThenFlash(attempts: 0)
    }
    func waitForFinderAccessThenFlash(attempts: Int) {
        if finderAXTrusted() {
            if attempts > 0 { trace("finder access granted after \(attempts) polls") }
            flashIcons { self.flashing = false }
            return
        }
        guard attempts < 18 else {
            flashing = false
            trace("finder access timeout")
            showNotice("需要允许控制「访达」才能闪烁图标\n系统设置 → 隐私与安全性 → 系统与 App 保护覆盖 → 允许控制访达")
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.waitForFinderAccessThenFlash(attempts: attempts + 1)
        }
    }
    func showNotice(_ text: String) {
        noticePanel?.orderOut(nil)
        let size = NSSize(width: 392, height: 68)
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.transient, .canJoinAllSpaces, .ignoresCycle]
        let bg = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        bg.material = .hudWindow
        bg.state = .active
        bg.blendingMode = .behindWindow
        bg.wantsLayer = true
        bg.layer?.cornerRadius = 14
        bg.layer?.cornerCurve = .continuous
        bg.layer?.masksToBounds = true
        let label = NSTextField(wrappingLabelWithString: text)
        label.frame = NSRect(x: 16, y: 10, width: size.width - 32, height: size.height - 20)
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.textColor = .labelColor
        label.alignment = .center
        bg.addSubview(label)
        panel.contentView = bg
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: f.midX - size.width / 2, y: f.maxY - size.height - 12))
        }
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            panel.animator().alphaValue = 1
        }
        noticePanel = panel
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.4) { [weak self, weak panel] in
            guard let panel = panel, self?.noticePanel === panel else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.25
                panel.animator().alphaValue = 0
            }, completionHandler: { panel.orderOut(nil) })
        }
    }
}
if CommandLine.arguments.contains("--test") {
    // Synthetic screen mirroring this Mac: 1470x956, Dock 84pt at bottom.
    let screen = CGRect(x: 0, y: 0, width: 1470, height: 956)
    let visible = CGRect(x: 0, y: 84, width: 1470, height: 839)
    for x in [-1200, 0, 1200] {
        let a = CGRect(x: x, y: 0, width: 1200, height: 800)
        let sf = CGRect(x: x, y: 0, width: 1200, height: 800)
        for y in [0, 300, 493, 700] {
            let m = CGRect(x: x + 20, y: y, width: 163, height: 307)
            if a.contains(m) { let f = placement(m, screenFrame: sf, visibleFrame: a)!; precondition(!m.intersects(f) && a.contains(f) && f.width == refreshRowSize.width && f.height == refreshRowSize.height && f.minX == m.minX) }
        }
        let tall = CGRect(x: x + 300, y: 0, width: 200, height: 800)
        precondition(!placement(tall, screenFrame: sf, visibleFrame: a)!.intersects(tall))
    }
    // Regression: macOS 27 raw menu window 375x409 wraps a 225x259 visible card
    // (75pt transparent inset). Row must match the visible card width and touch it.
    let rightRaw = CGRect(x: 1158, y: 207, width: 375, height: 409)
    let rightMenu = rightRaw.insetBy(dx: menuWindowVisualInset, dy: menuWindowVisualInset)
    let aligned = placement(rightMenu, screenFrame: screen, visibleFrame: visible)!
    precondition(aligned.width == refreshRowSize.width && aligned.height == refreshRowSize.height)
    precondition(aligned.minX == rightMenu.minX && aligned.minY == rightMenu.maxY)
    // Regression: raw menu overhangs left screen edge (x=-37); visible card does too.
    let leftRaw = CGRect(x: -37, y: 231, width: 375, height: 409)
    let leftMenu = leftRaw.insetBy(dx: menuWindowVisualInset, dy: menuWindowVisualInset)
    let alignedLeft = placement(leftMenu, screenFrame: screen, visibleFrame: visible)!
    precondition(alignedLeft.minX == leftMenu.minX && alignedLeft.width == refreshRowSize.width)
    // Regression: menu near screen top -> row goes below, flush with the card.
    let topMenu = CGRect(x: 500, y: 850, width: 225, height: 259)
    let below = placement(topMenu, screenFrame: screen, visibleFrame: visible)!
    precondition(below.maxY == topMenu.minY && below.width == refreshRowSize.width)
    // 27.3.1 measurements from a Retina screenshot: visible card 225x259, native item row 24pt.
    precondition(menuWindowVisualInset == 75)
    precondition(CGSize(width: 375 - 2 * menuWindowVisualInset, height: 409 - 2 * menuWindowVisualInset) == CGSize(width: 225, height: 259))
    // Menu title classification regression checks
    precondition(isDesktopMenuTitles(["新建文件夹", "使用叠放", "更改墙纸…", "排序方式"], strict: true))
    precondition(isDesktopMenuTitles(["New Folder", "Use Stacks", "Change Wallpaper…"], strict: true))
    precondition(!isDesktopMenuTitles(["打开", "拷贝", "删除", "重命名", "共享"], strict: true))
    precondition(!isDesktopMenuTitles([], strict: true))
    print("PASS placement")
    print("PASS menu classification")
    exit(0)
}
if CommandLine.arguments.contains("--diag") {
    print(diagnosticReport())
    var watchSeconds = 0
    if let i = CommandLine.arguments.firstIndex(of: "--diag-watch"), i + 1 < CommandLine.arguments.count {
        watchSeconds = Int(CommandLine.arguments[i + 1]) ?? 0
    }
    if watchSeconds > 0 {
        print("观察菜单层窗口 \(watchSeconds) 秒，请右键桌面空白处…")
        let deadline = Date().addingTimeInterval(TimeInterval(watchSeconds))
        var seen = Set<Int>()
        let system = AXUIElementCreateSystemWide()
        while Date() < deadline {
            if let rows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, 0) as? [[String: Any]] {
                for entry in rows where (entry["kCGWindowLayer"] as? Int) == NSWindow.Level.popUpMenu.rawValue {
                    guard let n = entry["kCGWindowNumber"] as? Int, seen.insert(n).inserted,
                          let b = entry["kCGWindowBounds"] as? [String: Any],
                          let rect = CGRect(dictionaryRepresentation: b as CFDictionary),
                          let pid = entry["kCGWindowOwnerPID"] as? Int else { continue }
                    let titles = menuTitles(rect, pid_t(pid), system: system)
                    print("menu#\(n) owner=\(entry["kCGWindowOwnerName"] ?? "") pid=\(pid) bounds=\(Int(rect.width))x\(Int(rect.height)) verify=\(verifyMenu(rect, pid_t(pid), system: system)) titles=\(titles.prefix(12).joined(separator: " | "))")
                }
            }
            usleep(20000)
        }
    }
    exit(0)
}
if CommandLine.arguments.contains("--flash") {
    DispatchQueue.main.async { flashIcons { app.terminate(nil) } }
    app.run()
} else {
    let companion = Companion()
    app.delegate = companion
    withExtendedLifetime(companion) { app.run() }
}
