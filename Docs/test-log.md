# 逐项实测记录

测试环境：macOS 27.3.1（26C91），Apple M4，电池供电、合盖打开。电池定时器 `displaysleep 2`、`sleep 1`；插电 `displaysleep 10`。测试 7b 涉及 pmset `disablesleep` 与一次性 sudoers 免密规则；其余测试不写 pmset、不调用 sudo。

观察方法：`Scripts/observe_caffeinate.sh` 每 15 秒采样一次 `HIDIdleTime`、`CGDisplayIsAsleep`、`CGSSessionScreenIsLocked`、`pmset -g assertions` 计数与休眠计数。`CGDisplayIsAsleep` 由 `Scripts/display_asleep.swift` 通过 CoreGraphics 查询。

环境说明：Claude 进程持续持有 `NoIdleSleepAssertion`，powerd 持有显示器亮着时的系统空闲断言；WeChat 播放媒体时还会持有 `NoDisplaySleepAssertion`。因此系统空闲休眠对照受环境断言干扰，显示器状态与断言持有者才是单项测试的主要判据。只在环境空闲（输入空闲增长、无第三方显示器断言）时采信显示器休眠结果。

## 测试 1：仅显示器断言（caffeinate -d）

命令：`caffeinate -d -t 240`，开始于 19:18:21，电池供电。采样日志 `/tmp/pk-test-d.log`。

关键采样：

- t=0s，idle=90s，显示器 awake，unlocked，`PreventUserIdleDisplaySleep=1`，持有者 `2684(caffeinate)`。
- t=30s，idle=120s（到达熄屏定时器），显示器仍 awake、unlocked。
- t=121s–197s，idle=211s–286s，显示器全程 awake、unlocked；`PreventUserIdleDisplaySleep=1`；Sleep Count 保持 1、Dark Wake 0、User Wake 1。
- t=212s 用户输入使 idle 归零，之后显示器仍 awake；t=240s 断言按超时释放，计数回到 0。

结论：**通过**。显示器断言单独即可阻止空闲熄屏，超过 2 分钟熄屏定时器后不锁屏、不增加休眠计数。断言释放后没有残留。注意 t=212s 的用户输入使后续样本不适合作为“无断言对照”，对照测试需另找空闲窗口。

## 测试 2：仅系统空闲断言（caffeinate -i）

命令：`caffeinate -i -t 180`，开始于 19:25:50，电池供电。采样日志 `/tmp/pk-test-i.log`。

关键采样：

- t=0–61s：idle 51–112s，显示器 awake、unlocked，`PreventUserIdleDisplaySleep=0`，`PreventUserIdleSystemSleep=1`。
- t=76s：idle=127s（超过 2 分钟熄屏定时器），显示器 awake、unlocked。
- t=91s：idle=142s，显示器 **asleep**、屏幕 **locked**，显示器断言计数仍为 0；系统断言计数为 1，持有者为 caffeinate。
- t=91–197s：显示器保持 asleep、屏幕保持 locked；Sleep Count 仍为 1、Dark Wake 0、User Wake 1，系统未空闲休眠。
- t=180s 后 caffeinate 退出，断言释放；显示器/锁屏状态不变，直到用户唤醒并解锁。

结论：**通过**。仅系统空闲断言只能保证系统不睡，不能阻止显示器熄灭，因而不能阻止锁屏；必须同时持有显示器断言。

## 测试 3：无断言对照

未能在完全无环境断言的情况下单独完成。原因：

- Claude 进程持续持有 `NoIdleSleepAssertion`，使“系统空闲休眠”对照无法独立观察。
- 使用 cua-driver 检查系统设置后，cua-driver 自身持有 `PreventUserIdleDisplaySleep`，使“显示器无断言熄灭”的对照同样无法独立观察。

可用的等效证据：测试 2 中显示器断言计数为 0 时，显示器在 idle=142s 时熄灭并锁屏；这与对照测试对显示器行为的预期一致。系统空闲休眠的对照只能由官方文档（`pmset`/`IOPMLib.h`）说明，未声称实测。如实记录为未独立验证，而非伪造通过。

