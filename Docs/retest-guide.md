# MacKeeper 自行复测指南

## 一、程序完整逻辑

### 1. 状态机

```text
点击主按钮
  → KeepAwakeController.toggle()
  → 未激活时调用 activate()
      1. SystemProbe.powerInfo()：原生 IOPS 读取电源来源、电量、充电状态
      2. BatteryGuard.activationDecision：
           AC 或充电           → 允许
           电池放电且电量≤阈值 → 拒绝激活（refusedLowBattery）
           电池放电且电量未知 → 保守拒绝
      3. 若 SystemProbe.displayIsAsleep()：
           AssertionController.declareUserActivity()
           点亮显示器；不绕过锁屏密码
      4. AssertionController.acquireKeepAwake()：
           先创建 PreventUserIdleDisplaySleep
           再创建 PreventUserIdleSystemSleep
           任一步失败 → 回滚已创建的断言
      5. 状态置为 active，启动每 2 秒一次的电池 Timer
  → 激活期间每 2 秒 checkBattery()
       读取原生电源状态
       BatteryGuard.autoStopDecision：
         电池放电且电量≤阈值 → 释放全部断言，状态 autoStoppedLowBattery
         电量未知且电池放电   → 保守自动停用
         AC 或充电            → 保持运行
  → 手动关闭 / 退出 App
       stopBatteryMonitor() + releaseAll()
       → inactive
  → 进程崩溃（kill -9）
       系统随进程退出回收该进程持有的断言
```

### 2. 运行时到底做了什么

- 核心是两项进程级 IOKit 断言：
  - `PreventUserIdleDisplaySleep`（名称 `MacKeeper: keep display awake`）：显示器不因空闲熄灭；官方文档说明显示器被保持时系统不能进入空闲休眠。
  - `PreventUserIdleSystemSleep`（名称 `MacKeeper: prevent idle system sleep`）：显式第二层，声明系统不应空闲休眠。
- 显示器断言单独已覆盖空闲熄屏与空闲休眠；第二项是明确的冗余保障。两者都无持久副作用。
- 显示器已熄灭时，断言不会点亮它，所以激活时调用一次 `DeclareUserActivity`；该调用只点亮，不能解锁。
- 不创建 `PreventSystemSleep`（官方已废弃），不调用 `caffeinate -s`。
- 空闲保持路径不写 pmset、不写锁屏偏好、不需要管理员密码；合盖模式使用已授权的免密 sudoers 规则写入 `pmset disablesleep`。运行时优先原生读取 IORegistry 的 `SleepDisabled`，原生不可用时回退只读 `pmset -g`；调试界面仍展示 pmset/ioreg 对照。
- 电池阈值：可配置 1%–99%，默认 15%；电池放电降到阈值自动停用；电量≤阈值拒绝激活；AC 或充电不限。电量未知且电池放电时保守拒绝/停用。
- Debug 构建（`#if DEBUG`）：自动打开 AppKit 诊断窗口，每 2 秒只读采集 `pmset`/`ioreg`/CoreGraphics 状态；提供“模拟电量跨阈值（调试）”按钮；菜单栏气泡也显示调试摘要。
- Release 构建：调试代码被编译剔除；菜单栏图标 + 气泡只有状态、电量、一个主按钮、合盖提示与退出入口；发布版运行时只调用原生 API 和断言，不运行周期性 shell 命令。
- 无法覆盖的边界：合盖休眠、Apple 菜单强制休眠、电量极低/系统强制休眠；已锁定屏幕无法绕过密码。

## 二、测试前准备与干扰排除

当前环境（2026-12-29 复测前检查）：

- macOS 27.3.1，Apple M4，电池供电约 88%，未接电源适配器。
- 电池模式 `displaysleep 2`、`sleep 1`；插电模式 `displaysleep 10`、`sleep 1`。
- 锁屏面板：电池熄屏 2 分钟、插电熄屏 10 分钟；屏保启动或显示器关闭后需要密码“5分钟后”。
- 屏保启动时间已恢复为 **20 分钟**（正常测试 3 分钟内不会碰到屏保）。
- 当前有一个 Debug 实例（pid 6237）在运行但没有激活，无 MacKeeper 断言；Release 未运行。若不想保留，先退出它。
- Claude Code 桌面版当前开启了 “Keep computer awake while Claude works”，因此 Claude 进程持有 `NoIdleSleepAssertion`。它只阻止**系统空闲休眠**，不阻止显示器熄灭；所以：
  - 显示器熄灭/锁屏测试不受它影响，可以直接做。
  - “系统空闲休眠”对照测试受它干扰：即使显示器熄灭并锁屏，Sleep Count 也不会增加。若想干净测试系统空闲休眠，可临时在 Settings → Code 关闭该选项，或在测试时接受这一干扰并只判显示器/断言。
