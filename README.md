# DesktopRefresh 自定义菜单开发版

macOS 13+。启动后在系统设置 → 隐私与安全性 → 辅助功能中允许本应用。菜单栏紫色笑脸 提供预览、刷新和退出。按住 Option 右键直接使用原生菜单。无登录项。

观察右键事件并通过辅助功能确认 Finder 空白处菜单，识别中英文的新建文件夹和显示简介。确认后关闭原菜单并弹出 NSMenu，刷新置顶，下方一条分隔线，随后是新建文件夹和显示简介。菜单可能短暂闪现，未匹配时保留原菜单。其他命令会重新唤起 Finder 菜单并按名称执行。排序等子菜单从「显示原生菜单…」进入。刷新通过壁纸短暂遮盖桌面图标，不修改文件。动态壁纸可能不匹配。

运行应用可执行文件加 --test 验证分隔线、排序与刷新绑定。真机需另测空白处、图标、访达窗口、Option 右键与命令回放。修改临时签名后可能需要重新授权。v0.1.0 发布包不含本次修改。

## 下载与自动发布

在 [Releases](https://github.com/LeeKasm/MacOS_DesktopRefresh/releases) 选择标有 Pre-release 的版本，下载带版本号的 DMG。需要校验时，将同一版本的 DMG、ZIP 和 SHA256SUMS 放在同一目录，执行 `shasum -a 256 -c SHA256SUMS`。

在 project.yml 中更新 MARKETING_VERSION（格式为 X.Y.Z），推送到 main。构建成功后，工作流读取应用实际版本，自动创建对应的 vX.Y.Z 标签和预发布版，附带中文说明、自动生成的变更记录和安装包。也可以在 Actions 中选择 main 手动运行。已有 Release 会跳过，不覆盖附件。其他分支只构建。

## 构建

Windows 上编辑 Swift、plist、project.yml 和脚本，保留 LF。推送代码或在 [Actions](https://github.com/LeeKasm/MacOS_DesktopRefresh/actions/workflows/build.yml) 选择 Run workflow。macos-15 使用默认 Xcode 和 XcodeGen。Mac 开发机也可安装 Xcode 和 Homebrew 后执行 bash scripts/build.sh。生成的工程无需提交。

应用位于 build/Derived/Build/Products/Release/DesktopRefresh.app。dist 中的 ZIP 保留应用包权限，DMG 含 Applications 快捷方式。两者与 SHA256SUMS 一并上传到 DesktopRefresh-Universal。build-log 提供构建日志。若失败，先看失败步骤及首条 error，65 只是 xcodebuild 退出码。找不到 appex 时核对嵌入路径，lipo 报错检查两个目标的 ARCHS，codesign 报错检查先扩展后主程序的签名顺序、权限文件及签名后是否又修改了包。hdiutil 失败检查磁盘空间和卷挂载情况。
