import AppKit

// 新系统实测窗口外层有 75 点透明边距。边距不能吞掉整张卡片。
func menuCard(_ raw: CGRect, majorVersion: Int) -> CGRect {
    let inset: CGFloat = 75
    guard majorVersion >= 27, raw.width >= 2 * inset + 88, raw.height > 2 * inset else { return raw }
    return raw.insetBy(dx: inset, dy: inset)
}

let refreshRowSize = CGSize(width: 225, height: 24)

func placement(_ menu: CGRect, screenFrame: CGRect, visibleFrame: CGRect) -> CGRect? {
    let size = CGSize(width: menu.width, height: refreshRowSize.height)
    // 优先贴在上方，靠近屏幕顶部时改用下方。
    let above = CGRect(x: menu.minX, y: menu.maxY, width: size.width, height: size.height)
    let below = CGRect(x: menu.minX, y: menu.minY - size.height, width: size.width, height: size.height)
    func verticalFit(_ rect: CGRect) -> Bool {
        rect.minY >= visibleFrame.minY && rect.maxY <= visibleFrame.maxY + 0.5
    }
    for rect in [above, below] where verticalFit(rect) &&
        rect.minX >= min(screenFrame.minX, menu.minX) - 0.5 &&
        rect.maxX <= max(screenFrame.maxX, menu.maxX) + 0.5 {
        return rect
    }
    // 上下都放不下时，在菜单侧面显示紧凑按钮。
    let y = min(max(menu.maxY - size.height, visibleFrame.minY), visibleFrame.maxY - size.height)
    for sx in [menu.minX - 90, menu.maxX] {
        let rect = CGRect(x: sx, y: y, width: 88, height: size.height)
        if rect.minX >= screenFrame.minX && rect.maxX <= screenFrame.maxX && verticalFit(rect) { return rect }
    }
    return nil
}

private let desktopCommands: Set<String> = [
    "新建文件夹", "New Folder", "新增檔案夾", "使用叠放", "Use Stacks", "使用堆疊",
    "更改壁纸", "更改墙纸", "Change Wallpaper", "更改桌布"
]
private let fileCommands: Set<String> = [
    "拷贝", "Copy", "共享", "Share", "打开", "打開", "Open", "删除", "Delete", "重命名", "重新命名", "Rename",
    "移到废纸篓", "丟到垃圾桶", "Move to Trash", "打开方式", "Open With"
]

func isDesktopMenuTitles(_ titles: [String]) -> Bool {
    let suffixes = CharacterSet(charactersIn: "… .")
    let commands = Set(titles.map { $0.trimmingCharacters(in: suffixes) })
    // “显示简介”和“排序方式”也出现在其他菜单中，不能单独作为依据。
    return commands.isDisjoint(with: fileCommands) && !commands.isDisjoint(with: desktopCommands)
}

func matchesDesktopMenu(_ raw: CGRect, titles: [String], majorVersion: Int) -> Bool {
    guard (110...560).contains(raw.width), (140...1000).contains(raw.height) else { return false }
    if !titles.isEmpty { return isDesktopMenuTitles(titles) }
    // 未授权或访达暂时没有返回标题时，仅接受接近已知桌面菜单的尺寸。
    let card = menuCard(raw, majorVersion: majorVersion)
    return (120...310).contains(card.width) && (200...450).contains(card.height)
}