- cua-driver 在工作时会持有 `PreventUserIdleDisplaySleep`；微信播放视频/音频也会持有显示器断言。做空闲熄屏测试时**不要使用 cua-driver**，关闭媒体播放，并在激活前确认只有 MacKeeper 持有显示器断言。

### 观察工具

自动采样脚本不会产生键盘/鼠标输入，避免你为了看状态而打字把空闲计时器清零：

```bash
Scripts/observe_state.sh 180 /tmp/pk-active.log
```

在终端启动它后，**不要碰鼠标键盘**，等 180 秒脚本结束再读日志。日志字段：

```text
时间 t=秒 idle=空闲秒 display=awake/asleep lock=locked/unlocked
screensaver=running/none displayAssert=计数 systemAssert=计数
pkOwners=MacKeeper断言条数 sleep=Sleep Count... battery=电量
```

其他速查命令：

```bash
pmset -g custom                          # 电池/插电两组定时器
pmset -g assertions                      # 断言计数与持有进程
ioreg -n Root -d1 -a | grep CGSSessionScreenIsLocked   # 键存在=true 为锁屏
ioreg -c IOHIDSystem | awk '/HIDIdleTime/ {print int($NF/1000000000)}'  # 空闲秒
/tmp/pk-display-asleep                    # awake/asleep；脚本会自动编译
pmset -g stats                           # Sleep/Dark Wake/User Wake 计数
pmset -g batt                            # 电源与电量
pgrep -lf MacKeeperApp                 # App 进程
```

## 三、分步复测

### T0：自测与基线

```bash
swift run MacKeeperSelfTest
```

预期：最后一行 `Checks: 47, failures: 0`，覆盖 pmset 解析、断言持有者解析、合盖/锁屏解析、电池守卫边界。

```bash
pmset -g custom
pmset -g assertions | grep MacKeeper || echo '无 MacKeeper 断言'
```

预期：电池 `displaysleep 2`、`sleep 1`；插电 `displaysleep 10`、`sleep 1`；未激活时无 MacKeeper 断言。记录输出，结束时再对比。

### T1：Debug 界面展示是否完整

1. 启动 Debug（若已在运行则直接看窗口）：

```bash
open -n "/Users/yx/Desktop/workspace/sleep/dist/MacKeeper Debug.app"
```

2. 诊断窗口会自动打开。逐项确认它显示：
   - 工具状态：未激活、阈值 15%、上次检查、无断言。
   - 电源与电池：来源、电量、充电、预计耗尽/充满、电池存在、适配器。
   - 显示器/空闲/合盖/锁屏：显示器亮着、距上次输入秒数、屏幕未锁定、合盖状态。
   - 当前生效 `pmset -g`、电池模式、插电模式三组值。
   - 系统断言计数与持有者（能看到 Claude、powerd、MacKeeper 等）。
   - 休眠计数、诊断日志、原始命令输出。

3. 检查 `pmset -g assertions | grep MacKeeper` 为空。

### T2：激活与断言持有

1. 在诊断窗口点击右上角“激活”（或点菜单栏闪电图标后在气泡里点主按钮）。
2. 预期：
   - 状态“已激活”；是否激活“是”；激活开始时间出现；工具断言显示两个 ID。
   - 日志出现“已激活：PreventUserIdleDisplaySleep id=…, PreventUserIdleSystemSleep id=…”。
   - 诊断窗口的断言持有者列表出现 `MacKeeperApp (pid …)` 两条。
3. 外部确认：

```bash
pmset -g assertions | grep -E 'MacKeeper|PreventUserIdleDisplaySleep|PreventUserIdleSystemSleep'
```

预期看到 App pid 下的两项：

```text
PreventUserIdleDisplaySleep named: "MacKeeper: keep display awake"
PreventUserIdleSystemSleep named: "MacKeeper: prevent idle system sleep"
```

