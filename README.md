<p align="center">
  <img src="Docs/assets/AppIcon.png" width="128" alt="MacKeeper 应用图标">
</p>

# MacKeeper

macOS 菜单栏小工具：在 AI 任务运行期间保持显示器常亮、系统清醒，避免空闲熄屏触发锁屏而打断任务。

GitHub 仓库：[yx900210/mackeeper](https://github.com/yx900210/mackeeper)

## 为什么需要 MacKeeper

1. **应用自带防休眠，但不防锁屏。** Claude Code 等应用会持有防空闲休眠断言，让系统保持清醒，却不会阻止显示器空闲熄灭；显示器熄灭后 macOS 会触发锁屏，而锁屏后 cua 等依赖屏幕画面的工具无法正常工作，长任务可能因此中断。

2. **按设备选择合适的模式。**
   - **普通模式**（绿色图标）：适合 Mac mini、Mac Studio 等不涉及合盖锁屏的设备。它只在进程内持有 IOKit 电源断言，保持显示器不因空闲熄灭、系统不因空闲休眠；停用、退出或崩溃后断言自动释放，不改写任何系统设置，无需管理员权限。
   - **合盖模式**（橙色图标，对应设置中的“合盖不休眠”）：适合 MacBook 等必要时需要合盖继续运行的设备。它通过系统级 `pmset disablesleep` 阻止合盖休眠，但需要注意风险：首次开启需要一次管理员授权安装受限免密 sudoers 规则；激活期间会临时修改系统级休眠开关，异常退出后由恢复标记在下次启动自动恢复为 0，也可手动执行 `sudo pmset -a disablesleep 0`。请仅在确实需要合盖运行时启用。

MacKeeper 用最小、可逆的方式补上“防锁屏”这一层：激活时若显示器已熄灭，会先点亮它，再保持显示器常亮与系统清醒；电池供电降到阈值时自动停用，避免耗尽电量；不会绕过已锁屏的密码，也不修改锁屏与屏保安全策略。

## 它做什么

激活时，MacKeeper 在自身进程内持有两项 IOKit 电源断言：

- `PreventUserIdleDisplaySleep`：显示器不因空闲熄灭；按 Apple SDK 文档，显示器被保持时系统也不能进入空闲休眠。
- `PreventUserIdleSystemSleep`：显式声明系统不应因空闲休眠。

如果激活时显示器已经熄灭，会先调用 `IOPMAssertionDeclareUserActivity` 点亮它。断言是临时的：停用、退出或进程崩溃后由系统自动回收，不改写任何 pmset 配置或锁屏偏好，也不需要管理员密码。

## 自动构建 DMG

GitHub Actions 工作流 `.github/workflows/release.yml` 只在 `workflow_dispatch` 或推送 `v*` 标签时运行：

- 使用 `macos-15` Runner，运行 `MacKeeperSelfTest` 并执行 `Scripts/build_app.sh release`；
- 用 `hdiutil` 把 `MacKeeper.app` 与 `/Applications` 软链接打包为 `MacKeeper.dmg`；
- 上传为 Actions artifact；标签触发时自动附加到对应的 GitHub Release；
- 只构建和发布 Release 版，不构建或发送 Debug 版。

当前 App 为 ad-hoc 签名，下载后可能被 Gatekeeper 拦截；正式分发需要 Developer ID 签名与 notarization。

## 构建与运行

```bash
swift run MacKeeperSelfTest
swift run MacKeeperProbe --snapshot
Scripts/build_app.sh release
open dist/MacKeeper.app
# Debug 版仅供本地调试，不发布：
# Scripts/build_app.sh debug
```

应用图标位于 `Resources/AppIcon.icns`，展示预览为 `Docs/assets/AppIcon.png`；可运行 `Scripts/generate_app_icon.swift` 生成 iconset，再用 `iconutil` 编译为 `.icns`。

退出 App 即释放断言，没有系统残留；卸载只需删除 `dist/MacKeeper.app`。

## 许可证

本项目采用 **GNU General Public License v3.0（GPL-3.0）** 开源，许可证全文见仓库根目录的 [LICENSE](LICENSE)，官方文本来源：[GNU GPL-3.0](https://www.gnu.org/licenses/gpl-3.0.html)。

在 GPL-3.0 条款下，你可以自由使用、修改和分发本项目源码及衍生作品；分发衍生作品时需遵守 GPL-3.0 的相应条款并保留版权与许可声明。
