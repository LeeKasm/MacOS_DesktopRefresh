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

// Only replace a verified Finder background menu. No event tap or keyboard monitor.
final class Companion: NSObject {
    let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    var monitor: Any?
    var flashing = false
    var origin = CGPoint.zero
    var generation = 0
    let marker: Int64 = 805132
    let system = AXUIElementCreateSystemWide()
    override init() {
        super.init()
        AXUIElementSetMessagingTimeout(system, 0.15)
        status.button?.title = "↻"
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"), let icon = NSImage(contentsOf: url) {
            icon.size = NSSize(width: 21, height: 21)
            status.button?.title = ""
            status.button?.image = icon
            status.button?.toolTip = "桌面刷新"
        }
        let menu = NSMenu()
        menu.addItem(withTitle:"刷新桌面",action:#selector(refresh),keyEquivalent:"").target = self
        menu.addItem(withTitle:"预览右键菜单",action:#selector(preview),keyEquivalent:"").target = self
        menu.addItem(withTitle:"辅助功能设置…",action:#selector(settings),keyEquivalent:"").target = self
        menu.addItem(withTitle:"退出 DesktopRefresh",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        status.menu = menu
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.rightMouseDown,.leftMouseDown]) { [weak self] e in
            guard let self = self, let cg = e.cgEvent,
                cg.getIntegerValueField(.eventSourceUserData) != self.marker else { return }
            self.generation += 1
            guard e.type == .rightMouseDown, !e.modifierFlags.contains(.option),
                  AXIsProcessTrusted(), self.outsideWindows(cg.location) else { return }
            self.origin = cg.location
            self.lookup(self.generation, 6, nil)
        }
        if !CommandLine.arguments.contains("--test") {
            let trusted = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt":true] as CFDictionary)
            log.notice("Accessibility enabled: \(trusted)")
        }
    }
    @objc func settings() {
        NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
    func outsideWindows(_ p: CGPoint) -> Bool {
        guard let rows = CGWindowListCopyWindowInfo(.optionOnScreenOnly,0) as? [[String:Any]] else { return false }
        return !rows.contains { row in
            guard (row[kCGWindowLayer as String] as? Int) == 0,
                  let b = row[kCGWindowBounds as String] as? [String:Any],
                  let r = CGRect(dictionaryRepresentation:b as CFDictionary) else { return false }
            return r.contains(p)
        }
    }
    func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element,key as CFString,&value)
        return value
    }
    func native() -> AXUIElement? {
        guard let finder = NSWorkspace.shared.frontmostApplication,
              finder.bundleIdentifier == "com.apple.finder" else { return nil }
        let ax = AXUIElementCreateApplication(finder.processIdentifier)
        if let v = attribute(ax,"AXShownMenuUIElement"), CFGetTypeID(v) == AXUIElementGetTypeID() {
            return (v as! AXUIElement)
        }
        for dx in [12,-12] {
            for dy in [12,-12] {
                var hit: AXUIElement?
                AXUIElementCopyElementAtPosition(system,Float(origin.x)+Float(dx),Float(origin.y)+Float(dy),&hit)
                guard let element = hit else { continue }
                var pid: pid_t = 0
                AXUIElementGetPid(element,&pid)
                guard pid == finder.processIdentifier else { continue }
                if attribute(element,"AXRole") as? String == "AXMenu" { return element }
                if let v = attribute(element,"AXParent"), CFGetTypeID(v) == AXUIElementGetTypeID() {
                    let parent = v as! AXUIElement
                    if attribute(parent,"AXRole") as? String == "AXMenu" { return parent }
                }
            }
        }
        return nil
    }
    func lookup(_ token: Int, _ remaining: Int, _ command: String?) {
        DispatchQueue.main.asyncAfter(deadline:.now()+0.04) {
            guard token == self.generation else { return }
            guard let menu = self.native(), let children = self.attribute(menu,"AXChildren") as? [AXUIElement], !children.isEmpty else {
                if remaining > 0 { self.lookup(token,remaining-1,command) }
                else { log.notice("No accessible Finder menu") }
                return
            }
            let titles = children.map { self.attribute($0,"AXTitle") as? String ?? "" }
            guard let first = titles.first, ["新建文件夹","New Folder"].contains(first),
                  let info = titles.first(where:{ ["显示简介","Get Info"].contains($0) }) else { return }
            if let command = command {
                if let i = titles.firstIndex(of:command), self.attribute(children[i],"AXEnabled") as? Bool == true {
                    let outcome = AXUIElementPerformAction(children[i],"AXPress" as CFString)
                    log.notice("Finder command result: \(outcome.rawValue)")
                }
                return
            }
            let custom = self.build(titles,first,info)
            for item in custom.items {
                if let name = item.representedObject as? String, let i = titles.firstIndex(of:name) {
                    item.isEnabled = self.attribute(children[i],"AXEnabled") as? Bool ?? true
                }
            }
            guard AXUIElementPerformAction(menu,"AXCancel" as CFString) == .success else {
                log.notice("Finder menu did not accept AXCancel")
                return
            }
            DispatchQueue.main.asyncAfter(deadline:.now()+0.05) {
                guard self.generation == token else { return }
                log.notice("Custom desktop menu")
                custom.popUp(positioning:nil,at:NSPoint(x:self.origin.x,y:CGDisplayBounds(CGMainDisplayID()).height-self.origin.y),in:nil)
            }
        }
    }
    func build(_ titles:[String], _ folder:String, _ info:String) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title:String, _ command:String) {
            let item = menu.addItem(withTitle:title,action:#selector(replay(_:)),keyEquivalent:"")
            item.target = self
            item.representedObject = command
        }
        menu.addItem(withTitle:"刷新",action:#selector(refresh),keyEquivalent:"").target = self
        menu.addItem(.separator())
        add("新建文件夹",folder)
        add("显示简介",info)
        for title in titles where ["更改墙纸…","更改壁纸…","使用叠放","整理","显示查看选项","Change Wallpaper…","Use Stacks","Clean Up","Show View Options"].contains(title) {
            add(title,title)
        }
        menu.addItem(.separator())
        menu.addItem(withTitle:"显示原生菜单…",action:#selector(replay(_:)),keyEquivalent:"").target = self
        return menu
    }
    @objc func replay(_ sender:NSMenuItem) {
        let point = origin
        let token = generation
        DispatchQueue.main.asyncAfter(deadline:.now()+0.12) {
            guard token == self.generation, self.outsideWindows(point),
                  NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder" else { return }
            for kind in [CGEventType.rightMouseDown,.rightMouseUp] {
                let e = CGEvent(mouseEventSource:nil,mouseType:kind,mouseCursorPosition:point,mouseButton:.right)
                e?.setIntegerValueField(.eventSourceUserData,value:self.marker)
                e?.post(tap:.cghidEventTap)
            }
            if let title = sender.representedObject as? String { self.lookup(token,6,title) }
        }
    }
    @objc func preview() {
        let menu = build([],"新建文件夹","显示简介")
        for item in menu.items where item.title != "刷新" { item.isEnabled = false }
        menu.popUp(positioning:nil,at:NSEvent.mouseLocation,in:nil)
    }
    @objc func refresh() {
        guard !flashing else { return }
        flashing = true
        let panels = NSScreen.screens.compactMap(cover)
        panels.forEach { $0.orderFrontRegardless() }
        log.notice("companion flash panels: \(panels.count)")
        DispatchQueue.main.asyncAfter(deadline:.now()+0.10) {
            panels.forEach { $0.orderOut(nil) }
            self.flashing = false
        }
    }
}
if CommandLine.arguments.contains("--test") {
    let c = Companion()
    let menu = c.build(["使用叠放","整理"],"新建文件夹","显示简介")
    precondition(menu.items.prefix(4).map { $0.isSeparatorItem ? "-" : $0.title } == ["刷新","-","新建文件夹","显示简介"])
    precondition(menu.items[0].action == #selector(Companion.refresh))
    print("PASS",menu.items.map { $0.isSeparatorItem ? "-" : $0.title },AXIsProcessTrusted())
    exit(0)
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
    let companion = Companion()
    withExtendedLifetime(companion) { app.run() }
}
