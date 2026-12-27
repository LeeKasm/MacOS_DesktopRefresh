import AppKit
import OSLog

final class AppDelegate: NSObject, NSApplicationDelegate {
    let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let row = RefreshRow(title: "刷新", target: nil, action: nil)
    private var noticePanel: NSPanel?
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
        configurePanel()
        configureStatusMenu()
        startMouseMonitor()
    }

    private func configurePanel() {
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
    }

    private func configureStatusMenu() {
        status.button?.image = NSApp.applicationIconImage.copy() as? NSImage
        status.button?.image?.size = NSSize(width: 21, height: 21)
        status.button?.toolTip = "桌面刷新 · 原生菜单"
        let menu = NSMenu()
        menu.addItem(withTitle: "刷新桌面", action: #selector(refresh), keyEquivalent: "").target = self
        mode.target = self
        menu.addItem(mode)
        menu.addItem(withTitle: "权限诊断…", action: #selector(showDiagnosis), keyEquivalent: "").target = self
        menu.addItem(withTitle: "图标闪烁权限…", action: #selector(showAccessSettings), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出桌面刷新", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        status.menu = menu
        mode.state = UserDefaults.standard.bool(forKey: "hideRow") ? .off : .on
    }

    private func startMouseMonitor() {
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
            self.watch(p)
        }
        log.notice("Attached mode started (\(appVersion), finderTrusted=\(finderAXTrusted(), privacy: .public))")
        trace("start v\(appVersion) os=\(osVersion.majorVersion).\(osVersion.minorVersion).\(osVersion.patchVersion) finderTrusted=\(finderAXTrusted()) globalTrusted=\(AXIsProcessTrusted()) hideRow=\(mode.state == .off)")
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

    @objc func showAccessSettings() {
        trace("showAccessSettings finderTrusted=\(finderAXTrusted()) globalTrusted=\(AXIsProcessTrusted())")
        if finderAXTrusted() {
            let alert = NSAlert()
            alert.messageText = "已允许图标闪烁"
            alert.informativeText = "当前已可控制「访达」，点击「刷新」会高亮闪烁桌面图标。"
            alert.runModal()
        } else {
            // 旧版辅助功能深链在新版系统上可能失效，统一打开隐私设置。
            let result = requestFinderAXAccess()
            trace("showAccessSettings request returned=\(result)")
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

    func pulseStatusItem() {
        guard let button = status.button else { return }
        let original = button.image
        button.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { button.image = original }
    }

    @objc func refresh() {
        guard !flashing else { return }
        flashing = true
        trace("refresh finderTrusted=\(finderAXTrusted()) globalTrusted=\(AXIsProcessTrusted())")
        pulseStatusItem()
        if finderAXTrusted() {
            flashIcons { self.flashing = false }
            return
        }
        requestFinderAccessOnce()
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
            let path = isSystemAppProtectionModel ? "系统与 App 保护覆盖 → 允许控制访达" : "辅助功能 → 勾选 DesktopRefresh"
            showNotice("需要允许控制「访达」才能闪烁图标\n系统设置 → 隐私与安全性 → \(path)")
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
