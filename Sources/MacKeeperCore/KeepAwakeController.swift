import Foundation
import Combine

public enum AwakeStatus: Equatable, Sendable {
    case inactive
    case active
    case refusedLowBattery(percent: Int?)
    case autoStoppedLowBattery(percent: Int?)
}

public struct LogEntry: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let date: Date
    public let message: String

    public init(id: UUID = UUID(), date: Date = Date(), message: String) {
        self.id = id
        self.date = date
        self.message = message
    }
}

public enum MacKeeperPreferenceKeys {
    public static let thresholdPercent = "thresholdPercent"
    public static let activateOnLaunch = "activateOnLaunch"
    public static let keepAwakeWhenLidClosed = "keepAwakeWhenLidClosed"
    public static let sleepDisabledRecovery = "sleepDisabledRecovery"
}

/// Unified keep-awake state machine.
///
/// Runtime work is limited to IOKit assertions, one user-activity declaration
/// when needed, and native IOPS battery monitoring. pmset is never written.
public final class KeepAwakeController: ObservableObject {
    @Published public private(set) var status: AwakeStatus = .inactive
    @Published public private(set) var power: PowerInfo = SystemProbe.powerInfo()
    @Published public private(set) var thresholdPercent: Int
    @Published public private(set) var startedAt: Date?
    @Published public private(set) var lastCheckAt: Date = Date()
    @Published public private(set) var lastError: String?
    @Published public private(set) var logEntries: [LogEntry] = []

    #if DEBUG
    @Published public private(set) var diagnosticsSnapshot: SystemSnapshot?
    #endif

    private let assertions = AssertionController()
    private var batteryTimer: Timer?
    private let monitorInterval: TimeInterval = 2.0

    public init() {
        var threshold = 15
        let stored = UserDefaults.standard.integer(forKey: MacKeeperPreferenceKeys.thresholdPercent)
        if (1...99).contains(stored) {
            threshold = stored
        }
        #if DEBUG
        if let raw = ProcessInfo.processInfo.environment["MACKEEPER_THRESHOLD"],
           let override = Int(raw) {
            threshold = override
        }
        #endif
        thresholdPercent = BatteryGuardConfig(thresholdPercent: threshold).thresholdPercent
    }

    deinit {
        batteryTimer?.invalidate()
        assertions.releaseAll()
    }

    public var isActive: Bool {
        status == .active
    }

    public var heldAssertions: [HeldAssertion] {
        assertions.heldAssertions
    }

    public var activeDuration: TimeInterval? {
        guard isActive, let startedAt else { return nil }
        return Date().timeIntervalSince(startedAt)
    }

    public var statusTitle: String {
        switch status {
        case .inactive:
            return "未激活"
        case .active:
            return "已激活"
        case .refusedLowBattery:
            return "电量不足，未激活"
        case .autoStoppedLowBattery:
            return "电量不足，已停用"
        }
    }

    public var statusDetail: String {
        switch status {
        case .inactive:
            return "系统按原有定时器运行"
        case .active:
            return "显示器与系统空闲休眠均被断言阻止"
        case .refusedLowBattery(let percent):
            if let percent {
                return "电池 \(percent)%（阈值 \(thresholdPercent)%），请插电后再开启"
            }
            return "电量未知且未充电，请插电后再开启"
        case .autoStoppedLowBattery(let percent):
            if let percent {
                return "电池已降至 \(percent)%，请插电后再开启"
            }
            return "电量未知且未充电，已自动关闭；请插电"
        }
    }

    public var powerLine: String {
        let source = power.onAC ? "插电" : (power.onBattery ? "电池" : "电源未知")
        let percent = power.percent.map { "\($0)%" } ?? "电量未知"
        let charging: String
        if power.onAC || power.isCharging == true {
            charging = power.isCharging == true ? "充电中" : "已接电源"
        } else {
            charging = "放电中"
        }
        return "\(source) · \(percent) · \(charging)"
    }

    @discardableResult
    public func toggle() -> Bool {
        if isActive {
            deactivate(reason: "手动关闭")
            return false
        }
        return activate()
    }

