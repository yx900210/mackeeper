import Foundation

public enum PowerSettingsSection: String, Equatable, Sendable {
    case battery = "Battery Power"
    case ac = "AC Power"
}

public struct PmsetCustom: Equatable, Sendable {
    public let battery: [String: String]
    public let ac: [String: String]
    public let raw: String

    public init(battery: [String: String], ac: [String: String], raw: String) {
        self.battery = battery
        self.ac = ac
        self.raw = raw
    }

    public func settings(for section: PowerSettingsSection) -> [String: String] {
        section == .battery ? battery : ac
    }

    public func intValue(_ key: String, in section: PowerSettingsSection) -> Int? {
        guard let rawValue = settings(for: section)[key] else { return nil }
        return Int(rawValue)
    }
}

public struct AssertionOwner: Hashable, Sendable {
    public let pid: Int
    public let process: String
    public let type: String
    public let name: String
    public let rawLine: String

    public init(pid: Int, process: String, type: String, name: String, rawLine: String) {
        self.pid = pid
        self.process = process
        self.type = type
        self.name = name
        self.rawLine = rawLine
    }
}

public struct AssertionSnapshot: Equatable, Sendable {
    public let counts: [String: Int]
    public let owners: [AssertionOwner]
    public let raw: String

    public init(counts: [String: Int], owners: [AssertionOwner], raw: String) {
        self.counts = counts
        self.owners = owners
        self.raw = raw
    }

    public func count(_ type: String) -> Int {
        counts[type] ?? 0
    }

    public func owners(matching substring: String) -> [AssertionOwner] {
        owners.filter { $0.name.localizedCaseInsensitiveContains(substring) }
    }
}

public struct SleepStats: Equatable, Sendable {
    public let sleepCount: Int?
    public let darkWakeCount: Int?
    public let userWakeCount: Int?
    public let raw: String

    public init(sleepCount: Int?, darkWakeCount: Int?, userWakeCount: Int?, raw: String) {
        self.sleepCount = sleepCount
        self.darkWakeCount = darkWakeCount
        self.userWakeCount = userWakeCount
        self.raw = raw
    }
}

public struct BatteryTextInfo: Equatable, Sendable {
    public let source: String?
    public let percent: Int?
    public let state: String?
    public let remaining: String?
    public let raw: String

    public init(source: String?, percent: Int?, state: String?, remaining: String?, raw: String) {
        self.source = source
        self.percent = percent
        self.state = state
        self.remaining = remaining
        self.raw = raw
    }
}

public enum PmsetParser {
    private static let assertionCountRegex = try! NSRegularExpression(
        pattern: "^\\s*([A-Za-z][A-Za-z0-9]*)\\s+(\\d+)\\s*$"
    )
    private static let assertionOwnerRegex = try! NSRegularExpression(
        pattern: "^\\s*pid\\s+(\\d+)\\(([^)]*)\\):.*?\\s([A-Za-z][A-Za-z0-9]*)\\s+named:\\s+\"([^\"]*)\""
    )
    private static let sleepCountRegex = try! NSRegularExpression(pattern: "Sleep Count:\\s*(\\d+)")
    private static let darkWakeRegex = try! NSRegularExpression(pattern: "Dark Wake Count:\\s*(\\d+)")
    private static let userWakeRegex = try! NSRegularExpression(pattern: "User Wake Count:\\s*(\\d+)")
    private static let batterySourceRegex = try! NSRegularExpression(pattern: "Now drawing from '([^']+)'")
    private static let batteryPercentRegex = try! NSRegularExpression(pattern: "(\\d+)%")
    private static let batteryStateRegex = try! NSRegularExpression(pattern: "\\d+%;\\s*(\\w+)")
    private static let batteryRemainingRegex = try! NSRegularExpression(pattern: "(\\d+:\\d+) remaining")

