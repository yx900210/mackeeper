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

- 发布版：菜单栏闪电图标激活时为绿色、未激活时为灰色；气泡是柔和半透明磨砂玻璃面板（24pt 大圆角、轻微阴影、白底浅色配色），整体分为上下两栏：上栏左侧是可点击的状态胶囊（“未激活/已激活”，点击切换），右侧依次是电池图标+电量百分比，以及紧凑排列的设置、复制诊断信息、关机三个图标按钮；下栏集中展示“设备、系统、电源、状态”四项信息，其中“电源”同时显示供电状态与当前电量阈值（如“电池供电 · 放电中 · 电量阈值15%”），“状态”显示激活状态与时长（如“已激活 · 0:12”），同一行右侧放置 GitHub 图标入口与 star 数，不另起一行，也不显示项目名称文字。充电时电池图标为带闪电的绿色描边，放电时为液位填充描边。面板宽度 300，字体为系统默认层级：内容 13pt、字段标签 12pt，SF Pro 字体，无解释性文案。面板使用主线程常驻定时器每秒读取原生电源状态并刷新激活计时，插拔电源后电池图标与供电文案会自动更新。
- 调试版（`swift build` 默认 Debug）：仅供本地开发调试使用，额外提供“诊断”窗口，实时展示电源、显示器/空闲/合盖/锁屏状态、电池与插电两组 pmset 定时器、系统断言计数与持有者、休眠计数、原始命令输出和操作日志。Debug 版本不作为发布物发送，GitHub 仓库只包含 Release 源码与发布用构建脚本，不提交或发布 Debug 构建产物。

## 设置

点击设置图标（`gearshape`）后，设置内容作为内嵌抽屉从齿轮图标所在的顶栏位置向下展开，不打开独立窗口；点击齿轮再次收起，或点击抽屉之外的任意面板区域（顶栏、电池区、下栏信息、复制/状态/ GitHub 入口等）也会自动收起抽屉。抽屉与主面板共用同一套磨砂玻璃白底、大圆角、SF Pro 字体与配色，展开时齿轮变为蓝色激活态；滑块与开关使用 `.small` 控件尺寸，字段标签沿用面板的 12pt 灰阶字号，值沿用 13pt 字号。抽屉包含三项：

- **电池下限阈值**：1%–99% 紧凑滑块，默认 15%；调整后立即生效并持久化到 UserDefaults，同时显示在面板“电源”字段中；若当前已激活且电量已不高于新阈值，会立即执行电池检查并自动停用。
- **开机自启**：通过 `SMAppService.mainApp` 注册/注销登录项；若系统需要用户批准，抽屉会显示提示。
- **启动时默认激活**：开启后，App 每次启动会自动激活；关闭则启动时为非激活状态。该配置持久化到 UserDefaults。

## 电源诊断 JSON

关机图标左侧的复制图标按钮（`doc.on.clipboard`）可一键采集当前电源相关参数，生成精简的格式化 JSON 写入剪贴板；点击后图标短暂变为绿色对勾表示已复制。为降低开销，采集只做原生 IOPS/CoreGraphics 读取和一次只读 `pmset -g custom`，不再读取 ioreg、完整断言列表与休眠统计；输出约 1.2–1.5 KB。

JSON 包含：

- `schema_version`（2）、`app`、`app_version`、`generated_at`
- `device` 与 `system`（macOS 版本、Build、芯片）
- `tool`：激活状态、阈值、当前持有的断言类型与名称
- `power`：电源来源、电量、是否充电、AC/电池标志、预计耗尽/充满时间、电池存在
- `pmset`：电池模式与插电模式的精简参数（`sleep`、`displaysleep`、`disksleep`、`powernap`、`standby`、`hibernatemode`、`lowpowermode`、`womp`、`ttyskeepawake`）
- `display`：显示器是否休眠、空闲秒数（保留一位小数）
- `pmset_error`：仅当只读 pmset 命令失败时出现

JSON 不包含适配器序列号、主机名或用户名，便于用户粘贴到问题反馈中排查电源/休眠相关问题。

## GitHub 入口

GitHub 入口位于“状态”行的右侧，只显示 GitHub 图标入口与 star 数，不另起一行，也不显示项目名称文字。点击 GitHub 图标会在浏览器打开 `yx900210/mackeeper` 仓库；star 数通过公开 GitHub API 在启动时读取一次，读取失败时显示 `—`。

## 电池策略

- 插电或充电：不限。
- 电池供电且放电：电量降到阈值（默认 15%）自动关闭并提示插电；电量不高于阈值时拒绝激活。

## 边界

- 合盖仍会让 Mac 休眠；断言无法阻止。保持合盖运行需要外接显示器、电源和输入设备的 clamshell 模式。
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
