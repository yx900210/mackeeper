import SwiftUI
import AppKit
import Combine
import MacKeeperCore

final class MacKeeperRuntime {
    static let shared = MacKeeperRuntime()
    let controller: KeepAwakeController
    let settingsModel: SettingsModel
    private let lidSleepManager = LidSleepManager()
    private var cancellables = Set<AnyCancellable>()
    private var recoveryCompleted = false

    private init() {
        let controller = KeepAwakeController()
        let settingsModel = SettingsModel(controller: controller)
        self.controller = controller
        self.settingsModel = settingsModel

        controller.$status
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.syncLidSleep() }
            }
            .store(in: &cancellables)
        settingsModel.$lidCloseAwake
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.syncLidSleep() }
            }
            .store(in: &cancellables)
    }

    func recoverLidSleep(_ completion: @escaping () -> Void) {
        lidSleepManager.recover { ok in
            DispatchQueue.main.async {
                if !ok {
                    self.settingsModel.lidCloseAwakeMessage = "未能恢复上次合盖休眠设置"
                }
                self.recoveryCompleted = true
                self.syncLidSleep()
                completion()
            }
        }
    }

    func stopForQuit() {
        controller.stopForQuit()
        lidSleepManager.restoreOnQuit()
    }

    private func syncLidSleep() {
        guard recoveryCompleted else { return }
        lidSleepManager.sync(
            active: controller.isActive,
            preferred: settingsModel.lidCloseAwake
        ) { [weak self] outcome in
            guard let self else { return }
            switch outcome {
            case .on, .preparedInactive:
                self.settingsModel.lidCloseAwakeMessage = nil
            case .off:
                break
            case .authorizationFailed:
                self.settingsModel.setLidCloseAwake(false)
                self.settingsModel.lidCloseAwakeMessage = "未完成管理员授权"
            case .enableFailed:
                self.settingsModel.setLidCloseAwake(false)
                self.settingsModel.lidCloseAwakeMessage = "启用合盖不休眠失败"
            case .restoreFailed:
                self.settingsModel.lidCloseAwakeMessage = "恢复合盖休眠失败，将在下次启动重试"
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if ProcessInfo.processInfo.environment["MACKEEPER_PANEL_PREVIEW"] == "1" {
            showPanelPreviewWindow()
        } else {
            showDiagnosticsWindow()
        }
        #endif

        MacKeeperRuntime.shared.recoverLidSleep {
            if UserDefaults.standard.bool(forKey: MacKeeperPreferenceKeys.activateOnLaunch) {
                MacKeeperRuntime.shared.controller.activate()
            }
        }
    }

    #if DEBUG
    private var diagnosticsWindow: NSWindow?
    private var panelPreviewWindow: NSWindow?

    func showPanelPreviewWindow() {
        if let existing = panelPreviewWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let controller = MacKeeperRuntime.shared.controller
        let hosting = NSHostingView(rootView: MenuBarView(controller: controller))
        let size = hosting.fittingSize
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: size.width, height: size.height),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = true
        window.contentView = hosting
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        panelPreviewWindow = window

        let timer = Timer(timeInterval: 0.15, repeats: true) { [weak window, weak hosting] _ in
            guard let window, let hosting else { return }
            let fitting = hosting.fittingSize
            let frame = window.frame
            if abs(fitting.height - frame.height) > 0.5 || abs(fitting.width - frame.width) > 0.5 {
                let top = frame.maxY
                window.setFrame(
                    NSRect(x: frame.minX, y: top - fitting.height, width: fitting.width, height: fitting.height),
                    display: true
                )
            }
        }
        RunLoop.main.add(timer, forMode: .common)
    }

    func showDiagnosticsWindow() {
        if let existing = diagnosticsWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let controller = MacKeeperRuntime.shared.controller
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 820, height: 720),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "MacKeeper 诊断"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: DiagnosticsView(controller: controller))
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        diagnosticsWindow = window
    }
    #endif

    func applicationWillTerminate(_ notification: Notification) {
        MacKeeperRuntime.shared.stopForQuit()
    }
}

@main
struct MacKeeperApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var controller = MacKeeperRuntime.shared.controller

    var body: some Scene {
        MenuBarExtra {
            MenuBarView(controller: controller)
        } label: {
            MenuBarIcon(controller: controller)
        }
        .menuBarExtraStyle(.window)
    }
}

struct MenuBarIcon: View {
    @ObservedObject var controller: KeepAwakeController
    @ObservedObject private var settingsModel = MacKeeperRuntime.shared.settingsModel

    private var label: String {
        if controller.isActive {
            return settingsModel.lidCloseAwake ? "MacKeeper：合盖模式" : "MacKeeper：普通模式"
        }
        return "MacKeeper：未激活"
    }

    private var batteryBelowThreshold: Bool {
        guard let percent = controller.power.percent else { return false }
        return percent < controller.thresholdPercent
    }

    var body: some View {
        Image(nsImage: controller.isActive
            ? (batteryBelowThreshold
                ? StatusIconImage.activeLowBattery
                : (settingsModel.lidCloseAwake ? StatusIconImage.activeLid : StatusIconImage.active))
            : (batteryBelowThreshold ? StatusIconImage.inactiveLowBattery : StatusIconImage.inactive))
            .renderingMode(.original)
            .accessibilityLabel(label)
            .help(label)
    }
}

enum StatusIconImage {
    static let active: NSImage = make(active: true, lidAwake: false, lowBattery: false)
    static let activeLid: NSImage = make(active: true, lidAwake: true, lowBattery: false)
    static let activeLowBattery: NSImage = make(active: true, lidAwake: false, lowBattery: true)
    static let inactive: NSImage = make(active: false, lidAwake: false, lowBattery: false)
    static let inactiveLowBattery: NSImage = make(active: false, lidAwake: false, lowBattery: true)

    private static func make(active: Bool, lidAwake: Bool, lowBattery: Bool) -> NSImage {
        let tint: NSColor
        if lowBattery {
            tint = NSColor(calibratedRed: 0.95, green: 0.40, blue: 0.38, alpha: 0.68)
        } else if !active {
            tint = NSColor.systemGray
        } else {
            tint = lidAwake ? NSColor.systemOrange : NSColor.systemGreen
        }
        let symbolName = active ? "bolt.fill" : "bolt.slash"
        let configuration = NSImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [tint]))
        let base = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil) ?? NSImage(size: NSSize(width: 18, height: 18))
        let image = base.withSymbolConfiguration(configuration) ?? base
        image.isTemplate = false
        return image
    }
}
