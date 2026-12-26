# DesktopRefresh 0.2.6 原生菜单附加行实验版

从 DMG 将 DesktopRefresh.app 拖到「应用程序」，启动并在「隐私与安全性」中授权后，右键桌面空白区域。附加行跟随访达菜单，与菜单卡片同宽同高，贴合在卡片上方，空间不够时贴到下方。按住 Option 右键跳过附加行。菜单栏图标可开关附加行、直接刷新或退出。避免同时运行会替换原生菜单的旧版本。

原生菜单由 Finder 生成和处理，附加行使用独立 NSPanel，不参与原生菜单键盘导航。仅观察鼠标按下事件与菜单窗口，菜单出现时短时轮询窗口位置，不模拟菜单命令。点击刷新只高亮桌面图标，不读取壁纸、不重启 Finder、不修改文件。

## 权限（macOS 27.3 起为按目标授权）

| 系统 | 授权位置 | 说明 |
|---|---|---|
| macOS 27.3 及以上 | 系统设置 → 隐私与安全性 → **系统与 App 保护覆盖** → 点按 `+` 添加 DesktopRefresh → 只勾选 **访达** → 控制方式设为「任何时候」 | 27.3 把原来的「辅助功能」拆分为「无障碍」与「系统与 App 保护覆盖」。普通 App 需在此授权才能读取 Finder 菜单、图标位置并让图标闪烁。修改授权后请退出并重新打开 DesktopRefresh |
| macOS 27.2 及以下 | 系统设置 → 隐私与安全性 → **辅助功能** → 勾选 DesktopRefresh | 使用 `AXIsProcessTrusted` 全局授权 |

未授权时：右键仍可显示「刷新」行（按窗口几何宽松判定），点击后菜单栏图标短暂变为刷新符号，屏幕顶部弹出提示条并轮询等待授权；桌面图标闪烁需要「控制访达」权限。

排查命令：

```bash
# 打印系统版本、全局/控制 Finder 权限、Finder AX 窗口访问结果与授权路径
/Applications/DesktopRefresh.app/Contents/MacOS/DesktopRefresh --diag

# 额外观察 8 秒内的菜单层窗口（期间请右键桌面空白处一次）
/Applications/DesktopRefresh.app/Contents/MacOS/DesktopRefresh --diag --diag-watch 8

# 直接触发一次图标闪烁（需要控制访达权限）
/Applications/DesktopRefresh.app/Contents/MacOS/DesktopRefresh --flash
```

运行追踪日志写入 `~/Library/Logs/DesktopRefresh-trace.log`，记录启动版本与权限状态、右键监听、菜单窗口原始/可视边界、附加行落位框、刷新与闪烁耗时，便于分享排查。

## 0.2.6 相对 0.2.2 的改动

### 适配 macOS 27.3 的权限与菜单识别

| 编号 | 变动 | 解决的问题 |
|---|---|---|
| C1 | 新增 `isSystemAppProtectionModel` | 区分 27.3+「系统与 App 保护覆盖」与旧版「辅助功能」模型 |
| C2 | 新增 `--diag`、`--diag-watch N`、`--flash` 与 `trace()` 日志 | 现场定位权限、菜单窗口、附加行位置与闪烁耗时 |
| C3 | 菜单栏新增「权限诊断…」 | 展示当前权限、Finder AX 可读性与正确授权路径 |
| C4 | `precision()` 不再跳转已失效的 `Privacy_Accessibility` 深链 | 27.3 下给出「系统与 App 保护覆盖 → 访达 → 任何时候」操作提示 |
| C5 | `menuTitles()` 优先遍历 Finder AX 菜单树，system-wide 命中测试降为兜底，接受 `owner == 0` | 27.3 受限授权下命中测试失败时仍能识别桌面菜单 |
| C6 | `isDesktopMenuTitles()` 中/英/繁关键词分类 | 替代固定菜单标题表，菜单项增减后不误判 |
| C7 | `verifyMenu()` 尺寸门限放宽至已授权 110–560×140–1000、未授权 110–460×140–900 | 27.3.1 实测菜单窗口 375×409，原 120–250×235–380 会漏判 |
| C8 | `menuWindowVisualInset = 75`，用 `raw.insetBy(dx:75, dy:75)` 得到可视卡片 | 27.3 菜单窗口外框带 75pt 透明阴影边距：窗口 375×409，实际卡片 225×259 |
| C9 | `refreshRowSize = 225×24`，横向对齐卡片左缘、纵向 0 间距贴卡片顶边（空间不足贴底边） | 附加行与菜单卡片同宽、与原生条目同高，视觉上连成同一菜单；旧版 163×32 且位置随尺寸判断漂移 |
| C10 | `RefreshRow.draw()` hover 高亮改为 `insetBy(dx:6, dy:2)`、圆角 7 | 匹配 24pt 行高 |
| C11 | `finderAXTrusted()` / `requestFinderAXAccess()` 使用按目标授权键 `AXTrustedCheckOptionTargetBundleIdentifier = ["com.apple.finder"]`（字符串字面量，兼容旧 SDK 构建） | 精确判断/申请「控制访达」权限，不再只看全局 `AXIsProcessTrusted()` |
| C12 | 图标闪烁：保持 160ms + 淡出 180ms，alpha 0.88，面板层级 `desktopIconWindow + 2` | 旧版 65ms 保持 + 85ms 淡出过短、层级 `+1` 易被同层窗口盖住，难以察觉 |
| C13 | 未授权点击刷新时显示 HUD 提示并轮询等待授权后再闪 | 旧版无权限时静默无反馈 |
| C14 | `--test` 增加菜单超屏、卡片换算、行尺寸贴合与标题分类断言 | 防止定位与识别回归 |
| C15 | 版本号 0.2.2 (3) → 0.2.6 (7) | `project.yml`、`Info.plist`、README |

