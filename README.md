# DesktopRefresh · 0.1 菜单验证版

面向 macOS 13 及以上。当前只验证 Finder Sync 能否在桌面空白处提供单个“刷新”菜单项。点击只写固定的本机日志，无提示、无联网、无文件名记录。未实现闪烁，尚无 macOS 图形界面验收结果。

## 可行性与边界

[Apple 的 Finder Sync 指南](https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/Finder.html) 描述的是受监控目录的 Finder 窗口背景。真实桌面是否调用扩展、系统是否折叠菜单，均需实测。扩展只注册用户主目录下的 Desktop，要求容器回调且目标路径完全匹配。Finder 打开 Desktop 本身时也可能显示，这是对照测试，公开参数未提供可靠的桌面窗口标识。重定向的 iCloud 桌面可能不匹配。

参考脚本的 desktop shows icons 属性尚未验证。不要直接切换持久设置，进程被终止时延时恢复代码可能永远不执行。下一阶段先在“脚本编辑器 → 打开字典 → Finder”核实属性和可写性，若需要 Apple 事件还要验证沙盒和自动化授权。当前不申请自动化、辅助功能或录屏权限。只有具备中断安全的实现才进行 80 ms 测试，检查原本隐藏状态、连续点击、进程退出、多显示器、图标坐标和其他窗口。若系统不给桌面菜单，可考虑快捷指令或服务作为手动入口，无法保证一级右键。禁止注入、重启 Finder 或修改安全设置。

## 构建

Windows 上编辑 Swift、plist、project.yml 和脚本，保留 LF。推送代码或在 [Actions](https://github.com/LeeKasm/MacOS_DesktopRefresh/actions/workflows/build.yml) 选择 Run workflow。macos-15 使用默认 Xcode 和 XcodeGen。Mac 开发机也可安装 Xcode 和 Homebrew 后执行 bash scripts/build.sh。生成的工程无需提交。

应用位于 build/Derived/Build/Products/Release/DesktopRefresh.app。dist 中的 ZIP 保留应用包权限，DMG 含 Applications 快捷方式。两者与 SHA256SUMS 一并上传到 DesktopRefresh-Universal。build-log 提供构建日志。若失败，先看失败步骤及首条 error，65 只是 xcodebuild 退出码。找不到 appex 时核对嵌入路径，lipo 报错检查两个目标的 ARCHS，codesign 报错检查先扩展后主程序的签名顺序、权限文件及签名后是否又修改了包。hdiutil 失败检查磁盘空间和卷挂载情况。

## 安装和验收（不需要 Xcode）

1. 从成功运行的 Artifacts 下载 DesktopRefresh-Universal 并解压。在该目录可运行 shasum -a 256 -c SHA256SUMS 检查完整性。打开 DMG，将应用拖到 Applications，推出磁盘映像，从应用程序目录启动。
2. 免费 Ad-hoc 签名没有开发者身份或公证。签名校验成功仍可能被 Gatekeeper 或扩展系统拒绝。仅当确认来源可信时按 [Apple 说明](https://support.apple.com/zh-cn/102445) 在“隐私与安全性”使用系统提供的“仍要打开”。若无此选项、提示损坏或扩展被拒绝，停止并记录报错。不要删除隔离属性或关闭系统保护。正式分发需另行配置同团队 Developer ID、强化运行时和公证，本流程不使用这些服务。
3. 点击“管理扩展”，或在系统设置中搜索“扩展”，在 Finder 扩展中启用 DesktopRefresh（部分版本位于“通用 → 登录项与扩展”）。关闭引导后主程序退出。无需登录项，扩展由系统按需加载。
4. 启用前在终端执行以下命令，保持运行，测试结束按 Control-C。

~~~sh
log stream --level debug --predicate 'subsystem == "io.github.leekasm.DesktopRefresh"'
~~~

5. 记录 sw_vers、uname -m、是否使用 iCloud 桌面。检查 registered Desktop，再在真实桌面空白处右键，记录一级、子菜单或缺失。点击后应依次看到 returned menu 和 refresh clicked。重复 20 次，确认无窗口弹出和 Finder 卡顿。图标此时不会闪烁。
6. 在 Finder 打开 ~/Desktop 并右键空白处作对照，再测文件、子目录背景和下载目录，后三者不应出现菜单。若只有对照成功，不能判定桌面支持。container without target 或 ignored different directory 分别表示缺少目标或路径不符。若无加载日志，用 pluginkit -m -A -i io.github.leekasm.DesktopRefresh.RefreshFinder 检查注册，查看控制台中对应的签名或沙盒错误。重启 Mac 后不打开主程序再测真实桌面。

## 卸载

关闭 Finder 扩展开关，退出引导，将应用移至废纸篓，删除下载包。没有登录项、守护进程或桌面设置需要恢复。系统自行管理沙盒容器和日志。
