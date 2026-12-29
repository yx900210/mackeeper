# 官方文档摘录

采集日期：2026-12-29。系统：macOS 27.3.1（Build 26C91）。本机 Command Line Tools SDK 为 26.5。

## 1. 本机 `man pmset(1)`

原文要点：

- “Note that processes may dynamically override these power management settings by using I/O Kit power assertions. Whenever processes override any system power settings, pmset will list those processes and their power assertions in -g and -g assertions. See caffeinate(8).”
- “pmset must be run as root in order to modify any settings.”
- “Use a minutes argument of 0 to set the idle time to never for sleep disksleep and displaysleep”
- `sleep` / `displaysleep` / `disksleep`：空闲休眠/熄屏/磁盘休眠定时器，单位为分钟。
- `powernap`、`standby`、`hibernatemode`、`lowpowermode`、`ttyskeepawake` 等是持久电源设置。
- `-g` 显示当前生效设置；`-g custom` 显示电池与插电两组自定义设置；`-g assertions` 显示系统断言及持有进程；`-g stats` 显示休眠计数。
- “All changes made through pmset are saved in a persistent preferences file ... pmset modifies the same file that System Settings modifies.”

## 2. 本机 `man caffeinate(8)`

原文要点：

- “caffeinate creates assertions to alter system sleep behavior.”
- `-d`：“Create an assertion to prevent the display from sleeping.”
- `-i`：“Create an assertion to prevent the system from idle sleeping.”
- `-m`：“Create an assertion to prevent the disk from idle sleeping.”
- `-s`：“Create an assertion to prevent the system from sleeping. This assertion is valid only when system is running on AC power.”
- `-u`：“Create an assertion to declare that user is active. If the display is off, this option turns the display on and prevents the display from going into idle sleep. If a timeout is not specified with '-t' option, then this assertion is taken with a default of 5 second timeout.”
- `-t`：断言有效秒数；`-w`：等待指定 pid 退出后释放断言。

## 3. SDK 头文件 `IOKit/pwr_mgt/IOPMLib.h`

路径：`/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk/System/Library/Frameworks/IOKit.framework/Headers/pwr_mgt/IOPMLib.h`

### `kIOPMAssertPreventUserIdleSystemSleep`

- “Prevents the system from sleeping automatically due to a lack of user activity.”
- “The display may dim and idle sleep while ... is enabled, but the system may not idle sleep. The system may still sleep for lid close, Apple menu, low battery, or other sleep reasons.”
- “This assertion has no effect if the system is in Dark Wake.”

### `kIOPMAssertPreventUserIdleDisplaySleep`

- “Prevents the display from dimming automatically.”
- “will prevent the display from turning off due to a period of idle user activity. Note that the display may still sleep for other reasons, like a user closing a portable's lid or the machine sleeping.”
- “If the display is already off, this assertion does not light up the display. If display needs to be turned on, then consider calling function IOPMAssertionDeclareUserActivity.”
- “While the display is prevented from dimming, the system cannot go into idle sleep.”
- “This assertion has no effect if the system is in Dark Wake.”

### `kIOPMAssertionTypePreventSystemSleep`

- “Deprecated in 10.9. This assertion is not supported in any OS X releases.”
- “This assertion is deprecated. Do not use it.”

### `IOPMAssertionDeclareUserActivity`

- “Declares that the user is active on the system.”
- “This causes the display to power on and postpone display sleep, up to the user's display sleep Energy Saver settings.”
- “If you need to hold the display awake for a longer period ... consider taking assertion kIOPMAssertPreventUserIdleDisplaySleep.”
- “No special privileges are necessary to make this call - any process may call this API.”

### 断言 API

- `IOPMAssertionCreateWithName(type, level, name, &id)` 创建有名称的断言。
- `IOPMAssertionRelease(id)` 释放断言。
- `IOPMAssertionID` 为 `uint32_t`，`kIOPMNullAssertionID = 0`。

## 4. SDK 头文件 `IOKit/ps/IOPowerSources.h`

- `IOPSCopyPowerSourcesInfo()`、`IOPSGetPowerSourceDescription()`、`IOPSGetTimeRemainingEstimate()` 提供结构化的电源来源、电量、充电与剩余时间查询。

## 5. Apple Support 页面

链接：

- [Change Sleep and Wake Settings on Mac](https://support.apple.com/guide/mac-help/change-sleep-and-wake-settings-mchlp1134/mac)
- [Change Lock Screen Settings on Mac](https://support.apple.com/guide/mac-help/change-lock-screen-settings-mchlp1135/mac)

抓取情况：2026-12-29 多次请求均被重定向到 `https://support.apple.com/guide/mac-help/welcome/mac`（或返回 429/404），未能取得正文。页面标题与设置项名称来自 Apple Support 检索摘要：

- 休眠/唤醒设置位于“系统设置 > 电池/节能”，按电池与电源适配器分别设置“电脑休眠时间”和“显示器关闭时间”。
- 锁屏设置位于“系统设置 > 锁屏”，包含“Require password after screen saver begins or display is turned off”（立即、5 秒、1 分钟、5 分钟、1 小时、从不）、“Screen saver starts after”、“Turn display off after”。

这些结论中的核心电源行为已由上面的本机 man 手册和 SDK 头文件独立验证；锁屏与屏保的实际交互按 `test-log.md` 实测确认。抓取失败如实记录，不把未读到的正文当作已验证引文。

## 6. 由文档得到的设计约束

1. 工具只读 pmset，不写入；修改 pmset 需要 root 且是持久改动。
2. 核心断言为 `PreventUserIdleDisplaySleep`（同时保证显示器不因空闲熄灭且系统不进入空闲休眠）和 `PreventUserIdleSystemSleep`（显式第二层）。
3. 不使用 `PreventSystemSleep` / `caffeinate -s`：官方头文件标明已废弃、不受支持；`-s` 只在插电时有效。
4. 显示器已熄灭时，断言不会点亮它；激活时调用 `IOPMAssertionDeclareUserActivity`。
5. 断言无法阻止合盖、Apple 菜单强制休眠、低电量或系统强制休眠；界面只提示，不夸大能力。
6. 屏幕锁定后不能绕过密码；工具只在屏幕未锁时保持清醒。
7. 屏保是独立于熄屏的锁屏触发源，需要单独实测；不修改锁屏安全策略。

## 7. macOS 27 系统设置界面实测补充

2026-12-29 通过系统设置界面读到（未修改）：

- “锁屏”面板：电池不活跃关闭显示器 2 分钟；电源适配器 10 分钟；“屏幕保护程序启动或显示器关闭后需要密码”为 5 分钟后。
- “墙纸 > 屏幕保护程序…”面板：启动屏幕保护程序 20 分钟后，并提示“显示器将在屏幕保护程序启动前进入睡眠状态。你可以在‘锁屏’设置中管理计时。”

这说明默认屏保启动（20 分钟）晚于熄屏（电池 2 分钟/插电 10 分钟），正常运行时先熄屏。保持显示器常亮的断言测试中，临时把屏保改为 1 分钟，idle 242 秒时仍未出现屏保或锁屏（详见 `test-log.md` 测试 5）；随后已恢复为 20 分钟。
