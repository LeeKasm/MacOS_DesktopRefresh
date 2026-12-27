import AppKit

// 仅在显式传入 --trace 时向终端输出，不保存坐标或菜单标题。
func trace(_ message: @autoclosure () -> String) {
    guard CommandLine.arguments.contains("--trace") else { return }
    print(message())
}

func diagnosticReport() -> String {
    let trusted = AXIsProcessTrusted()
    let finderTrusted = finderAXTrusted()
    var lines = [
        "DesktopRefresh \(appVersion) 诊断",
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

func runDiagnostics() {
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
                          let pid = entry["kCGWindowOwnerPID"] as? Int,
                          NSRunningApplication(processIdentifier: pid_t(pid))?.bundleIdentifier == "com.apple.finder" else { continue }
                    let titles = menuTitles(rect, pid_t(pid), system: system)
                    let matched = matchesDesktopMenu(rect, titles: titles, majorVersion: osVersion.majorVersion)
                    let summary = titles.prefix(12).joined(separator: " | ")
                    print("访达菜单 #\(n) 尺寸 \(Int(rect.width))×\(Int(rect.height)) 匹配 \(matched) 标题 \(summary)")
                }
            }
            usleep(20000)
        }
    }
}
