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

## 界面

- 发布版：菜单栏闪电图标普通激活时为绿色、勾选“合盖不休眠”并激活时为橙色、未激活时为灰色，状态文字对应显示“普通模式”“合盖模式”“未激活”；当电池电量低于设定阈值时，菜单栏闪电图标显示半透明浅红色警示，激活时状态胶囊也同步使用该红色（电量不足状态同样显示红色），模式文字保持不变。气泡是柔和半透明磨砂玻璃面板（24pt 大圆角、轻微阴影、白底浅色配色），整体分为上下两栏：上栏左侧是可点击的状态胶囊（“未激活/普通模式/合盖模式”，点击切换），右侧依次是电池图标+电量百分比，以及紧凑排列的设置、复制诊断信息、关机三个图标按钮；下栏集中展示“设备、系统、电源、状态”四项信息，其中“电源”只显示供电来源与当前电量阈值（如“电池供电 · 电量阈值15%”，不再显示“充电中/放电中”文案），四项字段内容字号为 12pt；“状态”显示激活模式与时长（如“普通模式 · 0:12”“合盖模式 · 0:12”或“未激活”），同一行右侧放置 GitHub 图标入口与 star 数，不另起一行，也不显示项目名称文字。充电与放电状态仍由电池图标区分（充电时为带闪电的绿色描边，放电时为液位填充描边）。面板宽度 300，字体为系统默认层级：字段标签 12pt、字段内容 12pt，SF Pro 字体，无解释性文案。面板打开时由主线程定时器每秒刷新激活计时；激活期间复用控制器每 2 秒的电池监控读取，面板关闭后停止刷新，插拔电源后电池图标与供电文案会自动更新。
- 调试版（`swift build` 默认 Debug）：仅供本地开发调试使用，额外提供“诊断”窗口，实时展示电源、显示器/空闲/合盖/锁屏状态、电池与插电两组 pmset 定时器、系统断言计数与持有者、休眠计数、原始命令输出和操作日志。Debug 版本不作为发布物发送，GitHub 仓库只包含 Release 源码与发布用构建脚本，不提交或发布 Debug 构建产物。

## 设置

点击设置图标（`gearshape`）后，设置内容作为内嵌抽屉从齿轮图标所在的顶栏位置向下展开，不打开独立窗口；点击齿轮再次收起，或点击抽屉之外的任意面板区域（顶栏状态胶囊与电池之间的空白区、电池区、下栏信息、复制/状态/ GitHub 入口等）也会自动收起抽屉；点击面板外的桌面或其他应用时，面板失焦/应用失活也会立即收起抽屉。抽屉与主面板共用同一套磨砂玻璃白底、大圆角、SF Pro 字体与配色，展开时齿轮变为蓝色激活态；抽屉内文字沿用面板的 12pt 字号。滑块与开关改为自绘的紧凑控件：细圆角轨道、无刻度虚线、14pt 圆形滑块；开关为 34×18pt 小胶囊。抽屉包含四项：

- **电池下限阈值**：1%–99% 自绘紧凑滑块，默认 15%；可拖动或点击轨道调整，立即生效并持久化到 UserDefaults，同时显示在面板“电源”字段中；若当前已激活且电量已不高于新阈值，会立即执行电池检查并自动停用。当电池电量低于设定阈值时，菜单栏闪电图标与激活状态胶囊显示半透明浅红色警示。
- **开机自启动**：通过 `SMAppService.mainApp` 注册/注销登录项；若系统需要用户批准，抽屉会显示提示。
- **启动时激活**：开启后，App 每次启动会自动激活；关闭则启动时为非激活状态。该配置持久化到 UserDefaults。
- **合盖不休眠**：独立于两项空闲断言的系统级选项。首次开启时请求一次管理员授权，安装 `/etc/sudoers.d/mackeeper-clamshell` 免密规则（`chmod 0440`、`visudo` 校验，仅允许当前 uid 执行 `/usr/bin/pmset -a disablesleep 1` 与 `-a disablesleep 0`）；之后每次启用/恢复都通过 `sudo -n` 自动完成，不再询问密码。未激活时勾选本选项不显示额外说明行，选项右侧的小问号图标悬停可查看作用说明；激活时设置 `SleepDisabled 1`，停用、自动停用、正常退出或崩溃后下次启动恢复 `SleepDisabled 0`（正常退出同步恢复，崩溃由持久恢复标记在下次启动恢复）。实测 macOS 27 会在合盖打开时约 10 秒内自动清除该标志；激活期间每 0.5 秒（带 100 ms leeway）优先通过原生 IOKit/IORegistry 读取 `IOPMrootDomain` 的 `SleepDisabled` 属性，原生读取不可用时回退只读 `pmset -g`；发现被清除时通过免密规则重新应用，停用后立即停止该循环。免密规则可用 `sudo rm -f /etc/sudoers.d/mackeeper-clamshell` 手动移除。

## 电源诊断 JSON

关机图标左侧的复制图标按钮（`doc.on.clipboard`）可一键采集当前电源相关参数，生成精简的格式化 JSON 写入剪贴板；点击后图标短暂变为绿色对勾表示已复制。为降低开销，采集只做原生 IOPS/CoreGraphics 读取和两次只读 `pmset` 查询（`-g custom` 与 `-g`），不再读取 ioreg、完整断言列表与休眠统计；输出约 1.2–1.5 KB。`schema_version` 为 3。

JSON 包含：

- `schema_version`（3）、`app`、`app_version`、`generated_at`
- `device` 与 `system`（macOS 版本、Build、芯片）
- `tool`：激活状态、阈值、当前持有的断言类型与名称
- `power`：电源来源、电量、是否充电、AC/电池标志、预计耗尽/充满时间、电池存在
- `pmset`：电池模式与插电模式的精简参数（`sleep`、`displaysleep`、`disksleep`、`powernap`、`standby`、`hibernatemode`、`lowpowermode`、`womp`、`ttyskeepawake`），以及 **`sleep_disabled`**：从只读 `pmset -g` 的 `SleepDisabled` 解析得到的系统级 `disablesleep` 当前生效值（true/false）
- `display`：显示器是否休眠、空闲秒数（保留一位小数）
- `pmset_error`：仅当只读 pmset 命令失败时出现

JSON 不包含适配器序列号、主机名或用户名，便于用户粘贴到问题反馈中排查电源/休眠相关问题。

## GitHub 入口

GitHub 入口位于“状态”行的右侧，只显示 GitHub 图标入口与 star 数，不另起一行，也不显示项目名称文字。点击 GitHub 图标会在浏览器打开 `yx900210/mackeeper` 仓库；star 数在首次打开面板时通过公开 GitHub API 懒加载并缓存，读取失败时显示 `—`。

## 电池策略

- 插电或充电：不限。
- 电池供电且放电：电量降到阈值（默认 15%）自动关闭并提示插电；电量不高于阈值时拒绝激活。

## 边界

- 默认仅使用断言时，合盖仍会让 Mac 休眠；断言无法阻止。保持合盖运行需要外接显示器、电源和输入设备的 clamshell 模式，或在设置抽屉中单独启用“合盖不休眠”（系统级 `disablesleep`，首次需要管理员授权并在停用/退出/崩溃后自动恢复 0）。
- Apple 菜单强制休眠、电量极低或系统强制休眠也不会被断言覆盖。
- 屏幕已经锁定后，工具不能绕过密码解锁。
- 锁屏密码策略与屏保由“系统设置 > 锁屏”管理，工具不修改；屏保若会在熄屏前触发锁屏，需按测试结论设置屏保时间或使用后备机制。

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
