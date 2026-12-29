import Foundation
import PowerKeeperCore

func isoTime(_ date: Date) -> String {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter.string(from: date)
}

func yesNo(_ value: Bool?) -> String {
    guard let value else { return "unknown" }
    return value ? "yes" : "no"
}

func printSnapshot(_ snapshot: SystemSnapshot, controller: AssertionController) {
    print("=== PowerKeeper snapshot @ \(isoTime(snapshot.timestamp)) ===")
    print("--- Tool assertions ---")
    if controller.heldAssertions.isEmpty {
        print("held: none")
    } else {
        for assertion in controller.heldAssertions {
            print("held: id=\(assertion.id) kind=\(assertion.kind.rawValue) name=\"\(assertion.name)\" since=\(isoTime(assertion.createdAt))")
        }
    }

    print("--- Power (native IOPS) ---")
    print("source: \(snapshot.power.sourceKind.rawValue)")
    print("percent: \(snapshot.power.percent.map { "\($0)%" } ?? "unknown")")
    print("charging: \(yesNo(snapshot.power.isCharging))")
    print("timeToEmptyMinutes: \(snapshot.power.timeToEmptyMinutes.map(String.init) ?? "unknown")")
    print("timeToFullChargeMinutes: \(snapshot.power.timeToFullChargeMinutes.map(String.init) ?? "unknown")")
    print("batteryPresent: \(yesNo(snapshot.power.isPresent))")

    print("--- Display / idle / lid / lock ---")
    print("displayAsleep: \(yesNo(snapshot.displayAsleep))")
    print("idleSeconds: \(String(format: "%.1f", snapshot.idleSeconds))")
    print("lidClosed: \(yesNo(snapshot.lid.closed))")
    print("clamshellCausesSleep: \(yesNo(snapshot.lid.causesSleep))")
    print("screenLocked: \(yesNo(snapshot.screen.locked))")
    print("lockPolicy: managed in System Settings > Lock Screen; PowerKeeper does not read or change it")

    print("--- Live pmset settings ---")
    for key in snapshot.liveSettings.keys.sorted() {
        print("\(key): \(snapshot.liveSettings[key] ?? "")")
    }

    print("--- Battery-mode pmset settings ---")
    for key in snapshot.customSettings.battery.keys.sorted() {
        print("\(key): \(snapshot.customSettings.battery[key] ?? "")")
    }
    print("--- AC-mode pmset settings ---")
    for key in snapshot.customSettings.ac.keys.sorted() {
        print("\(key): \(snapshot.customSettings.ac[key] ?? "")")
    }

    print("--- System assertion counts ---")
    for key in snapshot.assertions.counts.keys.sorted() {
        print("\(key): \(snapshot.assertions.counts[key] ?? 0)")
    }
    print("--- Assertion owners ---")
    for owner in snapshot.assertions.owners {
        print("pid=\(owner.pid) process=\(owner.process) type=\(owner.type) name=\"\(owner.name)\"")
    }

    print("--- Sleep stats ---")
    print("Sleep Count: \(snapshot.sleepStats.sleepCount.map(String.init) ?? "unknown")")
    print("Dark Wake Count: \(snapshot.sleepStats.darkWakeCount.map(String.init) ?? "unknown")")
    print("User Wake Count: \(snapshot.sleepStats.userWakeCount.map(String.init) ?? "unknown")")

    if !snapshot.probeErrors.isEmpty {
        print("--- Probe errors ---")
        for error in snapshot.probeErrors { print(error) }
    }

    print("--- Raw: pmset -g ---")
    print(snapshot.rawLive.trimmingCharacters(in: .whitespacesAndNewlines))
    print("--- Raw: pmset -g custom ---")
    print(snapshot.customSettings.raw.trimmingCharacters(in: .whitespacesAndNewlines))
    print("--- Raw: pmset -g assertions ---")
    print(snapshot.assertions.raw.trimmingCharacters(in: .whitespacesAndNewlines))
    print("--- Raw: pmset -g stats ---")
    print(snapshot.sleepStats.raw.trimmingCharacters(in: .whitespacesAndNewlines))
    print("--- Raw: pmset -g batt ---")
    print(snapshot.batteryText.raw.trimmingCharacters(in: .whitespacesAndNewlines))
    print("--- Raw: pmset -g adapter ---")
    print(snapshot.adapterRaw.trimmingCharacters(in: .whitespacesAndNewlines))
    print("--- Raw: ioreg lid ---")
    print(snapshot.lid.raw.trimmingCharacters(in: .whitespacesAndNewlines))
    print("--- Raw: ioreg session (filtered lock key) ---")
    if let lockLine = snapshot.screen.raw.split(whereSeparator: \.isNewline).first(where: { $0.contains("CGSSessionScreenIsLocked") }) {
        print(String(lockLine).trimmingCharacters(in: .whitespaces))
    } else {
        print("CGSSessionScreenIsLocked key absent")
    }
    print("=== end snapshot ===")
}

