import Foundation
import PowerKeeperCore

var failures = 0
var checks = 0

func check(_ condition: Bool, _ label: String) {
    checks += 1
    if condition {
        print("PASS: \(label)")
    } else {
        failures += 1
        print("FAIL: \(label)")
    }
}

let customSample = """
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
 lessbright           1
 tcpkeepalive         1
 disksleep            10
"""

let custom = PmsetParser.parseCustom(customSample)
check(custom.intValue("displaysleep", in: .battery) == 2, "custom battery displaysleep")
check(custom.intValue("displaysleep", in: .ac) == 10, "custom AC displaysleep")
check(custom.intValue("sleep", in: .battery) == 1, "custom battery sleep")
check(custom.intValue("sleep", in: .ac) == 1, "custom AC sleep")
check(custom.intValue("disksleep", in: .battery) == 10, "custom battery disksleep")
check(custom.intValue("womp", in: .battery) == 0, "custom battery womp")
check(custom.intValue("womp", in: .ac) == 1, "custom AC womp")
check(custom.battery["hibernatefile"] == "/var/vm/sleepimage", "custom hibernatefile")
check(custom.battery["Sleep On Power Button"] == "1", "custom multi-word key")

let liveSample = """
System-wide power settings:
Currently in use:
 standby              1
 sleep                1 (sleep prevented by Claude, powerd)
 displaysleep         2
"""
let live = PmsetParser.parseLive(liveSample)
check(live["standby"] == "1", "live standby")
check(live["displaysleep"] == "2", "live displaysleep")
check(live["sleep"]?.hasPrefix("1") ?? false, "live sleep with explanation")

let assertionsSample = """
2026-12-29 19:09:17 +0800
Assertion status system-wide:
   UserIsActive                   1
   PreventUserIdleDisplaySleep    1
   PreventUserIdleSystemSleep     1
   PreventSystemSleepSecurityIndicator 0
Listed by owning process:
   pid 1464(Claude): [0x000003cd00018836] 00:07:59 NoIdleSleepAssertion named: "Electron"
   pid 409(powerd): [0x000002ab000184c4] 00:13:20 PreventUserIdleSystemSleep named: "Powerd - Prevent sleep while display is on"
   pid 9000(PowerKeeper): [0x0000000000000001] 00:00:05 PreventUserIdleDisplaySleep named: "PowerKeeper: keep display awake"
   pid 9000(PowerKeeper): [0x0000000000000002] 00:00:05 PreventUserIdleSystemSleep named: "PowerKeeper: prevent idle system sleep"
No kernel assertions.
"""
let assertions = PmsetParser.parseAssertions(assertionsSample)
check(assertions.count("PreventUserIdleDisplaySleep") == 1, "assertion count display")
check(assertions.count("PreventUserIdleSystemSleep") == 1, "assertion count system idle")
check(assertions.count("PreventSystemSleepSecurityIndicator") == 0, "assertion count zero")
check(assertions.count("Nonexistent") == 0, "assertion count missing")
check(assertions.owners.count == 4, "assertion owner count")
check(assertions.owners.first?.pid == 1464, "assertion owner pid")
check(assertions.owners.first?.process == "Claude", "assertion owner process")
check(assertions.owners.first?.type == "NoIdleSleepAssertion", "assertion owner type")
check(assertions.owners.first?.name == "Electron", "assertion owner name")
let pkOwners = assertions.owners(matching: "PowerKeeper")
check(pkOwners.count == 2, "PowerKeeper owner filter")
check(pkOwners.first?.pid == 9000, "PowerKeeper owner pid")
check(pkOwners.first?.type == "PreventUserIdleDisplaySleep", "PowerKeeper owner type")

let stats = PmsetParser.parseStats("Sleep Count:1\nDark Wake Count:0\nUser Wake Count:1\n")
check(stats.sleepCount == 1, "sleep count")
check(stats.darkWakeCount == 0, "dark wake count")
check(stats.userWakeCount == 1, "user wake count")

let battSample = "Now drawing from 'Battery Power'\n -InternalBattery-0 (id=26804323)\t95%; discharging; 6:58 remaining present: true\n"
let batt = PmsetParser.parseBatteryText(battSample)
check(batt.source == "Battery Power", "battery source")
check(batt.percent == 95, "battery percent")
check(batt.state == "discharging", "battery state")
check(batt.remaining == "6:58", "battery remaining")

let lidSample = """
|  "AppleClamshellCausesSleep" = No
|  "AppleClamshellState" = No
"""
let lid = SystemProbe.parseLid(lidSample)
check(lid.closed == false, "lid state")
check(lid.causesSleep == false, "lid causes sleep")

check(SystemProbe.parseScreen("<key>kCGSSessionOnConsoleKey</key>\n<true/>").locked == false, "lock key absent = unlocked")
check(SystemProbe.parseScreen("<key>CGSSessionScreenIsLocked</key>\n<true/>").locked == true, "lock key true = locked")
check(SystemProbe.parseScreen("<key>CGSSessionScreenIsLocked</key>\n<false/>").locked == false, "lock key false = unlocked")

func powerInfo(_ kind: PowerSourceKind, percent: Int?, charging: Bool?) -> PowerInfo {
    PowerInfo(
        sourceKind: kind,
        percent: percent,
        isCharging: charging,
        timeToEmptyMinutes: nil,
        timeToFullChargeMinutes: nil,
        isPresent: true
    )
}

let guardConfig = BatteryGuardConfig(thresholdPercent: 15)
check(BatteryGuard.activationDecision(power: powerInfo(.ac, percent: 5, charging: false), config: guardConfig) == .allow, "AC low battery activation allowed")
check(BatteryGuard.activationDecision(power: powerInfo(.battery, percent: 5, charging: true), config: guardConfig) == .allow, "charging low battery activation allowed")
check(BatteryGuard.activationDecision(power: powerInfo(.battery, percent: 15, charging: false), config: guardConfig) == .refuseLowBattery(percent: 15), "battery at threshold refused")
check(BatteryGuard.activationDecision(power: powerInfo(.battery, percent: 16, charging: false), config: guardConfig) == .allow, "battery above threshold allowed")
check(BatteryGuard.activationDecision(power: powerInfo(.battery, percent: nil, charging: false), config: guardConfig) == .refuseLowBattery(percent: nil), "unknown battery percent refused conservatively")
check(BatteryGuard.autoStopDecision(power: powerInfo(.ac, percent: 5, charging: false), config: guardConfig) == .keepRunning, "AC never auto-stops")
check(BatteryGuard.autoStopDecision(power: powerInfo(.battery, percent: 5, charging: true), config: guardConfig) == .keepRunning, "charging never auto-stops")
check(BatteryGuard.autoStopDecision(power: powerInfo(.battery, percent: 15, charging: false), config: guardConfig) == .stopLowBattery(percent: 15), "battery at threshold auto-stops")
check(BatteryGuard.autoStopDecision(power: powerInfo(.battery, percent: 16, charging: false), config: guardConfig) == .keepRunning, "battery above threshold keeps running")
check(BatteryGuardConfig(thresholdPercent: 0).thresholdPercent == 1, "threshold lower clamp")
check(BatteryGuardConfig(thresholdPercent: 120).thresholdPercent == 99, "threshold upper clamp")

print("Checks: \(checks), failures: \(failures)")
exit(failures == 0 ? 0 : 1)
