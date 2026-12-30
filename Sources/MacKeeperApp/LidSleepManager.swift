import Foundation
import AppKit
import Darwin
import IOKit
import IOKit.pwr_mgt
import MacKeeperCore

/// Serializes administrator prompts and brings the menu-bar app forward so
/// SecurityAgent's password dialog appears in front of other apps.
enum AdminShell {
    private static let promptLock = NSLock()
    private static var prompting = false

    static func runSync(_ command: String, prompt: String) -> Bool {
        promptLock.lock()
        if prompting {
            promptLock.unlock()
            return false
        }
        prompting = true
        promptLock.unlock()
        defer {
            promptLock.lock()
            prompting = false
            promptLock.unlock()
        }

        bringAppToFront()
        let source = "do shell script \(appleScriptString(command)) with administrator privileges with prompt \(appleScriptString(prompt))"
        return CommandRunner.run("/usr/bin/osascript", ["-e", source]).status == 0
    }

    private static func bringAppToFront() {
        if Thread.isMainThread {
            NSApp.activate(ignoringOtherApps: true)
        } else {
            DispatchQueue.main.sync {
                NSApp.activate(ignoringOtherApps: true)
            }
        }
        Thread.sleep(forTimeInterval: 0.12)
    }

    private static func appleScriptString(_ value: String) -> String {
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }
}

enum SudoersSupport {
    private static let sleepDisabledRegex = try! NSRegularExpression(pattern: "SleepDisabled\\s+1")

    static func sleepDisabled(inPmsetOutput output: String) -> Bool {
        let range = NSRange(output.startIndex..<output.endIndex, in: output)
        return sleepDisabledRegex.firstMatch(in: output, options: [], range: range) != nil
    }

    /// Reads IOPMrootDomain's SleepDisabled property without spawning pmset.
    private static func nativeSleepDisabled() -> Bool? {
        let service = IOServiceGetMatchingService(
            kIOMainPortDefault,
            IOServiceMatching("IOPMrootDomain")
        )
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard let raw = IORegistryEntryCreateCFProperty(
            service,
            "SleepDisabled" as CFString,
            kCFAllocatorDefault,
            0
        )?.takeRetainedValue() else { return nil }
        if let value = raw as? Bool { return value }
        if let number = raw as? NSNumber { return number.boolValue }
        return nil
    }

    /// Native IORegistry read first; falls back to read-only pmset -g when unavailable.
    static func currentSleepDisabled() -> Bool? {
        if let native = nativeSleepDisabled() { return native }
        let report = CommandRunner.run("/usr/bin/pmset", ["-g"])
        guard report.status == 0 else { return nil }
        return sleepDisabled(inPmsetOutput: report.output)
    }

    /// NOPASSWD rule granted by uid, limited to exactly the two pmset commands
    /// needed for closed-lid operation. A uid cannot be interpreted as sudoers
    /// or shell metacharacters.
    static func clamshellRule(uid: uid_t) -> String {
        "#\(uid) ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 1, /usr/bin/pmset -a disablesleep 0"
    }
}

/// Installs a narrow passwordless sudoers rule once, then uses `sudo -n` for
/// every subsequent enable/disable. `isConfigured` proves the rule by actually
/// running the no-op current-state command rather than merely checking a file.
enum Sudoers {
    static let rulePath = "/etc/sudoers.d/mackeeper-clamshell"

    static func isConfigured() -> Bool {
        guard let currentlyDisabled = SudoersSupport.currentSleepDisabled() else { return false }
        return pmsetDisableSleep(currentlyDisabled)
    }

    static func installSync(prompt: String) -> Bool {
        let rule = SudoersSupport.clamshellRule(uid: getuid())
        let command = "mkdir -p /etc/sudoers.d && chmod 0755 /etc/sudoers.d && echo '\(rule)' > \(rulePath) && chmod 0440 \(rulePath) && /usr/sbin/visudo -c -f \(rulePath) || { rm -f \(rulePath); exit 1; }"
        let ok = AdminShell.runSync(command, prompt: prompt)
        return ok && isConfigured()
    }

