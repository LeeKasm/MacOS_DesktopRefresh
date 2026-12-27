import AppKit

let isSystemAppProtectionModel = osVersion.majorVersion > 27 ||
    (osVersion.majorVersion == 27 && osVersion.minorVersion >= 3)

// 使用字符串键，确保旧版 SDK 也能编译按应用授权的逻辑。
let axPromptKey = "AXTrustedCheckOptionPrompt"
let axTargetKey = "AXTrustedCheckOptionTargetBundleIdentifier"

// 新系统允许单独控制访达，全局授权状态无法代表访达权限。
func finderAXTrusted() -> Bool {
    guard isSystemAppProtectionModel else { return AXIsProcessTrusted() }
    let options: [String: Any] = [axTargetKey: ["com.apple.finder"]]
    return AXIsProcessTrustedWithOptions(options as CFDictionary)
}

func requestFinderAXAccess() -> Bool {
    var options: [String: Any] = [axPromptKey: true]
    if isSystemAppProtectionModel { options[axTargetKey] = ["com.apple.finder"] }
    return AXIsProcessTrustedWithOptions(options as CFDictionary)
}
// 自动请求每次启动只触发一次，用户仍可通过菜单主动申请。
private var requestedIconAccess = false

func requestFinderAccessOnce() {
    guard !requestedIconAccess else { return }
    requestedIconAccess = true
    let result = requestFinderAXAccess()
    trace("request finder access returned=\(result)")
}

// 辅助功能与窗口列表都以主屏左上角为原点。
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
    guard let rect = axRawFrame(item) else { return nil }
    return CGRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height)
}
