# 测试前基线

采集时间：2026-12-29 19:09 CST，macOS 27.3.1（Build 26C91），Apple M4，电池供电 95%，未接适配器。

## `pmset -g custom`

```text
Battery Power:
 Sleep On Power Button 1
 lowpowermode         0
 standby              1
 hibernatemode        3
 powernap             1
 hibernatefile        /var/vm/sleepimage
 ttyskeepawake        1
 womp                 0
 displaysleep         2
 networkoversleep     0
 sleep                1
 lessbright           1
 tcpkeepalive         1
 disksleep            10
AC Power:
 Sleep On Power Button 1
 lowpowermode         0
 standby              1
 hibernatemode        3
 powernap             1
 hibernatefile        /var/vm/sleepimage
 ttyskeepawake        1
 womp                 1
 displaysleep         10
 networkoversleep     0
 sleep                1
 lessbright            1
 tcpkeepalive         1
 disksleep            10
```

## `pmset -g assertions`

```text
Assertion status system-wide:
   BackgroundTask                 0
   ApplePushServiceTask           0
   UserIsActive                   1
   PreventUserIdleDisplaySleep    0
   SoftwareUpdateTask             0
   PreventSystemSleep             0
   PreventSystemSleepSecurityIndicator 0
   ExternalMedia                  0
   PreventUserIdleSystemSleep     1
   NetworkClientActive            0
Listed by owning process:
   pid 1464(Claude): NoIdleSleepAssertion named: "Electron"
   pid 409(powerd): PreventUserIdleSystemSleep named: "Powerd - Prevent sleep while display is on"
   pid 467(WindowServer): UserIsActive named: "... Apple Internal Keyboard / Trackpad ..." (120s timeout)
No kernel assertions.
```

## 电源、显示器、合盖与锁屏

```text
Now drawing from 'Battery Power'
 -InternalBattery-0 (id=26804323)  95%; discharging; 6:58 remaining present: true
AppleClamshellState = No
AppleClamshellCausesSleep = No
CGSSessionScreenIsLocked absent (unlocked)
Display Type: Built-in Liquid Retina Display; Online: Yes; Connection Type: Internal
No adapter attached.
```

## 休眠计数

```text
Sleep Count:1
Dark Wake Count:0
User Wake Count:1
```

## 锁屏/屏保偏好查询

```text
defaults read com.apple.screensaver -> { tokenRemovalAction = 0; }
defaults -currentHost read com.apple.screensaver -> Domain not found
defaults read com.apple.loginwindow -> 不含 askForPassword / idleTime
com.apple.security.AutoLock -> Domain does not exist
```

结论：锁屏策略与屏保启动时间不通过可读的用户 defaults 暴露，调试界面不猜测这些值，只展示可观测的锁屏状态并提示策略在“系统设置 > 锁屏”管理。

## 测试干扰说明

- 当前 Claude 进程持有 `NoIdleSleepAssertion`，`powerd` 持有“显示器亮着时阻止休眠”断言。这会使“系统空闲休眠”对照测试受到环境断言干扰；测试记录会注明该干扰，并主要通过显示器状态、断言计数与官方文档验证结论。
- 测试期间不得停止 Claude 或 powerd；只启动/停止测试脚本自己启动的 `caffeinate`/探针进程。
