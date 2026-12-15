import AppKit
import FinderSync

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.activate(ignoringOtherApps: true)
let alert = NSAlert()
alert.messageText = "DesktopRefresh · 菜单测试版"
alert.informativeText = (FIFinderSyncController.isExtensionEnabled
    ? "Finder 扩展已启用。"
    : "请在系统设置的 Finder 扩展中启用 DesktopRefresh。")
    + "\n关闭本窗口后，在桌面空白处右键查找“刷新”。本版点击仅写入本机系统日志，尚无闪烁效果。"
alert.addButton(withTitle: "完成")
alert.addButton(withTitle: "管理扩展")
if alert.runModal() == .alertSecondButtonReturn {
    FIFinderSyncController.showExtensionManagementInterface()
}