## 测试 4：用户活跃/唤醒（caffeinate -u）

前置状态：测试 2 结束时显示器 asleep、屏幕 locked、idle=256s。

命令：`caffeinate -u -t 30`，开始于 19:29:15。采样日志 `/tmp/pk-test-u.log`。

关键采样：

- t=0s：idle=256s，显示器已变为 **awake**（`-u` 点亮了显示器），但屏幕仍是 **locked**；显示器断言计数 0、系统断言计数 1。
- t=16s：idle=0s、屏幕 unlocked；用户在此期间输入密码解锁。
- t=30–46s：显示器保持 awake、屏幕 unlocked；断言按超时释放，无残留。

结论：**通过**。用户活跃断言能点亮已熄灭的显示器，但不能绕过锁屏密码；解锁必须由用户完成。成品在激活时若显示器已熄灭，先调用 `DeclareUserActivity` 点亮它。

## 测试 5：屏保与锁屏交互

在“系统设置 > 锁屏”读到当前策略：

- 电池不活跃关闭显示器：2 分钟；电源适配器：10 分钟。
- 屏幕保护程序启动或显示器关闭后需要密码：5 分钟后。

在“系统设置 > 墙纸 > 屏幕保护程序…”读到并临时修改：

- 原始值：启动屏幕保护程序 20 分钟后；界面警告“显示器将在屏幕保护程序启动前进入睡眠状态”。
- 临时改为 1 分钟后，关闭设置页；此时 cua-driver 持有 `PreventUserIdleDisplaySleep`（与 `caffeinate -d`/MacKeeper 同一断言类型）。
- idle 达到 242 秒（远超 1 分钟屏保阈值）时：显示器 awake，`CGSSessionScreenIsLocked` 键不存在（未锁屏），无 `ScreenSaverEngine` 进程，屏幕截图显示正常应用窗口而非屏保。
- 随后把屏保恢复为 20 分钟并确认设置页显示“20分钟后”。

结论：**通过（在本机设置下）**。显示器断言阻止了熄屏；在显示器被保持时，屏保没有启动/触发锁屏，因此无需周期性 `DeclareUserActivity` 后备机制。测试期间另有 cua-driver 的同类断言，无法完全隔离单一 `caffeinate -d`，但断言类型完全相同；如实记录该干扰。

## 测试 6：插电系统断言（caffeinate -s）

未执行：本机测试期间未连接电源适配器（`pmset -g adapter` 始终为 “No adapter attached.”）。SDK 头文件已明确 `PreventSystemSleep` 自 10.9 起废弃且不受支持，成品不使用该断言，故不影响成品设计。如实记录为未实测。

## 测试 7：合盖

未做物理合盖实测（需要人工合盖，自动化环境未执行）。官方 SDK 头文件明确：即使持有 `PreventUserIdleDisplaySleep` / `PreventUserIdleSystemSleep`，系统仍可能因 lid close 休眠；`man pmset` 的 clamshell 语义亦要求插电与外接显示。成品只在界面提示“合盖仍会休眠”，不宣称阻止合盖。如实记录为未实测。

## 测试 7b：系统级 disablesleep 1 的效果

2026-12-30 实测 `pmset -a disablesleep 1`（管理员授权）：特权 `pmset -g` 显示 `SleepDisabled 1`。用户合盖约 15 秒后重新打开：

- 合盖期间采样心跳连续、无空档；Sleep Count 保持 48 不变，User Wake 保持 16。
- 合盖期间 `display=awake`、`lock=unlocked`，网络探测可达（GitHub API 返回 403 表示限流但连通；个别样本瞬时失败）。
- 重新打开后状态一致；随后恢复 `-a disablesleep 0`，`SleepDisabled` 为 0。

结论：系统级 `disablesleep 1` 能阻止合盖休眠，使后台进程、网络与显示器保持运行；比断言强，但属于持久系统设置，必须恢复 0。

应用内实现验证（Release v1.1 基线上重新实现，采用参考项目的 sudoers 免密方案）：

