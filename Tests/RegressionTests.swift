import AppKit

// 命令行与打包流程共用这些用例，不依赖运行机器的系统版本和访达权限。
func runRegressionTests() {
    let screen = CGRect(x: 0, y: 0, width: 1470, height: 956)
    let visible = CGRect(x: 0, y: 84, width: 1470, height: 839)
    for x in [-1200, 0, 1200] {
        let area = CGRect(x: x, y: 0, width: 1200, height: 800)
        for y in [0, 300, 493] {
            let menu = CGRect(x: x + 20, y: y, width: 163, height: 307)
            let row = placement(menu, screenFrame: area, visibleFrame: area)!
            precondition(!menu.intersects(row) && area.contains(row))
            precondition(row.width == menu.width && row.height == 24 && row.minX == menu.minX)
        }
        let tall = CGRect(x: x + 300, y: 0, width: 200, height: 800)
        let side = placement(tall, screenFrame: area, visibleFrame: area)!
        precondition(!side.intersects(tall) && area.contains(side))
        precondition(placement(area, screenFrame: area, visibleFrame: area) == nil)
    }

    // 原始窗口允许越过屏幕边缘，附加行应与可见卡片对齐。
    for x in [-37, 1158] {
        let raw = CGRect(x: x, y: 207, width: 375, height: 409)
        let menu = menuCard(raw, majorVersion: 27)
        precondition(menu == CGRect(x: x + 75, y: 282, width: 225, height: 259))
        precondition(menuCard(raw, majorVersion: 15) == raw)
        let row = placement(menu, screenFrame: screen, visibleFrame: visible)!
        precondition(row.minX == menu.minX && row.minY == menu.maxY && row.width == menu.width)
        precondition(matchesDesktopMenu(raw, titles: [], majorVersion: 27))
    }
    let top = CGRect(x: 500, y: 664, width: 255, height: 259)
    let below = placement(top, screenFrame: screen, visibleFrame: visible)!
    precondition(below.maxY == top.minY && below.width == top.width)
    precondition(matchesDesktopMenu(top, titles: [], majorVersion: 26))
    let longMenu = CGRect(x: 0, y: 0, width: 375, height: 800)
    precondition(!matchesDesktopMenu(longMenu, titles: [], majorVersion: 27))
    precondition(matchesDesktopMenu(longMenu, titles: ["使用叠放"], majorVersion: 27))
    precondition(!matchesDesktopMenu(screen, titles: [], majorVersion: 27))
    precondition(!matchesDesktopMenu(top, titles: ["打开", "显示简介"], majorVersion: 26))
    precondition(isDesktopMenuTitles(["新建文件夹", "使用叠放", "更改墙纸…", "排序方式"]))
    precondition(isDesktopMenuTitles(["New Folder", "Use Stacks", "Change Wallpaper…"]))
    precondition(isDesktopMenuTitles(["更改桌布…"]))
    precondition(!isDesktopMenuTitles(["打开", "拷贝", "删除", "重命名", "共享"]))
    precondition(!isDesktopMenuTitles(["Get Info", "Sort By"]))
    precondition(!isDesktopMenuTitles(["Open", "New Folder"]))
    precondition(!isDesktopMenuTitles([]))
    print("菜单定位与识别测试通过")
}
