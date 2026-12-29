import Foundation
import CoreGraphics
import IOKit.ps

public enum PowerSourceKind: String, Equatable, Sendable {
    case ac = "AC Power"
    case battery = "Battery Power"
    case unknown = "Unknown"
}

public struct PowerInfo: Equatable, Sendable {
    public let sourceKind: PowerSourceKind
    public let percent: Int?
    public let isCharging: Bool?
    public let timeToEmptyMinutes: Int?
    public let timeToFullChargeMinutes: Int?
    public let isPresent: Bool?

    public init(
        sourceKind: PowerSourceKind,
        percent: Int?,
        isCharging: Bool?,
        timeToEmptyMinutes: Int?,
        timeToFullChargeMinutes: Int?,
        isPresent: Bool?
    ) {
        self.sourceKind = sourceKind
        self.percent = percent
        self.isCharging = isCharging
        self.timeToEmptyMinutes = timeToEmptyMinutes
        self.timeToFullChargeMinutes = timeToFullChargeMinutes
        self.isPresent = isPresent
    }

    public var onAC: Bool { sourceKind == .ac }
    public var onBattery: Bool { sourceKind == .battery }
}

public struct LidInfo: Equatable, Sendable {
    public let closed: Bool?
    public let causesSleep: Bool?
    public let raw: String

    public init(closed: Bool?, causesSleep: Bool?, raw: String) {
        self.closed = closed
        self.causesSleep = causesSleep
        self.raw = raw
    }
}

public struct ScreenInfo: Equatable, Sendable {
    public let locked: Bool?
    public let raw: String

    public init(locked: Bool?, raw: String) {
        self.locked = locked
        self.raw = raw
    }
}

public struct CommandOutput: Equatable, Sendable {
    public let status: Int32
    public let output: String

    public init(status: Int32, output: String) {
        self.status = status
        self.output = output
    }
}

public struct SystemSnapshot: Equatable, Sendable {
    public let timestamp: Date
    public let power: PowerInfo
    public let displayAsleep: Bool
    public let idleSeconds: Double
    public let lid: LidInfo
    public let screen: ScreenInfo
    public let liveSettings: [String: String]
    public let customSettings: PmsetCustom
    public let assertions: AssertionSnapshot
    public let sleepStats: SleepStats
    public let batteryText: BatteryTextInfo
    public let adapterRaw: String
    public let rawLive: String
    public let probeErrors: [String]

    public init(
        timestamp: Date,
        power: PowerInfo,
        displayAsleep: Bool,
        idleSeconds: Double,
        lid: LidInfo,
        screen: ScreenInfo,
        liveSettings: [String: String],
        customSettings: PmsetCustom,
        assertions: AssertionSnapshot,
        sleepStats: SleepStats,
        batteryText: BatteryTextInfo,
        adapterRaw: String,
        rawLive: String,
        probeErrors: [String]
    ) {
        self.timestamp = timestamp
        self.power = power
        self.displayAsleep = displayAsleep
        self.idleSeconds = idleSeconds
        self.lid = lid
        self.screen = screen
        self.liveSettings = liveSettings
        self.customSettings = customSettings
        self.assertions = assertions
        self.sleepStats = sleepStats
        self.batteryText = batteryText
        self.adapterRaw = adapterRaw
        self.rawLive = rawLive
        self.probeErrors = probeErrors
    }
}

/// Read-only system state probe. Native IOPS/CoreGraphics APIs supply the
/// primary state; pmset/ioreg are run only to expose human-readable values and
/// raw output for diagnostics.
public enum SystemProbe {
    public static func powerInfo() -> PowerInfo {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? NSArray else {
            return PowerInfo(
                sourceKind: .unknown,
                percent: nil,
                isCharging: nil,
                timeToEmptyMinutes: nil,
                timeToFullChargeMinutes: nil,
                isPresent: nil
            )
        }

        var descriptions: [NSDictionary] = []
        for item in list {
            let description = IOPSGetPowerSourceDescription(blob, item as CFTypeRef).takeUnretainedValue() as NSDictionary
            descriptions.append(description)
        }

        let chosen = descriptions.first(where: {
            ($0[kIOPSTypeKey as String] as? String) == "InternalBattery"
        }) ?? descriptions.first(where: {
            ($0[kIOPSCurrentCapacityKey as String] as? NSNumber) != nil
        }) ?? descriptions.first

        guard let description = chosen else {
            return PowerInfo(
                sourceKind: .unknown,
                percent: nil,
                isCharging: nil,
                timeToEmptyMinutes: nil,
                timeToFullChargeMinutes: nil,
                isPresent: nil
            )
        }

        let state = description[kIOPSPowerSourceStateKey as String] as? String
        let sourceKind: PowerSourceKind
        if state == kIOPSACPowerValue as String {
            sourceKind = .ac
        } else if state == kIOPSBatteryPowerValue as String {
            sourceKind = .battery
        } else {
            sourceKind = .unknown
        }

        func intValue(_ key: String) -> Int? {
            (description[key] as? NSNumber)?.intValue
        }
        func minutesValue(_ key: String) -> Int? {
            guard let value = intValue(key), value >= 0 else { return nil }
            return value
        }

        return PowerInfo(
            sourceKind: sourceKind,
            percent: intValue(kIOPSCurrentCapacityKey as String),
            isCharging: (description[kIOPSIsChargingKey as String] as? NSNumber)?.boolValue,
            timeToEmptyMinutes: minutesValue(kIOPSTimeToEmptyKey as String),
            timeToFullChargeMinutes: minutesValue(kIOPSTimeToFullChargeKey as String),
            isPresent: (description[kIOPSIsPresentKey as String] as? NSNumber)?.boolValue
        )
    }

