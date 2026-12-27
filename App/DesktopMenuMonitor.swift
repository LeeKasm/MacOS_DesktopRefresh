import AppKit
import OSLog

// 优先读取访达菜单树。仅获访达授权时，全局命中测试可能失败。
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
    let card = menuCard(r, majorVersion: osVersion.majorVersion)
    for window in axAttr(ax, "AXWindows") as? [AXUIElement] ?? [] {
        let role = axAttr(window, "AXRole") as? String ?? ""
        guard ["AXMenu", "AXMenuBar", "AXGroup", "AXWindow"].contains(role) else { continue }
        if let frame = axRawFrame(window) {
            guard [r, card].contains(where: {
                abs(frame.minX - $0.minX) <= 40 && abs(frame.minY - $0.minY) <= 40
            }) else { continue }
        } else if role != "AXMenu" { continue }
        walk(window, 0)
    }
    if titles.isEmpty {
        var hit: AXUIElement?
        if AXUIElementCopyElementAtPosition(system, Float(r.midX), Float(card.minY + 14), &hit) == .success,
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

extension AppDelegate {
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
        var lastTitleCheck = -Double.infinity
        // 首次找到菜单后按窗口编号跟踪，避免重复读取辅助功能树。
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
                // 给访达留出创建菜单的时间，避免每个定时器周期都遍历整棵树。
                guard now - lastTitleCheck >= 0.1 else { return }
                lastTitleCheck = now
                let titles = menuTitles(r, pid, system: system)
                guard matchesDesktopMenu(r, titles: titles, majorVersion: osVersion.majorVersion) else {
                    if now - start > 0.35 { hide() }
                    return
                }
                id = n
            }
            let visible = menuCard(r, majorVersion: osVersion.majorVersion)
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
}
