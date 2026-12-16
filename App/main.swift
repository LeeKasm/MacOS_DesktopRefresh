import AppKit
import FinderSync
import OSLog

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let log = Logger(subsystem: "io.github.leekasm.AttachedRefresh", category: "Flash")

// Only draw a translucent highlight inside the alpha mask of each Finder icon.
// No desktop image, screen capture, Finder settings or changes to files.
func iconHighlights() -> [NSPanel] {
    guard AXIsProcessTrusted(),
          let finder = NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.finder").first,
          let top = NSScreen.screens.first?.frame.maxY else {return []}
    let ax = AXUIElementCreateApplication(finder.processIdentifier)
    AXUIElementSetMessagingTimeout(ax, 0.15)
    func attribute(_ item: AXUIElement, _ key: String) -> CFTypeRef? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(item, key as CFString, &value)
        return value
    }
    func children(_ item: AXUIElement) -> [AXUIElement] {
        attribute(item,"AXChildren") as? [AXUIElement] ?? []
    }
    func frame(_ item: AXUIElement) -> CGRect? {
        guard let raw = attribute(item,"AXFrame"), CFGetTypeID(raw) == AXValueGetTypeID() else {return nil}
        var rect = CGRect.zero
        guard AXValueGetValue(raw as! AXValue,.cgRect,&rect) else {return nil}
        return CGRect(x:rect.minX,y:top-rect.maxY,width:rect.width,height:rect.height)
    }
    var panels = [NSPanel]()
    let windows = attribute(ax,"AXWindows") as? [AXUIElement] ?? []
    for window in windows where attribute(window,"AXRole") as? String == "AXScrollArea" {
        guard let desktop = frame(window), NSScreen.screens.contains(where:{desktop.contains($0.visibleFrame)}) else {continue}
        for group in children(window) where attribute(group,"AXRole") as? String == "AXGroup" {
            for icon in children(group) where attribute(icon,"AXRole") as? String == "AXImage" {
                guard let r = frame(icon), (12...160).contains(r.width), (12...160).contains(r.height),
                      desktop.contains(r), let url = attribute(icon,"AXURL") as? URL, url.isFileURL else {continue}
                let image = NSWorkspace.shared.icon(forFile:url.path)
                let mask = NSImage(size:r.size,flipped:false) { bounds in
                    image.draw(in:bounds)
                    NSColor.white.setFill()
                    bounds.fill(using:.sourceIn)
                    return true
                }
                let view = NSImageView(frame:NSRect(origin:.zero,size:r.size))
                view.image = mask
                view.imageScaling = .scaleAxesIndependently
                let panel = NSPanel(contentRect:r,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
                panel.level = NSWindow.Level(rawValue:Int(CGWindowLevelForKey(.desktopIconWindow))+1)
                panel.isOpaque = false
                panel.backgroundColor = .clear
                panel.hasShadow = false
                panel.hidesOnDeactivate = false
                panel.ignoresMouseEvents = true
                panel.animationBehavior = .none
                panel.collectionBehavior = [.stationary,.ignoresCycle,.transient]
                panel.contentView = view
                panel.setFrame(r,display:false)
                panel.alphaValue = 0.78
                panels.append(panel)
            }
        }
    }
    return panels
}
private var requestedIconAccess = false
func flashIcons(done: @escaping () -> Void) {
    guard AXIsProcessTrusted() else {
        if !requestedIconAccess {
            requestedIconAccess = true
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt":true] as CFDictionary)
        }
        log.notice("Icon pulse requires Accessibility")
        done()
        return
    }
    let panels = iconHighlights()
    panels.forEach { $0.orderFrontRegardless() }
    log.notice("Icon pulse count: \(panels.count)")
    DispatchQueue.main.asyncAfter(deadline:.now()+0.065) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.085
            panels.forEach { $0.animator().alphaValue = 0 }
        } completionHandler: {
            panels.forEach { $0.orderOut(nil) }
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
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.activeAlways,.mouseEnteredAndExited,.inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { hover = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { resetHover() }
    func resetHover() { hover = false; needsDisplay = true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { performClick(nil) }
    override func draw(_ dirtyRect: NSRect) {
        if hover {
            NSColor.selectedContentBackgroundColor.setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx:4,dy:4), xRadius:8,yRadius:8).fill()
        }
        let color: NSColor = hover ? .selectedMenuItemTextColor : .labelColor
        let font = NSFont.menuFont(ofSize: 0)
        let label = NSAttributedString(string:title,attributes:[.font:font,.foregroundColor:color])
        label.draw(at:NSPoint(x:31,y:round((bounds.height-label.size().height)/2)))
        if let image = NSImage(systemSymbolName:"arrow.clockwise",accessibilityDescription:nil)?
            .withSymbolConfiguration(.init(paletteColors:[color])) {
            image.draw(in:NSRect(x:10,y:(bounds.height-15)/2,width:15,height:15))
        }
    }
}
func placement(_ menu: CGRect, _ area: CGRect) -> CGRect? {
    let h: CGFloat = 32, gap: CGFloat = 2
    let top = CGRect(x:menu.minX,y:menu.maxY+gap,width:menu.width,height:h)
    let bottom = CGRect(x:menu.minX,y:menu.minY-gap-h,width:menu.width,height:h)
    for rect in [top,bottom] where area.contains(rect) { return rect }
    for x in [menu.minX-90,menu.maxX+gap] {
        let rect = CGRect(x:x,y:menu.maxY-h,width:88,height:h)
        if area.contains(rect) { return rect }
    }
    return nil
}
final class Companion: NSObject, NSApplicationDelegate {
    let panel = NSPanel(contentRect:.zero, styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    let row = RefreshRow(title:"刷新",target:nil,action:nil)
    var timer: Timer?
    var monitor: Any?
    var flashing = false
    let system = AXUIElementCreateSystemWide()
    let status = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
    let mode = NSMenuItem(title:"在桌面菜单旁显示刷新",action:#selector(toggle),keyEquivalent:"")
    func application(_ application: NSApplication, open urls: [URL]) {
        if urls.contains(where: { $0.absoluteString == "leekasm-attached-refresh://flash" }) { refresh() }
    }
    override init() {
        super.init()
        panel.level = .popUpMenu
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.transient,.canJoinAllSpaces,.ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        let bg = NSVisualEffectView(frame:NSRect(x:0,y:0,width:163,height:32))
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
        row.autoresizingMask = [.width,.height]
        row.isBordered = false
        row.target = self
        row.action = #selector(clicked)
        bg.addSubview(row)
        status.button?.image = NSApp.applicationIconImage.copy() as? NSImage
        status.button?.image?.size = NSSize(width:21,height:21)
        status.button?.toolTip = "桌面刷新 · 原生菜单"
        let menu = NSMenu()
        menu.addItem(withTitle:"刷新桌面",action:#selector(refresh),keyEquivalent:"").target = self
        mode.target = self
        menu.addItem(mode)
        menu.addItem(withTitle:"图标闪烁权限…",action:#selector(precision),keyEquivalent:"").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle:"退出桌面刷新",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        status.menu = menu
        mode.state = UserDefaults.standard.bool(forKey:"hideRow") ? .off : .on
        AXUIElementSetMessagingTimeout(system,0.06)
        monitor = NSEvent.addGlobalMonitorForEvents(matching:[.rightMouseDown,.leftMouseDown,.otherMouseDown]) { [weak self] e in
            guard let self = self else { return }
            let p = NSEvent.mouseLocation
            if e.type == .leftMouseDown && self.panel.isVisible && self.panel.frame.contains(p) {
                self.clicked()
                return
            }
            self.hide()
            guard self.mode.state == .on, !e.modifierFlags.contains(.option),
                  e.type == .rightMouseDown || (e.type == .leftMouseDown && e.modifierFlags.contains(.control)) else {return}
            self.watch(p)
        }
        log.notice("Attached mode started")
    }
    @objc func precision() {
        if !AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt":true] as CFDictionary) {
            NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        } else {
            let alert = NSAlert()
            alert.messageText = "已允许图标闪烁"
            alert.informativeText = "仅高亮桌面图标，壁纸和文件名保持不变。"
            alert.runModal()
        }
    }
    @objc func toggle() {
        hide()
        mode.state = mode.state == .on ? .off : .on
        UserDefaults.standard.set(mode.state == .off,forKey:"hideRow")
    }
    func hide() {
        timer?.invalidate()
        timer = nil
        panel.orderOut(nil)
        row.resetHover()
    }
    @objc func clicked() {
        guard timer != nil else { return }
        hide()
        refresh()
    }
    func verify(_ r: CGRect, _ pid:pid_t) -> Bool {
        // When trusted, check Finder's desktop-specific commands without changing its menu.
        guard AXIsProcessTrusted() else {
            // Conservative fallback for compact desktop menus. Skip long file menus.
            return (120...250).contains(r.width) && (235...380).contains(r.height)
        }
        var hit:AXUIElement?
        AXUIElementCopyElementAtPosition(system,Float(r.midX),Float(r.minY+14),&hit)
        guard let item=hit else {return false}
        var owner:pid_t=0
        AXUIElementGetPid(item,&owner)
        guard owner==pid else {return false}
        func attr(_ e:AXUIElement,_ key:String)->CFTypeRef? {
            var v:CFTypeRef?
            AXUIElementCopyAttributeValue(e,key as CFString,&v)
            return v
        }
        guard let v=attr(item,"AXParent"),CFGetTypeID(v)==AXUIElementGetTypeID(),
              let children=attr(v as! AXUIElement,"AXChildren") as? [AXUIElement] else {return false}
        let titles=children.compactMap{attr($0,"AXTitle") as? String}
        return titles.contains(where:{["新建文件夹","New Folder","新增檔案夾"].contains($0)}) &&
            titles.contains(where:{["使用叠放","Use Stacks","使用堆疊","更改墙纸…","Change Wallpaper…"].contains($0)})
    }
    func watch(_ point:NSPoint) {
        guard let screen=NSScreen.screens.first(where:{$0.visibleFrame.contains(point)}),
              let top=NSScreen.screens.first?.frame.maxY,
              let pid=NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.finder").first?.processIdentifier else {return}
        let q = CGPoint(x:point.x,y:top-point.y)
        var id:Int?
        let start=ProcessInfo.processInfo.systemUptime
        var lastCheck = start
        func poll() {
            let now=ProcessInfo.processInfo.systemUptime
            guard let rows=CGWindowListCopyWindowInfo(.optionOnScreenOnly,0) as? [[String:Any]] else {hide();return}
            var found:(Int,CGRect)?
            for entry in rows {
                guard let layer=entry["kCGWindowLayer"] as? Int,
                      let b=entry["kCGWindowBounds"] as? [String:Any],
                      let rect=CGRect(dictionaryRepresentation:b as CFDictionary) else {continue}
                if layer==0 && rect.contains(q) {hide();return}
                guard entry["kCGWindowOwnerPID"] as? Int == Int(pid),
                      layer == NSWindow.Level.popUpMenu.rawValue,
                      let n=entry["kCGWindowNumber"] as? Int,
                      id == nil || id == n, rect.width>90,rect.height>100,
                      rect.insetBy(dx:-15,dy:-15).contains(q) else {continue}
                found=(n,rect)
            }
            guard let (n,r)=found else {
                if id != nil || now-start>0.55 {hide()}
                return
            }
            if id==nil {
                guard verify(r,pid) else {if now-start>0.35 {hide()};return}
                id=n
            }
            let menu=CGRect(x:r.minX,y:top-r.maxY,width:r.width,height:r.height)
            guard let frame=placement(menu,screen.visibleFrame) else {hide();return}
            if panel.frame != frame {panel.setFrame(frame,display:true)}
            if !panel.isVisible {
                panel.orderFrontRegardless()
                log.notice("Attached row displayed")
            }
        }
        timer=Timer.scheduledTimer(withTimeInterval:0.02,repeats:true){ _ in
            let now=ProcessInfo.processInfo.systemUptime
            if id != nil && now-lastCheck<0.045 {return}
            lastCheck=now
            poll()
        }
        poll()
    }
    @objc func refresh() {
        guard !flashing else { return }
        flashing = true
        flashIcons { self.flashing = false }
    }
}
if CommandLine.arguments.contains("--test") {
    for x in [-1200,0,1200] {
        let a=CGRect(x:x,y:0,width:1200,height:800)
        for y in [0,300,493,700] {
            let m=CGRect(x:x+20,y:y,width:163,height:307)
            if a.contains(m) {let f=placement(m,a)!;precondition(!m.intersects(f) && a.contains(f) && f.width==m.width)}
        }
        let tall=CGRect(x:x+300,y:0,width:200,height:800)
        precondition(!placement(tall,a)!.intersects(tall))
    }
    print("PASS placement")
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