    @discardableResult
    public func activate() -> Bool {
        let currentPower = SystemProbe.powerInfo()
        power = currentPower
        lastCheckAt = Date()

        switch BatteryGuard.activationDecision(power: currentPower, config: config) {
        case .refuseLowBattery(let percent):
            assertions.releaseAll()
            status = .refusedLowBattery(percent: percent)
            lastError = nil
            appendLog("激活被拒绝：电池 \(percent.map { "\($0)%" } ?? "电量未知")，阈值 \(thresholdPercent)%")
            return false
        case .allow:
            break
        }

        if SystemProbe.displayIsAsleep() {
            switch assertions.declareUserActivity() {
            case .success(let assertion):
                appendLog("点亮显示器：UserIsActive id=\(assertion.id)")
            case .failure(let failure):
                assertions.releaseAll()
                status = .inactive
                lastError = failure.description
                appendLog("激活失败：\(failure.description)")
                return false
            }
        }

        switch assertions.acquireKeepAwake() {
        case .success(let held):
            startedAt = Date()
            lastError = nil
            status = .active
            appendLog("已激活：\(held.map { "\($0.kind.rawValue) id=\($0.id)" }.joined(separator: ", "))")
            startBatteryMonitor()
            refreshDiagnosticsIfDebug()
            return true
        case .failure(let failure):
            assertions.releaseAll()
            startedAt = nil
            status = .inactive
            lastError = failure.description
            appendLog("激活失败：\(failure.description)")
            return false
        }
    }

    /// Updates the battery lower threshold at runtime and persists it in
    /// UserDefaults. If currently active and the battery is already at or
    /// below the new threshold, the battery check stops the session.
    public func setThresholdPercent(_ percent: Int) {
        let clamped = BatteryGuardConfig(thresholdPercent: percent).thresholdPercent
        thresholdPercent = clamped
        UserDefaults.standard.set(clamped, forKey: MacKeeperPreferenceKeys.thresholdPercent)
        appendLog("电池下限阈值调整为 \(clamped)%")
        if isActive {
            checkBattery()
        }
    }

    public func deactivate(reason: String) {
        stopBatteryMonitor()
        let released = assertions.releaseAll()
        startedAt = nil
        status = .inactive
        if !released {
            lastError = "释放断言时 IOKit 返回失败"
        }
        appendLog("已停用：\(reason)\(released ? "" : "（释放断言失败）")")
        refreshDiagnosticsIfDebug()
    }

    /// Synchronous cleanup used by the app delegate on termination.
    public func stopForQuit() {
        stopBatteryMonitor()
        assertions.releaseAll()
        startedAt = nil
        status = .inactive
    }

    /// Called by the battery monitor timer on the main run loop.
    public func checkBattery() {
        let currentPower = SystemProbe.powerInfo()
        power = currentPower
        lastCheckAt = Date()

        guard isActive else { return }

        switch BatteryGuard.autoStopDecision(power: currentPower, config: config) {
        case .keepRunning:
            return
        case .stopLowBattery(let percent):
            stopBatteryMonitor()
            let released = assertions.releaseAll()
            startedAt = nil
            status = .autoStoppedLowBattery(percent: percent)
            if !released {
                lastError = "自动停用时释放断言失败"
            }
            appendLog("电量阈值自动停用：电池 \(percent.map { "\($0)%" } ?? "电量未知")，阈值 \(thresholdPercent)%")
            refreshDiagnosticsIfDebug()
        }
    }

    private func refreshDiagnosticsIfDebug() {
        #if DEBUG
        refreshDiagnostics()
        #endif
    }

    #if DEBUG
    /// Debug-only: lowers the threshold to the current battery percentage so
    /// the next battery check simulates crossing the threshold without waiting
    /// for a real discharge.
    public func simulateThresholdCrossing() {
        guard let percent = power.percent else { return }
        thresholdPercent = BatteryGuardConfig(thresholdPercent: percent).thresholdPercent
        appendLog("调试模拟跨阈值：阈值临时设为 \(thresholdPercent)%")
        checkBattery()
    }

    public func refreshDiagnostics() {
        let snapshot = SystemProbe.snapshot()
        diagnosticsSnapshot = snapshot
        power = snapshot.power
        lastCheckAt = snapshot.timestamp
        if !snapshot.probeErrors.isEmpty {
            lastError = snapshot.probeErrors.joined(separator: "; ")
        }
    }
    #endif

    private var config: BatteryGuardConfig {
        BatteryGuardConfig(thresholdPercent: thresholdPercent)
    }

    private func startBatteryMonitor() {
        stopBatteryMonitor()
        let timer = Timer(timeInterval: monitorInterval, repeats: true) { [weak self] _ in
            self?.checkBattery()
        }
        RunLoop.main.add(timer, forMode: .common)
        batteryTimer = timer
    }

    private func stopBatteryMonitor() {
        batteryTimer?.invalidate()
        batteryTimer = nil
    }

    private func appendLog(_ message: String) {
        #if DEBUG
        logEntries.append(LogEntry(message: message))
        if logEntries.count > 200 {
            logEntries.removeFirst(logEntries.count - 200)
        }
        #endif
    }
}