    /// Passwordless write; returns false silently when the rule is absent.
    static func pmsetDisableSleep(_ on: Bool) -> Bool {
        let result = CommandRunner.run("/usr/bin/sudo", ["-n", "/usr/bin/pmset", "-a", "disablesleep", on ? "1" : "0"])
        return result.status == 0
    }

    static func restoreWithAuthorization(prompt: String) -> Bool {
        AdminShell.runSync("/usr/bin/pmset -a disablesleep 0", prompt: prompt)
    }
}

enum LidSyncOutcome: Equatable {
    case on
    case preparedInactive
    case off
    case authorizationFailed
    case enableFailed
    case restoreFailed
}

final class LidSleepManager {
    private let sleepQueue = DispatchQueue(label: "com.yx.mackeeper.lid-sleep-state")
    private let authQueue = DispatchQueue(label: "com.yx.mackeeper.lid-sleep-auth", attributes: .concurrent)
    private var generation = 0
    private var configured = false
    private var enabled = false
    private var terminating = false
    private var reapplyTimer: DispatchSourceTimer?

    private var recoveryMarker: Bool {
        UserDefaults.standard.bool(forKey: MacKeeperPreferenceKeys.sleepDisabledRecovery)
    }

    /// Called on the main thread when activation state or the lid-awake
    /// preference changes. Stale completions are ignored by generation.
    func sync(active: Bool, preferred: Bool, completion: @escaping (LidSyncOutcome) -> Void) {
        generation += 1
        let gen = generation

        if preferred {
            if configured {
                enable(active: active, gen: gen, completion: completion)
                return
            }
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let self else { return }
                if Sudoers.isConfigured() {
                    DispatchQueue.main.async {
                        guard gen == self.generation, !self.terminating else { return }
                        self.configured = true
                        self.enable(active: active, gen: gen, completion: completion)
                    }
                } else {
                    self.authQueue.async {
                        let ok = Sudoers.installSync(prompt: "MacKeeper 需要一次管理员授权，安装仅允许 pmset -a disablesleep 0/1 的免密规则")
                        DispatchQueue.main.async {
                            guard gen == self.generation, !self.terminating else { return }
                            if ok {
                                self.configured = true
                                self.enable(active: active, gen: gen, completion: completion)
                            } else {
                                completion(.authorizationFailed)
                            }
                        }
                    }
                }
            }
        } else {
            restore(active: active, gen: gen, completion: completion)
        }
    }

    private func enable(active: Bool, gen: Int, completion: @escaping (LidSyncOutcome) -> Void) {
        guard active else {
            restore(active: false, gen: gen) { outcome in
                completion(outcome == .off ? .preparedInactive : outcome)
            }
            return
        }
        sleepQueue.async { [weak self] in
            guard let self else { return }
            // Persist intent before writing so crash/quit recovery can undo it.
            UserDefaults.standard.set(true, forKey: MacKeeperPreferenceKeys.sleepDisabledRecovery)
            let ok = Sudoers.pmsetDisableSleep(true)
            DispatchQueue.main.async {
                guard gen == self.generation, !self.terminating else { return }
                if ok {
                    self.enabled = true
                    self.startReapplyTimer()
                    completion(.on)
                } else {
                    self.enabled = false
                    self.configured = false
                    if SudoersSupport.currentSleepDisabled() == false {
                        UserDefaults.standard.set(false, forKey: MacKeeperPreferenceKeys.sleepDisabledRecovery)
                    }
                    completion(.enableFailed)
                }
            }
        }
    }

    private func restore(active: Bool, gen: Int, completion: @escaping (LidSyncOutcome) -> Void) {
        stopReapplyTimer()
        enabled = false
        sleepQueue.async { [weak self] in
            guard let self else { return }
            let currentlyDisabled = SudoersSupport.currentSleepDisabled()
            if currentlyDisabled == false {
                UserDefaults.standard.set(false, forKey: MacKeeperPreferenceKeys.sleepDisabledRecovery)
                DispatchQueue.main.async {
                    guard gen == self.generation else { return }
                    self.enabled = false
                    completion(.off)
                }
                return
            }

            if Sudoers.pmsetDisableSleep(false) {
                UserDefaults.standard.set(false, forKey: MacKeeperPreferenceKeys.sleepDisabledRecovery)
                if !active { self.sleepIfLidClosed() }
                DispatchQueue.main.async {
                    guard gen == self.generation else { return }
                    self.enabled = false
                    completion(.off)
                }
            } else {
                self.authQueue.async {
                    let restored = Sudoers.restoreWithAuthorization(prompt: "MacKeeper 恢复合盖休眠")
                    DispatchQueue.main.async {
                        guard gen == self.generation else { return }
                        if restored {
                            UserDefaults.standard.set(false, forKey: MacKeeperPreferenceKeys.sleepDisabledRecovery)
                            self.enabled = false
                            if !active { self.sleepQueue.async { self.sleepIfLidClosed() } }
                            completion(.off)
                        } else {
                            completion(.restoreFailed)
                        }
                    }
                }
            }
        }
    }

    /// Launch recovery for an override left behind by an unexpected exit.
    func recover(completion: @escaping (Bool) -> Void) {
        guard recoveryMarker else {
            DispatchQueue.main.async { completion(true) }
            return
        }
        sleepQueue.async { [weak self] in
            guard let self else { return }
            if SudoersSupport.currentSleepDisabled() == false {
                UserDefaults.standard.set(false, forKey: MacKeeperPreferenceKeys.sleepDisabledRecovery)
                DispatchQueue.main.async { completion(true) }
                return
            }
            if Sudoers.pmsetDisableSleep(false) {
                UserDefaults.standard.set(false, forKey: MacKeeperPreferenceKeys.sleepDisabledRecovery)
                DispatchQueue.main.async { completion(true) }
                return
            }
            self.authQueue.async {
                let ok = Sudoers.restoreWithAuthorization(prompt: "MacKeeper 恢复上次异常退出遗留的合盖休眠设置")
                DispatchQueue.main.async {
                    if ok {
                        UserDefaults.standard.set(false, forKey: MacKeeperPreferenceKeys.sleepDisabledRecovery)
                    }
                    completion(ok)
                }
            }
        }
    }

    /// Synchronous cleanup used on graceful termination. Passwordless path
    /// drains pending native writes without waiting for an authorization prompt.
    func restoreOnQuit() {
        stopReapplyTimer()
        terminating = true
        sleepQueue.sync {
            let currentlyDisabled = SudoersSupport.currentSleepDisabled()
            if currentlyDisabled == false {
                UserDefaults.standard.set(false, forKey: MacKeeperPreferenceKeys.sleepDisabledRecovery)
                enabled = false
                return
            }
            if currentlyDisabled == true || recoveryMarker, Sudoers.pmsetDisableSleep(false) {
                UserDefaults.standard.set(false, forKey: MacKeeperPreferenceKeys.sleepDisabledRecovery)
                enabled = false
                sleepIfLidClosed()
            }
        }
    }

    /// Clearing disablesleep does not make macOS re-evaluate an already-closed
    /// lid. Request the sleep that closing the lid would have caused; powerd
    /// may refuse briefly while propagating the cleared flag, so retry.
    private func startReapplyTimer() {
        stopReapplyTimer()
        let timer = DispatchSource.makeTimerSource(queue: sleepQueue)
        timer.schedule(deadline: .now() + 0.5, repeating: 0.5, leeway: .milliseconds(100))
        timer.setEventHandler { [weak self] in
            guard let self, self.enabled, !self.terminating else { return }
            if SudoersSupport.currentSleepDisabled() == false {
                _ = Sudoers.pmsetDisableSleep(true)
            }
        }
        timer.resume()
        reapplyTimer = timer
    }

    private func stopReapplyTimer() {
        reapplyTimer?.cancel()
        reapplyTimer = nil
    }

    private func sleepIfLidClosed() {
        let lidRaw = CommandRunner.run("/usr/sbin/ioreg", ["-r", "-k", "AppleClamshellState", "-d", "4"]).output
        guard SystemProbe.parseLid(lidRaw).closed == true else { return }
        let rootDomain = IOPMFindPowerManagement(kIOMainPortDefault)
        guard rootDomain != 0 else { return }
        defer { IOServiceClose(rootDomain) }
        for _ in 0..<10 {
            if IOPMSleepSystem(rootDomain) == kIOReturnSuccess { return }
            Thread.sleep(forTimeInterval: 0.5)
        }
    }
}