- 用户手动开启“合盖不休眠”并完成一次管理员授权：安装 `/etc/sudoers.d/mackeeper-clamshell`（权限 0440，仅允许当前 uid 执行 `/usr/bin/pmset -a disablesleep 1` 与 `-a disablesleep 0`）；`sudo -n /usr/bin/pmset -a disablesleep 1` 验证免密成功，`SleepDisabled 1`，恢复标记为 1。
- 停用 MacKeeper：约 2 秒内 `SleepDisabled 0`、恢复标记 0、断言释放，无需再次输入密码。
- 正常退出：进程退出后 `SleepDisabled 0`、恢复标记 0，无需再次输入密码。
- 实测 macOS 27 会在合盖打开时约 10 秒内自动清除 `SleepDisabled`（应用没有任何 off 调用）；激活期间管理器的每 0.5 秒检测循环在发现 0 时通过 `sudo -n` 重新应用，14 秒时仍保持 `SleepDisabled 1`；停用后循环停止。
- 再次启动（启动默认激活且偏好开启）：通过 `sudo -n` 免密启用，`SleepDisabled 1`、断言持有。
- 强制 `kill -9` 模拟崩溃：`SleepDisabled` 保持 1、恢复标记保留；关闭启动自动激活后重启，启动恢复流程通过 `sudo -n` 自动恢复 `SleepDisabled 0` 并清除标记；随后恢复偏好并启动，再次免密启用 `SleepDisabled 1`。
- 免密规则保留供后续使用，可用 `sudo rm -f /etc/sudoers.d/mackeeper-clamshell` 移除。

## 测试 8：强制休眠

未执行 Apple 菜单“睡眠”或低电量耗尽测试，以免中断会话或耗尽电池。官方头文件明确断言无法阻止 Apple 菜单、低电量或其他强制休眠；成品不承诺覆盖，电池守卫在 15% 提前自动停用以避免低电量强制休眠。如实记录为未实测。

## 阶段 2：原生断言与探针验证

- `MacKeeperProbe --hold both` 在 pid 4401 下创建两项断言；`pmset -g assertions` 显示：
  - `pid 4401(MacKeeperProbe): PreventUserIdleSystemSleep named: "MacKeeper: prevent idle system sleep"`
  - `pid 4401(MacKeeperProbe): PreventUserIdleDisplaySleep named: "MacKeeper: keep display awake"`
- `kill -9 4401` 后两项 MacKeeper 断言立即消失，确认崩溃时由系统回收。
- `MacKeeperProbe --wake --seconds 5` 创建 `UserIsActive named: "MacKeeper: wake display"`（id=35288）；正常释放后消失。
- `MacKeeperProbe --snapshot` 在显示器休眠/锁屏时正确报告 `displayAsleep: yes`、`screenLocked: yes`、idle、电量与两组 pmset 值，并与 `pmset`/`ioreg` 对照一致。
- 自测程序 `MacKeeperSelfTest`：47 项检查全部通过（解析、锁屏/合盖解析、电池守卫边界与阈值钳制）。

## 阶段 3：统一控制器与调试界面

- Debug `.app` 的 AppKit 诊断窗口自动打开；cua-driver 读取 AX 树确认展示：工具状态/断言 ID、电源与电量、显示器/空闲/合盖/锁屏、当前生效与电池/插电两组 pmset 值、系统断言计数与持有者、休眠计数、日志、原始命令输出。
- 点击诊断窗口“保持清醒”：状态变为“保持清醒中”，出现两项断言 ID=35259/35260；外部 `pmset -g assertions` 确认由 `pid 4797(MacKeeperApp)` 持有两项 MacKeeper 断言。
- 点击“模拟电量跨阈值（调试）”：阈值设为当前 91%，状态变为“电量过低，已自动关闭”，两项断言立即消失；日志记录模拟与自动停用两条。之后定时刷新恢复系统断言列表（不再含 MacKeeper）。
- 电池守卫的 AC、充电、阈值、未知电量边界由 47 项自测覆盖；真实电量耗尽未等待测试。