显示器断言计数应为 1（只有 MacKeeper；若还有 cua/媒体断言，测试会被干扰）。

### T3：激活时跨过 2 分钟熄屏定时器

1. 保持激活；在终端运行采样脚本：

```bash
Scripts/observe_state.sh 180 /tmp/pk-active.log
```

2. 启动后**180 秒内不要碰鼠标键盘**，也不要使用 cua-driver。脚本结束（约 3 分钟）后再读取日志：

```bash
cat /tmp/pk-active.log
```

3. 通过判据：
   - 至少一条样本 `idle>=120s`（超过电池熄屏定时器）。
   - 这些样本 `display=awake`、`lock=unlocked`、`screensaver=none`。
   - `pkOwners>=2`，`displayAssert>=1`，`systemAssert>=1`。
   - Sleep Count 不增加（Claude 自己的断言也在保持系统，故系统计数不能单独证明 MacKeeper，但显示器断言已证明核心行为）。

4. 失败排查：
   - 若 idle 中途回到 0：有人/程序产生了输入，重测。
   - 若未激活时显示器也一直亮：cua、微信视频或音频持有显示器断言，先关闭它们。
   - 若 display=asleep 但 pkOwners=2：说明显示器断言未生效，检查 App 是否真的激活、系统是否在 Dark Wake。

### T4：停用与无断言对照

1. 点击“停用”；确认状态回到“未激活”，日志记录停用，`pmset -g assertions | grep MacKeeper` 为空。
2. 确认没有 cua/微信等显示器断言（`displayAssert=0`）。
3. 在终端运行：

```bash
Scripts/observe_state.sh 180 /tmp/pk-control.log
```

4. 180 秒内不要触碰。结束后读取日志，预期：
   - `idle` 超过 120 秒后 `display=asleep`、`lock=locked`、`screensaver=none`、`displayAssert=0`。
   - `systemAssert` 仍可能为 1（Claude/powerd），Sleep Count 不增加——这是 Claude Code 自身只防系统休眠、不防熄屏的直接证据。
   - 若你想观察系统真正进入空闲休眠，可在测试前临时关闭 Claude Code 的“Keep computer awake while Claude works”，则显示器熄灭约 1 分钟后 Sleep Count 应增加；测完恢复设置。

5. 测试后屏幕处于锁屏；输入密码解锁（当前密码延迟策略为熄屏后 5 分钟，锁屏界面立即出现）。

### T5：仅系统空闲断言不足以阻止锁屏（可选但推荐）

1. 保持 MacKeeper 未激活。
2. 运行官方 `caffeinate -i` 单项测试（脚本自带采样）：

```bash
Scripts/observe_caffeinate.sh -i 180 /tmp/pk-i.log
```

3. 180 秒内不要触碰；结束后：

```bash
cat /tmp/pk-i.log
```

预期：`idle>=120s` 后 `display=asleep`、`lock=locked`、`displayAssert=0`、`systemAssert=1`；Sleep Count 不增加。证明只有系统空闲断言时系统醒着但屏幕熄灭并锁屏，必须再加显示器断言。测后解锁。

### T6：屏保与锁屏交互（可选，需临时改一项界面设置）

默认屏保 20 分钟，比熄屏 2 分钟晚，所以正常 T3 碰不到屏保。若要专门测：

1. 打开“系统设置 > 墙纸 > 屏幕保护程序…”，记录当前值应为“20分钟后”；临时改为“1分钟后”，点“完成”。
2. 保持屏幕解锁，激活 MacKeeper（Debug）。
3. 运行采样脚本：

```bash
Scripts/observe_state.sh 120 /tmp/pk-saver.log
```

4. 120 秒内不要触碰，也不要用 cua。结束后查看日志：当 `idle>=60s`（超过 1 分钟屏保阈值）时，预期仍 `display=awake`、`lock=unlocked`、`screensaver=none`、`pkOwners>=2`。
5. 测后回到“屏幕保护程序…”把启动时间恢复为“20分钟后”并确认设置页显示 20 分钟；不要改“需要密码”策略。

若屏保启动或锁屏，记录失败；当前成品没有周期性 `DeclareUserActivity` 后备机制，需要按结果调整。此前实测在 1 分钟屏保设置下 idle 242 秒仍未出现屏保/锁屏，故当前设计判定为足够。

