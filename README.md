# MacKeeper

macOS 菜单栏小工具：一键让 Mac 在 AI 任务运行期间保持清醒，避免因空闲熄屏或空闲休眠而中断任务。

GitHub 仓库：[yx900210/mackeeper](https://github.com/yx900210/mackeeper)

## 项目意义

MacKeeper 要解决的是一个很具体的问题：在 MacBook Air M4 上长时间运行 AI 任务时，操作者通常不会持续使用键盘和鼠标，macOS 的电池模式默认在空闲 2 分钟后熄灭显示器并触发锁屏，随后系统空闲休眠，正在执行的 AI 会话、自动化操作和交互界面就被打断。

Claude Code 等工具自身虽然提供“工作时保持系统清醒”的断言，但它只阻止系统空闲休眠，不阻止显示器熄灭，也不阻止锁屏；实测中系统仍然醒着，屏幕却会在 2 分钟后熄灭并锁住。另一方面，直接修改 `pmset` 休眠/熄屏定时器需要管理员权限、会持久改变电源配置、耗电且可能影响电池健康，崩溃后也可能留下难以发现的系统改动。

MacKeeper 的意义在于用最小、可逆、无需管理员权限的方式补上缺失的这一层：

- 激活期间在自身进程内持有两项 IOKit 电源断言：阻止显示器因空闲熄灭，并显式声明系统不应空闲休眠；显示器被保持时系统也不能进入空闲休眠。
- 断言只随进程存活，停用、退出或崩溃即由系统回收，不改写 pmset 配置、不修改锁屏与屏保安全策略、不要求 sudo，也没有持久副作用。
- 电池供电降到阈值时自动停用，避免为了保持清醒耗尽电池；激活时若显示器已熄灭，会调用 `DeclareUserActivity` 点亮它，但不会绕过锁屏密码。
- 它不替代系统安全机制，也不承诺阻止合盖、Apple 菜单强制休眠或低电量强制休眠；它解决的是“空闲熄屏/空闲休眠导致 AI 任务中断”这一核心痛点。

设计目标是让用户一键激活后可以离开电脑，屏幕持续亮着、系统不因空闲休眠，从而让 AI 任务与自动化流程稳定运行；同时保持界面简洁、系统配置零残留。

## 它做什么

激活时，MacKeeper 在自身进程内持有两项 IOKit 电源断言：

- `PreventUserIdleDisplaySleep`：显示器不因空闲熄灭；按 Apple SDK 文档，显示器被保持时系统也不能进入空闲休眠。
- `PreventUserIdleSystemSleep`：显式声明系统不应因空闲休眠。

如果激活时显示器已经熄灭，会先调用 `IOPMAssertionDeclareUserActivity` 点亮它。断言是临时的：停用、退出或进程崩溃后由系统自动回收，不改写任何 pmset 配置或锁屏偏好，也不需要管理员密码。

## 界面

- 发布版：菜单栏闪电图标普通激活时为绿色、勾选“合盖不休眠”并激活时为橙色、未激活时为灰色，状态文字对应显示“普通模式”“合盖模式”“未激活”；气泡是柔和半透明磨砂玻璃面板（24pt 大圆角、轻微阴影、白底浅色配色），整体分为上下两栏：上栏左侧是可点击的状态胶囊（“未激活/普通模式/合盖模式”，点击切换），右侧依次是电池图标+电量百分比，以及紧凑排列的设置、复制诊断信息、关机三个图标按钮；下栏集中展示“设备、系统、电源、状态”四项信息，其中“电源”只显示供电来源与当前电量阈值（如“电池供电 · 电量阈值15%”，不再显示“充电中/放电中”文案），四项字段内容字号为 12pt；“状态”显示激活模式与时长（如“普通模式 · 0:12”“合盖模式 · 0:12”或“未激活”），同一行右侧放置 GitHub 图标入口与 star 数，不另起一行，也不显示项目名称文字。充电与放电状态仍由电池图标区分（充电时为带闪电的绿色描边，放电时为液位填充描边）。面板宽度 300，字体为系统默认层级：字段标签 12pt、字段内容 12pt，SF Pro 字体，无解释性文案。面板使用主线程常驻定时器每秒读取原生电源状态并刷新激活计时，插拔电源后电池图标与供电文案会自动更新。
- 调试版（`swift build` 默认 Debug）：仅供本地开发调试使用，额外提供“诊断”窗口，实时展示电源、显示器/空闲/合盖/锁屏状态、电池与插电两组 pmset 定时器、系统断言计数与持有者、休眠计数、原始命令输出和操作日志。Debug 版本不作为发布物发送，GitHub 仓库只包含 Release 源码与发布用构建脚本，不提交或发布 Debug 构建产物。

## 设置

点击设置图标（`gearshape`）后，设置内容作为内嵌抽屉从齿轮图标所在的顶栏位置向下展开，不打开独立窗口；点击齿轮再次收起，或点击抽屉之外的任意面板区域（顶栏状态胶囊与电池之间的空白区、电池区、下栏信息、复制/状态/ GitHub 入口等）也会自动收起抽屉；点击面板外的桌面或其他应用时，面板失焦/应用失活也会立即收起抽屉。抽屉与主面板共用同一套磨砂玻璃白底、大圆角、SF Pro 字体与配色，展开时齿轮变为蓝色激活态；抽屉内文字沿用面板的 12pt 字号。滑块与开关改为自绘的紧凑控件：细圆角轨道、无刻度虚线、14pt 圆形滑块；开关为 34×18pt 小胶囊。抽屉包含四项：

- **电池下限阈值**：1%–99% 自绘紧凑滑块，默认 15%；可拖动或点击轨道调整，立即生效并持久化到 UserDefaults，同时显示在面板“电源”字段中；若当前已激活且电量已不高于新阈值，会立即执行电池检查并自动停用。
- **开机自启动**：通过 `SMAppService.mainApp` 注册/注销登录项；若系统需要用户批准，抽屉会显示提示。
- **启动时激活**：开启后，App 每次启动会自动激活；关闭则启动时为非激活状态。该配置持久化到 UserDefaults。
- **合盖不休眠**：独立于两项空闲断言的系统级选项。首次开启时请求一次管理员授权，安装 `/etc/sudoers.d/mackeeper-clamshell` 免密规则（`chmod 0440`、`visudo` 校验，仅允许当前 uid 执行 `/usr/bin/pmset -a disablesleep 1` 与 `-a disablesleep 0`）；之后每次启用/恢复都通过 `sudo -n` 自动完成，不再询问密码。未激活时勾选本选项不显示额外说明行，选项右侧的小问号图标悬停可查看作用说明；激活时设置 `SleepDisabled 1`，停用、自动停用、正常退出或崩溃后下次启动恢复 `SleepDisabled 0`（正常退出同步恢复，崩溃由持久恢复标记在下次启动恢复）。实测 macOS 27 会在合盖打开时约 10 秒内自动清除该标志；激活期间每 0.5 秒只读检测 `SleepDisabled`，发现被清除时通过免密规则重新应用，停用后立即停止该循环。免密规则可用 `sudo rm -f /etc/sudoers.d/mackeeper-clamshell` 手动移除。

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

GitHub 入口位于“状态”行的右侧，只显示 GitHub 图标入口与 star 数，不另起一行，也不显示项目名称文字。点击 GitHub 图标会在浏览器打开 `yx900210/mackeeper` 仓库；star 数通过公开 GitHub API 在启动时读取一次，读取失败时显示 `—`。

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

退出 App 即释放断言，没有系统残留；卸载只需删除 `dist/MacKeeper.app`。

## 许可证

本项目采用 **GNU General Public License v3.0（GPL-3.0）** 开源，许可证全文见仓库根目录的 [LICENSE](LICENSE)，官方文本来源：[GNU GPL-3.0](https://www.gnu.org/licenses/gpl-3.0.html)。

在 GPL-3.0 条款下，你可以自由使用、修改和分发本项目源码及衍生作品；分发衍生作品时需遵守 GPL-3.0 的相应条款并保留版权与许可声明。