func compactLine(elapsed: TimeInterval, snapshot: SystemSnapshot, controller: AssertionController) -> String {
    let pkOwners = snapshot.assertions.owners(matching: "PowerKeeper").map { "\($0.type)/\($0.name)" }.joined(separator: ",")
    return "t=\(Int(elapsed))s idle=\(String(format: "%.1f", snapshot.idleSeconds))s display=\(snapshot.displayAsleep ? "asleep" : "awake") lock=\(yesNo(snapshot.screen.locked)) displayAssert=\(snapshot.assertions.count("PreventUserIdleDisplaySleep")) systemAssert=\(snapshot.assertions.count("PreventUserIdleSystemSleep")) pkOwners=[\(pkOwners)] sleep=\(snapshot.sleepStats.sleepCount.map(String.init) ?? "?") battery=\(snapshot.power.percent.map { "\($0)%" } ?? "?")/\(snapshot.power.sourceKind.rawValue)"
}

let arguments = Array(CommandLine.arguments.dropFirst())
var snapshotOnly = false
var holdMode: String?
var wake = false
var seconds = 240.0
var interval = 15.0

var index = 0
while index < arguments.count {
    let argument = arguments[index]
    switch argument {
    case "--snapshot":
        snapshotOnly = true
    case "--hold":
        index += 1
        if index < arguments.count { holdMode = arguments[index] }
    case "--wake":
        wake = true
    case "--seconds":
        index += 1
        if index < arguments.count, let value = Double(arguments[index]) { seconds = value }
    case "--interval":
        index += 1
        if index < arguments.count, let value = Double(arguments[index]) { interval = value }
    default:
        break
    }
    index += 1
}

if snapshotOnly {
    printSnapshot(SystemProbe.snapshot(), controller: AssertionController())
    exit(0)
}

if holdMode == nil && !wake {
    print("Usage: PowerKeeperProbe --snapshot | [--hold display|idle|both] [--wake] [--seconds N] [--interval N]")
    exit(1)
}

let controller = AssertionController()

if wake {
    switch controller.declareUserActivity() {
    case .success(let assertion):
        print("declared user activity: id=\(assertion.id) name=\"\(assertion.name)\"")
    case .failure(let failure):
        print("ERROR: \(failure.description)")
        exit(2)
    }
}

if let mode = holdMode {
    let acquired: Result<[HeldAssertion], AssertionFailure>
    switch mode {
    case "display":
        acquired = controller.acquireDisplay().map { [$0] }
    case "idle":
        acquired = controller.acquireSystemIdle().map { [$0] }
    case "both":
        acquired = controller.acquireKeepAwake()
    default:
        print("Unknown --hold mode: \(mode). Expected display, idle, or both.")
        exit(1)
    }
    switch acquired {
    case .success(let assertions):
        for assertion in assertions {
            print("acquired: id=\(assertion.id) kind=\(assertion.kind.rawValue) name=\"\(assertion.name)\"")
        }
    case .failure(let failure):
        print("ERROR: \(failure.description)")
        controller.releaseAll()
        exit(2)
    }
}

let start = Date()
let deadline = start.addingTimeInterval(seconds)
var nextSample = start.addingTimeInterval(interval)
printSnapshot(SystemProbe.snapshot(), controller: controller)

while Date() < deadline {
    Thread.sleep(forTimeInterval: 1.0)
    let now = Date()
    if now >= nextSample {
        let elapsed = now.timeIntervalSince(start)
        print(compactLine(elapsed: elapsed, snapshot: SystemProbe.snapshot(), controller: controller))
        nextSample = now.addingTimeInterval(interval)
    }
}

let released = controller.releaseAll()
let elapsed = Date().timeIntervalSince(start)
print(compactLine(elapsed: elapsed, snapshot: SystemProbe.snapshot(), controller: controller))
print("releaseAll: \(released ? "ok" : "failed")")
exit(released ? 0 : 3)
