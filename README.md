# DesktopRefresh 0.2.7 原生菜单附加行实验版

从 DMG 将 DesktopRefresh.app 拖到「应用程序」，启动并在「隐私与安全性」中授权后，右键桌面空白区域。附加行跟随访达菜单，通常与菜单卡片同宽，贴合在卡片上方，空间不够时贴到下方。按住 Option 右键跳过附加行。菜单栏图标可开关附加行、直接刷新或退出。避免同时运行会替换原生菜单的旧版本。

原生菜单由 Finder 生成和处理，附加行使用独立 NSPanel，不参与原生菜单键盘导航。仅观察鼠标按下事件与菜单窗口，菜单出现时短时轮询窗口位置，不模拟菜单命令。点击刷新只高亮桌面图标，不读取壁纸、不重启 Finder、不修改文件。

## 权限（macOS 27.3 起为按目标授权）

| 系统 | 授权位置 | 说明 |
|---|---|---|
| macOS 27.3 及以上 | 系统设置 → 隐私与安全性 → **系统与 App 保护覆盖** → 点按 `+` 添加 DesktopRefresh → 只勾选 **访达** → 控制方式设为「任何时候」 | 27.3 把原来的「辅助功能」拆分为「无障碍」与「系统与 App 保护覆盖」。普通 App 需在此授权才能读取 Finder 菜单、图标位置并让图标闪烁。修改授权后请退出并重新打开 DesktopRefresh |
| macOS 27.2 及以下 | 系统设置 → 隐私与安全性 → **辅助功能** → 勾选 DesktopRefresh | 使用 `AXIsProcessTrusted` 全局授权 |

未授权时：右键仍可显示「刷新」行（按窗口几何宽松判定），点击后菜单栏图标短暂变为刷新符号，轮询等待授权，超时后在屏幕顶部提示；桌面图标闪烁需要「控制访达」权限。

排查命令：

```bash
# 打印系统版本、全局/控制 Finder 权限、Finder AX 窗口访问结果与授权路径
/Applications/DesktopRefresh.app/Contents/MacOS/DesktopRefresh --diag

# 额外观察 8 秒内的菜单层窗口（期间请右键桌面空白处一次）
/Applications/DesktopRefresh.app/Contents/MacOS/DesktopRefresh --diag --diag-watch 8

# 直接触发一次图标闪烁（需要控制访达权限）
/Applications/DesktopRefresh.app/Contents/MacOS/DesktopRefresh --flash
```


默认不写追踪文件。退出已有实例后，可从终端加上 `--trace` 启动应用，观察权限、附加行和闪烁耗时。旧版日志保留在原位置。使用 `--diag --diag-watch 8` 会在终端显示访达菜单标题，分享前请检查内容。

## 构建与验证

在装有 Xcode 和 XcodeGen 的 Mac 上运行 `bash scripts/build.sh`。本机签名要求见下文。脚本检查主程序和扩展的双架构与签名，执行 `--test`，验证 DMG、ZIP 和 SHA256SUMS。产物位于 `dist/`。

只运行已安装版本的回归测试可执行：

```bash
/Applications/DesktopRefresh.app/Contents/MacOS/DesktopRefresh --test
```

分支推送和拉取请求会触发自动构建。仅 main 分支构建成功后尝试创建对应版本的预发布版，已有发布保留原附件。

### 发布前实机检查

- 分别在旧系统和新系统检查未授权、仅授权访达（如适用）、授权后重启及撤销权限。
- 右键桌面空白处及按住 Control 单击，确认附加行贴合菜单。检查屏幕边缘、副屏、子菜单和 Esc。
- 右键文件、文件夹，按住 Option 右键或关闭附加行时，确认不误显示。
- 分别从附加行、菜单栏和已启用的 Finder Sync 扩展触发刷新，确认只闪烁一次，文件和选择状态不变。

### 已知限制

菜单外框边距仍基于实测值，无法读取标题时只能按尺寸估计，可能误判。标题识别覆盖简体中文、繁体中文和英文。附加行不参与原生键盘导航。叠放组或无本地地址的图标可能跳过高亮。

## 本机开发签名

本地 scripts/build.sh 使用 scripts/sign-local.sh，从登录钥匙串查找唯一的 AttachedRefresh Local Development 签名身份，依次签名扩展和主应用。请保留该身份，不要将密钥上传到仓库。可单独执行 bash scripts/sign-local.sh /path/to/DesktopRefresh.app。签名后使用 codesign -dr - 检查应用标识和证书指纹。源码更新后仍需沿用相同标识与证书。若要迁移到别的 Mac，需要另行配置身份和权限。

GitHub Actions 仍使用临时签名，和这台 Mac 上的本地证书不同。此证书不提供 Developer ID 或公证。程序在缺少权限时，每次运行至多自动提示一次，可从菜单栏「图标闪烁权限…」手动打开授权页。


[历史版本与测试记录](CHANGELOG.md)