### 行为对比（0.2.2 → 0.2.6）

| 场景 | 0.2.2 | 0.2.6 |
|---|---|---|
| macOS 27.3 已授权右键桌面 | 菜单识别失败，无附加行 | 正常显示「刷新」行 |
| 附加行与菜单的关系 | 163×32 悬浮，位置随尺寸判断漂移 | **225×24**，与菜单卡片同宽同高，0 间距贴合卡片顶边 |
| 菜单超出屏幕边缘（左缘 x=-37 / 右缘 1482>1470） | 整行被 `visibleFrame` 拒绝 | 按可视卡片对齐，正常显示 |
| 菜单尺寸识别 | 固定 120–250 × 235–380 | 已授权 110–560 × 140–1000；未授权 110–460 × 140–900 |
| 菜单标题识别 | system-wide 单点命中 + 固定标题 | Finder AX 树优先 + 中英繁关键词分类 |
| 点击刷新（已授权） | 图标高亮 65ms 淡出 85ms，层级 +1 | 图标高亮 160ms、淡出 180ms，alpha 0.88，层级 +2 |
| 点击刷新（未授权） | 静默无反应 | 菜单栏图标短暂变化 + HUD 提示 + 自动等待授权 |
| 排查手段 | 无 | `--diag`、`--diag-watch`、`--flash`、菜单栏「权限诊断…」、trace 日志 |

### 实测记录（macOS 27.3.1 / 26C91 / Apple Silicon）

| 项目 | 结果 |
|---|---|
| 编译 | `swiftc -O -target arm64-apple-macos13.0`、`x86_64-apple-macos13.0` 均通过，`lipo` 生成通用二进制 |
| 定位回归 | `--test` 输出 `PASS placement`、`PASS menu classification` |
| 菜单测量 | 截图逐像素测量：菜单卡片 225×259、原生条目行高 24pt、四边透明内边距 75pt |
| 右键实测 | trace：`menu candidate win=1216 raw=1121,387 375x409 visual=1196,462 225x259` → `row shown frame=1196,494 225x24`（行底边与卡片顶边重合） |
| 闪烁实测 | `refresh finderTrusted=true` → `flash panels=8 build=26ms level=-2147483601`，独立进程采样确认 8 个高亮面板上屏且位于 Finder 桌面窗口之上 |
| 权限保持 | 同标识与本地证书重新签名后覆盖安装，trace 显示 `finderTrusted=true globalTrusted=true`，无需重新授权 |
| 签名 | 本地 `AttachedRefresh Local Development` 证书；`codesign --verify --deep --strict` 通过 |

已知限制：

- 多屏定位仅用合成坐标测试；附加行不参与原生菜单键盘导航，Esc 关闭菜单时附加行随之隐藏。
- 桌面图标闪烁依赖 Finder AX 图标树，叠放组、无本地 URL 的项目可能被跳过；预览缩略图与系统图标形状不同时高亮轮廓可能略有差异。
- 本地测试包使用临时签名，未经 Apple 公证；更换签名身份或迁移到其他 Mac 后需重新授权。
- 未逐一执行菜单中所有系统命令，未验证 macOS 27.3 之前版本的实机行为。

## 0.2.2 原有说明（保留）

0.2.1 在 macOS 27 的菜单测试结果如下。普通与 Option 右键原生菜单 23 项标题及顺序一致，排序方式子菜单可展开，附加行点击触发一次闪烁，Esc 可关闭，抽测的桌面图标没有附加行。未逐一执行所有系统命令，未验证其他系统版本。附带的 Finder Sync 扩展用于访达 Desktop 文件夹，桌面附加行不依赖它。

按 Finder 桌面 AXImage 的位置和系统图标透明轮廓，绘制短暂的白色高亮后淡出。不读取壁纸、不覆盖整屏、不改变图标和文件名的真实状态。若权限不足或无法找到图标则不闪烁。测试程序在本机识别出两个 64 × 64 点的透明图标窗口。

## 本机开发签名

本地 scripts/build.sh 使用 scripts/sign-local.sh，从登录钥匙串查找唯一的 AttachedRefresh Local Development 签名身份，依次签名扩展和主应用。请保留该身份，不要将密钥上传到仓库。可单独执行 bash scripts/sign-local.sh /path/to/AttachedRefresh.app。签名后使用 codesign -dr - 检查应用标识和证书指纹。源码更新后仍需沿用相同标识与证书。若要迁移到别的 Mac，需要另行配置身份和权限。

GitHub Actions 仍使用临时签名，和这台 Mac 上的本地证书不同。此证书不提供 Developer ID 或公证。程序在缺少权限时，每次运行至多自动提示一次，可从菜单栏「图标闪烁权限…」手动打开授权页。
