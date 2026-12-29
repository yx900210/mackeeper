import Foundation

public struct BatteryGuardConfig: Equatable, Sendable {
    public let thresholdPercent: Int

    public init(thresholdPercent: Int = 15) {
        self.thresholdPercent = max(1, min(99, thresholdPercent))
    }
}

public enum ActivationDecision: Equatable, Sendable {
    case allow
    case refuseLowBattery(percent: Int?)
}

public enum AutoStopDecision: Equatable, Sendable {
    case keepRunning
    case stopLowBattery(percent: Int?)
}

public enum BatteryGuard {
    /// AC power and charging are unlimited. On battery while discharging,
    /// activation is refused at or below the threshold. Unknown percentage on
    /// battery is treated conservatively as low.
    public static func activationDecision(
        power: PowerInfo,
        config: BatteryGuardConfig
    ) -> ActivationDecision {
        guard power.onBattery, !(power.isCharging ?? false) else { return .allow }
        if let percent = power.percent {
            return percent <= config.thresholdPercent ? .refuseLowBattery(percent: percent) : .allow
        }
        return .refuseLowBattery(percent: nil)
    }

    /// An active session is stopped when battery power is discharging and the
    /// percentage reaches the threshold. AC or charging never auto-stops.
    public static func autoStopDecision(
        power: PowerInfo,
        config: BatteryGuardConfig
    ) -> AutoStopDecision {
        guard power.onBattery, !(power.isCharging ?? false) else { return .keepRunning }
        if let percent = power.percent {
            return percent <= config.thresholdPercent ? .stopLowBattery(percent: percent) : .keepRunning
        }
        return .stopLowBattery(percent: nil)
    }
}