    public static func parseLive(_ output: String) -> [String: String] {
        var values: [String: String] = [:]
        var inUse = false
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            if line == "Currently in use:" {
                inUse = true
                continue
            }
            guard inUse, !line.isEmpty else { continue }
            guard let (key, value) = splitKeyValue(line) else { continue }
            values[key] = value
        }
        return values
    }

    public static func parseCustom(_ output: String) -> PmsetCustom {
        var battery: [String: String] = [:]
        var ac: [String: String] = [:]
        var current: PowerSettingsSection?

        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line == "Battery Power:" {
                current = .battery
                continue
            }
            if line == "AC Power:" {
                current = .ac
                continue
            }
            guard let section = current, let (key, value) = splitKeyValue(line) else { continue }
            if section == .battery {
                battery[key] = value
            } else {
                ac[key] = value
            }
        }
        return PmsetCustom(battery: battery, ac: ac, raw: output)
    }

    /// pmset keys are mostly single tokens, with the notable multi-word key
    /// "Sleep On Power Button". Values may contain spaces (paths, explanations).
    private static func splitKeyValue(_ line: String) -> (String, String)? {
        let multiWordKeys = ["Sleep On Power Button"]
        for key in multiWordKeys where line.hasPrefix(key + " ") {
            let value = String(line.dropFirst(key.count)).trimmingCharacters(in: .whitespaces)
            return (key, value)
        }
        guard let splitIndex = line.firstIndex(where: { $0.isWhitespace }) else { return nil }
        let key = String(line[..<splitIndex]).trimmingCharacters(in: .whitespaces)
        let value = String(line[splitIndex...]).trimmingCharacters(in: .whitespaces)
        return (key, value)
    }

    public static func parseAssertions(_ output: String) -> AssertionSnapshot {
        var counts: [String: Int] = [:]
        var owners: [AssertionOwner] = []
        var inOwnerSection = false

        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            if line.contains("Listed by owning process:") {
                inOwnerSection = true
                continue
            }
            if line.contains("No kernel assertions.") || line.contains("Assertion status system-wide:") {
                continue
            }

            if inOwnerSection {
                let nsRange = NSRange(line.startIndex..<line.endIndex, in: line)
                if let match = assertionOwnerRegex.firstMatch(in: line, options: [], range: nsRange),
                   let pidRange = Range(match.range(at: 1), in: line),
                   let processRange = Range(match.range(at: 2), in: line),
                   let typeRange = Range(match.range(at: 3), in: line),
                   let nameRange = Range(match.range(at: 4), in: line),
                   let pid = Int(line[pidRange]) {
                    owners.append(
                        AssertionOwner(
                            pid: pid,
                            process: String(line[processRange]),
                            type: String(line[typeRange]),
                            name: String(line[nameRange]),
                            rawLine: line.trimmingCharacters(in: .whitespaces)
                        )
                    )
                }
            } else if let match = assertionCountRegex.firstMatch(in: line, options: [], range: NSRange(line.startIndex..<line.endIndex, in: line)),
                      let nameRange = Range(match.range(at: 1), in: line),
                      let countRange = Range(match.range(at: 2), in: line),
                      let count = Int(line[countRange]) {
                counts[String(line[nameRange])] = count
            }
        }
        return AssertionSnapshot(counts: counts, owners: owners, raw: output)
    }

    public static func parseStats(_ output: String) -> SleepStats {
        func extract(_ regex: NSRegularExpression) -> Int? {
            let nsRange = NSRange(output.startIndex..<output.endIndex, in: output)
            guard let match = regex.firstMatch(in: output, options: [], range: nsRange),
                  let range = Range(match.range(at: 1), in: output) else { return nil }
            return Int(output[range])
        }
        return SleepStats(
            sleepCount: extract(sleepCountRegex),
            darkWakeCount: extract(darkWakeRegex),
            userWakeCount: extract(userWakeRegex),
            raw: output
        )
    }

    public static func parseBatteryText(_ output: String) -> BatteryTextInfo {
        func firstCapture(_ regex: NSRegularExpression) -> String? {
            let nsRange = NSRange(output.startIndex..<output.endIndex, in: output)
            guard let match = regex.firstMatch(in: output, options: [], range: nsRange),
                  match.numberOfRanges > 1,
                  let range = Range(match.range(at: 1), in: output) else { return nil }
            return String(output[range])
        }
        return BatteryTextInfo(
            source: firstCapture(batterySourceRegex),
            percent: firstCapture(batteryPercentRegex).flatMap { Int($0) },
            state: firstCapture(batteryStateRegex),
            remaining: firstCapture(batteryRemainingRegex),
            raw: output
        )
    }
}
