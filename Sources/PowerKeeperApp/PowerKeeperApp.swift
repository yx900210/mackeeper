import SwiftUI
import AppKit
import PowerKeeperCore

final class PowerKeeperRuntime {
    static let shared = PowerKeeperRuntime()
    let controller = KeepAwakeController()
    private init() {}
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    #if DEBUG
    private var diagnosticsWindow: NSWindow?
    private var panelPreviewWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if ProcessInfo.processInfo.environment["POWERKEEPER_PANEL_PREVIEW"] == "1" {
            showPanelPreviewWindow()
        } else {
            showDiagnosticsWindow()
        }
    }

    func showPanelPreviewWindow() {
        if let existing = panelPreviewWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let controller = PowerKeeperRuntime.shared.controller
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
    }

    func showDiagnosticsWindow() {
        if let existing = diagnosticsWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let controller = PowerKeeperRuntime.shared.controller
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 820, height: 720),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "PowerKeeper 诊断"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: DiagnosticsView(controller: controller))
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        diagnosticsWindow = window
    }
    #endif

    func applicationWillTerminate(_ notification: Notification) {
        PowerKeeperRuntime.shared.controller.stopForQuit()
    }
}

@main
struct PowerKeeperApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var controller = PowerKeeperRuntime.shared.controller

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

    var body: some View {
        Image(nsImage: controller.isActive ? StatusIconImage.active : StatusIconImage.inactive)
            .renderingMode(.original)
            .accessibilityLabel(controller.isActive ? "PowerKeeper：已激活" : "PowerKeeper：未激活")
            .help(controller.isActive ? "PowerKeeper：已激活" : "PowerKeeper：未激活")
    }
}

enum StatusIconImage {
    static let active: NSImage = make(active: true)
    static let inactive: NSImage = make(active: false)

    private static func make(active: Bool) -> NSImage {
        let tint = active ? NSColor.systemGreen : NSColor.systemGray
        let symbolName = active ? "bolt.fill" : "bolt.slash"
        let configuration = NSImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [tint]))
        let base = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil) ?? NSImage(size: NSSize(width: 18, height: 18))
        let image = base.withSymbolConfiguration(configuration) ?? base
        image.isTemplate = false
        return image
    }
}