## 阶段 4：发布版

- `Scripts/build_app.sh release` 生成 `dist/MacKeeper.app`（LSUIElement=true，ad-hoc 签名）。字节搜索确认发布二进制不含“调试摘要/打开诊断窗口/模拟电量跨阈值/原始输出：pmset/MacKeeper 诊断”等调试界面字符串；Debug 二进制含这些字符串。
- 启动 Release 进程 pid 6052，无窗口、无 Dock 图标、激活前无 MacKeeper 断言。
- 限制：cua-driver 在本会话没有前台输入权限，无法点击菜单栏气泡完成发布版的自动点击测试；发布版界面仅保留状态、电量、一个主按钮、合盖提示与退出链接，交互逻辑与已实测的控制器相同。菜单栏点击需用户手动确认。

## 优化复测：原生 SleepDisabled 读取与代码精简（2026-12-30）

优化前（Release pid 744，合盖模式激活，`SleepDisabled 1`，阈值 10%）：

- 20 秒累计 CPU 时间增加 0.24 秒，约等于单核 1.2%；此前进程生命周期平均约 1.1%，`ps` 瞬时采样 0.4%–1.0%。
- `ps` RSS 约 68,000 KB；`footprint` 实际物理 footprint 17 MB（峰值 17.4 MB），`vmmap` 可写脏页约 12.4 MB。RSS 包含共享框架与 dyld 共享缓存映射，不代表全部是私有内存。
- 单次只读 `pmset -g` 约 5.2 ms，瞬时峰值内存约 2.4 MiB；0.5 秒循环每秒启动约 2 个短命进程。

优化内容：

- 0.5 秒定时器改用原生 `IORegistryEntryCreateCFProperty` 读取 `IOPMrootDomain` 的 `SleepDisabled`（带 100 ms leeway），原生不可用时回退只读 `pmset -g`。
- `Shell.run` 与 `SystemProbe.runCommand` 合并为 Core 的 `CommandRunner.run`；抽取 `SudoersSupport.currentSleepDisabled()`；移除未使用的 `powerLine`，`statusDetail` 仅保留在 Debug；缓存解析正则与调试日期格式器；合并重复橙色常量。
- 面板刷新定时器仅在面板可见时运行，激活期间复用控制器每 2 秒的电池监控；GitHub star 改为首次打开面板时懒加载并缓存。
- 电量低于设定阈值时菜单栏闪电图标与激活状态胶囊显示半透明浅红色警示（电量不足状态同为红色），模式文字不变。

优化后（Release pid 6685，合盖模式激活，`SleepDisabled 1`，阈值 10%，电量 16%）：

- 20 秒累计 CPU 时间增加 0.11 秒，约等于单核 **0.55%**；相比优化前约 1.2% 降低一半以上。
- `ps` RSS 约 70,224 KB；`footprint` 实际物理 footprint 17.1 MB（峰值 17.2 MB），稳定且无泄漏迹象。RSS 的小幅差异来自共享映射记账，私有 footprint 基本不变。
- 原生 IORegistry 读取实测：`SleepDisabled 1` 时属性为 `"SleepDisabled" = Yes`，`SleepDisabled 0` 时为 `"SleepDisabled" = No`，与 `pmset -g` 一致；优化后定时器不再启动 `pmset -g` 子进程，仅在检测到标志被系统清除时执行一次免密 `sudo -n pmset -a disablesleep 1`。
- Debug 预览验证：启动时原生读取发现遗留的 `SleepDisabled 1` 并恢复为 0、恢复标记归零；开启合盖不休眠并激活后设置 1，超过 12 秒仍保持 1；停用后约 2 秒恢复 0、标记归零。普通激活绿色、合盖激活橙色保持不变；阈值设为 30% 高于当前电量时，菜单栏图标显示半透明浅红色 `bolt.slash`，点击激活被拒绝后胶囊显示红色圆点与“电量不足”。
- `MacKeeperSelfTest` 47 项全部通过；Release 重新构建后保持合盖模式激活、`SleepDisabled 1`、两项断言持有。