### T7：`DeclareUserActivity` 唤醒能力

需要在显示器已经熄灭时触发，且不能靠手动打字（会先唤醒屏幕）：

1. 保持 MacKeeper 未激活、屏幕解锁。
2. 启动一个延迟 150 秒执行的探针，然后 180 秒内不要触碰：

```bash
bin="$(swift build --show-bin-path)/MacKeeperProbe"
(sleep 150; "$bin" --wake --seconds 5 --interval 2 > /tmp/pk-wake.log 2>&1) &
```

3. 约 120 秒显示器应熄灭并锁屏；150 秒探针调用 `DeclareUserActivity`。
4. 约 160 秒后读取日志：

```bash
cat /tmp/pk-wake.log
```

预期：`declared user activity: id=… name="MacKeeper: wake display"`；探针样本显示 `display=awake`、`lock=locked/yes`（或 `no` 表示未锁）——显示器被点亮但锁屏界面仍需用户解锁；`releaseAll: ok`，之后断言消失。

5. 手动解锁。Debug App 的激活路径在 `displayIsAsleep()` 为真时调用同一个 API；但显示器熄灭时无法点击菜单栏，所以 App 激活路径本身无法在无输入的熄灭状态下直接点击复测，探针验证的是同一原生调用与语义。

### T8：电池阈值拒绝与自动停用（Debug 模拟）

1. 激活 MacKeeper。
2. 点击“模拟电量跨阈值（调试）”。逻辑：把阈值临时设为当前电量，并立即执行一次 `checkBattery()`。
3. 预期：
   - 状态变为“电量过低，已自动关闭”；说明“电池已降至 N%，请插电后再开启”。
   - 阈值显示 N%；工具断言变为“无”；日志出现“调试模拟跨阈值”和“电量阈值自动停用”。
   - `pmset -g assertions | grep MacKeeper` 为空（诊断窗口在停用后立即刷新）。
4. 立刻再点主按钮“激活”：预期状态变为“电量不足，未激活”，无断言——验证电量≤阈值时拒绝激活。
5. 若接上电源适配器或正在充电：可再次模拟跨阈值，`autoStopDecision` 应为保持运行，状态仍为激活。电池守卫的 AC/充电/阈值/未知电量边界已由 47 项自测覆盖。
6. 发布版阈值可调（默认 15%），没有模拟按钮；不要刻意耗尽电池去测，真实阈值按相同纯逻辑执行。

### T9：正常退出与崩溃释放

1. 激活 Debug，找到 pid：

```bash
pgrep -f 'MacKeeper Debug.app/Contents/MacOS/MacKeeperApp'
```

2. 确认断言存在后直接强制杀死（只杀你启动的 MacKeeper 进程）：

```bash
kill -9 <pid>
pmset -g assertions | grep MacKeeper || echo '已自动释放'
```

预期两项断言立即消失，证明崩溃不残留。
3. 重新启动并激活；从菜单栏气泡点“退出 MacKeeper”（正常退出走 AppDelegate 的 `stopForQuit()`）；确认进程消失且断言消失。
4. 也可用探针：`MacKeeperProbe --hold both --seconds 600` 后 `kill -9`，同样验证断言消失。

### T10：合盖与强制休眠边界（可选）

1. 激活后合盖几秒再打开。预期系统仍休眠，休眠计数增加；断言无法阻止合盖。重开后 App 恢复运行，界面仍提示“合盖仍会休眠”。
2. 激活后用 Apple 菜单“睡眠”验证显式强制休眠同样覆盖断言。
3. 不要为测试低电量强制休眠而耗尽电池；电池守卫在 15% 提前停用就是为了避免这一点。

### T11：Release 版界面与操作

1. 先退出 Debug 实例，避免两个闪电图标混淆。
2. 启动发布版：

```bash
open "/Users/yx/Desktop/workspace/sleep/dist/MacKeeper.app"
```