    public static func displayIsAsleep() -> Bool {
        CGDisplayIsAsleep(CGMainDisplayID()) != 0
    }

    public static func idleSeconds() -> Double {
        let anyInput = CGEventType(rawValue: UInt32.max)!
        return CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: anyInput)
    }

    public static func runCommand(_ path: String, _ arguments: [String]) -> CommandOutput {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let output = String(data: data, encoding: .utf8) ?? ""
            return CommandOutput(status: process.terminationStatus, output: output)
        } catch {
            return CommandOutput(status: -1, output: "Failed to launch \(path): \(error.localizedDescription)")
        }
    }

    public static func snapshot() -> SystemSnapshot {
        var errors: [String] = []

        func run(_ path: String, _ args: [String], label: String) -> String {
            let result = runCommand(path, args)
            if result.status != 0 {
                errors.append("\(label) exited \(result.status): \(result.output.trimmingCharacters(in: .whitespacesAndNewlines))")
            }
            return result.output
        }

        let liveRaw = run("/usr/bin/pmset", ["-g"], label: "pmset -g")
        let customRaw = run("/usr/bin/pmset", ["-g", "custom"], label: "pmset -g custom")
        let assertionsRaw = run("/usr/bin/pmset", ["-g", "assertions"], label: "pmset -g assertions")
        let statsRaw = run("/usr/bin/pmset", ["-g", "stats"], label: "pmset -g stats")
        let batteryRaw = run("/usr/bin/pmset", ["-g", "batt"], label: "pmset -g batt")
        let adapterRaw = run("/usr/bin/pmset", ["-g", "adapter"], label: "pmset -g adapter")
        let lidRaw = run("/usr/sbin/ioreg", ["-r", "-k", "AppleClamshellState", "-d", "4"], label: "ioreg lid")
        let rootRaw = run("/usr/sbin/ioreg", ["-n", "Root", "-d", "1", "-a"], label: "ioreg session")

        return SystemSnapshot(
            timestamp: Date(),
            power: powerInfo(),
            displayAsleep: displayIsAsleep(),
            idleSeconds: idleSeconds(),
            lid: parseLid(lidRaw),
            screen: parseScreen(rootRaw),
            liveSettings: PmsetParser.parseLive(liveRaw),
            customSettings: PmsetParser.parseCustom(customRaw),
            assertions: PmsetParser.parseAssertions(assertionsRaw),
            sleepStats: PmsetParser.parseStats(statsRaw),
            batteryText: PmsetParser.parseBatteryText(batteryRaw),
            adapterRaw: adapterRaw,
            rawLive: liveRaw,
            probeErrors: errors
        )
    }

    public static func parseLid(_ output: String) -> LidInfo {
        func boolValue(_ key: String) -> Bool? {
            let pattern = "\"\(NSRegularExpression.escapedPattern(for: key))\"\\s*=\\s*(Yes|No)"
            let regex = try! NSRegularExpression(pattern: pattern)
            let range = NSRange(output.startIndex..<output.endIndex, in: output)
            guard let match = regex.firstMatch(in: output, options: [], range: range),
                  let capture = Range(match.range(at: 1), in: output) else { return nil }
            return String(output[capture]) == "Yes"
        }
        return LidInfo(
            closed: boolValue("AppleClamshellState"),
            causesSleep: boolValue("AppleClamshellCausesSleep"),
            raw: output
        )
    }

    public static func parseScreen(_ output: String) -> ScreenInfo {
        let keyPattern = "<key>CGSSessionScreenIsLocked</key>\\s*(?:<true/>|<false/>)"
        let regex = try! NSRegularExpression(pattern: keyPattern)
        let range = NSRange(output.startIndex..<output.endIndex, in: output)
        guard let match = regex.firstMatch(in: output, options: [], range: range) else {
            // Observed unlocked sessions omit the key entirely.
            return ScreenInfo(locked: false, raw: output)
        }
        let text = String(output[Range(match.range, in: output)!])
        return ScreenInfo(locked: text.contains("<true/>"), raw: output)
    }
}