3. 菜单栏点闪电图标。预期气泡只有：
   - 磨砂玻璃面板（大圆角、轻微阴影、白底浅色配色），宽度 300，上下两栏；
   - 上栏左侧：可点击的状态胶囊（“未激活/普通模式/合盖模式”，点击切换）；右侧：电池图标+电量百分比、设置图标按钮、复制电源诊断信息的图标按钮、关机图标退出按钮；点击复制图标后剪贴板应得到合法精简 JSON（约 1.2–1.5 KB，含 `pmset.sleep_disabled`），图标短暂变为绿色对勾；点击设置图标后设置抽屉从齿轮图标位置向下展开（再次点击收起），含电池下限阈值、开机自启动、启动时激活、合盖不休眠四项（合盖不休眠右侧有问号帮助图标，未激活勾选时不出现额外说明行）；勾选合盖不休眠并激活时图标/状态胶囊为橙色且显示“合盖模式”，普通激活为绿色并显示“普通模式”；当电池电量低于设定阈值时图标/状态胶囊改为半透明浅红色警示（电量不足状态同样为红色），模式文字保持不变；首次开启合盖不休眠会弹出一次管理员授权并安装 `/etc/sudoers.d/mackeeper-clamshell` 免密规则，后续自动用 `sudo -n pmset -a disablesleep 1/0` 切换，停用/退出自动恢复 0；
   - “状态”行右侧：GitHub 图标入口（点击打开仓库）与 star 数，不另起一行、不显示项目名称文字；
   - 充电时电池图标为带闪电的绿色描边，放电时为液位填充描边；
   - 下栏四项信息：“设备 = MacBook Air M4”“系统 = Golden Gate 27.3.1”“电源 = 供电来源 + 电量阈值xx%（不显示充电中/放电中）”“状态 = 激活模式+时长（如普通模式 · 0:12 / 合盖模式 · 0:12 / 未激活）”，字段内容字号 12pt；点击抽屉以外的任意面板区域（包括顶栏状态胶囊与电池之间的空白区）或面板外的桌面/其他应用，应自动收起抽屉；
   - 字体为系统默认层级：字段标签与四项字段内容均为 12pt；抽屉滑块无刻度虚线、开关为小型胶囊控件。
   不应出现解释性文案、诊断窗口、调试摘要、原始输出、刷新按钮或模拟按钮。
4. 点主按钮激活；`pmset -g assertions` 应显示发布版 pid 下的两项断言。运行 `Scripts/observe_state.sh 180 /tmp/pk-release.log` 后等待 180 秒，判据同 T3。
5. 点“停用”后断言消失；点“退出 MacKeeper”后进程消失。
6. 可检查发布二进制不含调试字符串：

```bash
LC_ALL=C grep -a -o -E '调试摘要|打开诊断窗口|模拟电量跨阈值|原始输出：pmset|MacKeeper 诊断' \
  "/Users/yx/Desktop/workspace/sleep/dist/MacKeeper.app/Contents/MacOS/MacKeeperApp" || echo '无调试界面字符串'
```

### T12：收尾核对

```bash
pgrep -lf MacKeeperApp || echo '无 App 进程'
pmset -g assertions | grep MacKeeper || echo '无 MacKeeper 断言'
pmset -g custom
```

预期：无 App/断言残留；`pmset -g custom` 与 T0 完全一致（电池 displaysleep 2/sleep 1；插电 displaysleep 10/sleep 1）；屏保已恢复 20 分钟；锁屏密码策略仍为 5 分钟；全程未用 sudo、未写 pmset 或锁屏偏好。

## 四、结果判定与已知限制

- 必测通过项：T0 自测 47/47；T1 调试信息完整；T2 两项断言持有；T3 空闲跨过熄屏定时器仍亮屏未锁；T4 停用后熄屏锁屏；T5 仅系统断言仍锁屏；T6 屏保设置下不触发屏保/锁屏；T8 模拟阈值自动停用与拒绝激活；T9 退出/崩溃释放断言；T11 发布版简洁界面与操作。
- 可选/语义项：T7 唤醒只点亮不能解锁；T10 合盖/强制休眠边界。
- 已知无法由程序覆盖：合盖、Apple 菜单强制休眠、低电量/系统强制休眠、已锁屏后的密码解锁；锁屏密码与屏保策略不由工具修改。
- 测试干扰：Claude Code 自身 `NoIdleSleepAssertion` 只防系统空闲休眠；cua-driver/媒体播放会持有显示器断言。不要在空闲熄屏测试期间使用 cua；若日志显示额外显示器断言持有者，该次结果不作为 MacKeeper 单独生效的证据。
