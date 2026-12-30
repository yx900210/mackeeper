import SwiftUI
import AppKit
import Combine
import ServiceManagement
import MacKeeperCore

final class SettingsModel: ObservableObject {
    @Published var thresholdPercent: Int
    @Published var activateOnLaunch: Bool
    @Published var launchAtLogin: Bool
    @Published var launchAtLoginMessage: String?

    private let controller: KeepAwakeController

    init(controller: KeepAwakeController) {
        self.controller = controller
        self.thresholdPercent = controller.thresholdPercent
        self.activateOnLaunch = UserDefaults.standard.bool(forKey: MacKeeperPreferenceKeys.activateOnLaunch)

        let status = SMAppService.mainApp.status
        self.launchAtLogin = status == .enabled
        if status == .requiresApproval {
            self.launchAtLoginMessage = "需要在“系统设置 > 登录项”中允许"
        }
    }

    func setThresholdPercent(_ value: Int) {
        let clamped = BatteryGuardConfig(thresholdPercent: value).thresholdPercent
        thresholdPercent = clamped
        controller.setThresholdPercent(clamped)
    }

    func setActivateOnLaunch(_ value: Bool) {
        activateOnLaunch = value
        UserDefaults.standard.set(value, forKey: MacKeeperPreferenceKeys.activateOnLaunch)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            let status = SMAppService.mainApp.status
            launchAtLogin = status == .enabled
            switch status {
            case .requiresApproval:
                launchAtLoginMessage = "需要在“系统设置 > 登录项”中允许"
            case .notFound:
                launchAtLoginMessage = "当前应用位置不支持注册登录项"
            default:
                launchAtLoginMessage = nil
            }
        } catch {
            launchAtLogin = SMAppService.mainApp.status == .enabled
            launchAtLoginMessage = error.localizedDescription
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("MacKeeper 设置")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(PanelPalette.primaryText)
                Spacer()
                SettingsCloseButton()
            }

            Rectangle()
                .fill(PanelPalette.hairline)
                .frame(height: 1)
                .padding(.vertical, 10)

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("电池下限阈值")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(PanelPalette.primaryText)
                    Spacer()
                    Text("\(model.thresholdPercent)%")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(PanelPalette.primaryText)
                        .monospacedDigit()
                }

                Slider(
                    value: Binding(
                        get: { Double(model.thresholdPercent) },
                        set: { model.setThresholdPercent(Int($0.rounded())) }
                    ),
                    in: 1...99,
                    step: 1
                )

                Text("电量降到该值时自动停用")
                    .font(.system(size: 11))
                    .foregroundStyle(PanelPalette.secondaryText)
            }

            Rectangle()
                .fill(PanelPalette.hairline)
                .frame(height: 1)
                .padding(.vertical, 10)

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("开机自启")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(PanelPalette.primaryText)
                    Spacer()
                    Toggle(
                        "",
                        isOn: Binding(
                            get: { model.launchAtLogin },
                            set: { model.setLaunchAtLogin($0) }
                        )
                    )
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .accessibilityLabel("开机自启")
                }

                if let message = model.launchAtLoginMessage {
                    Text(message)
                        .font(.system(size: 11))
                        .foregroundStyle(PanelPalette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack {
                    Text("启动时默认激活")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(PanelPalette.primaryText)
                    Spacer()
                    Toggle(
                        "",
                        isOn: Binding(
                            get: { model.activateOnLaunch },
                            set: { model.setActivateOnLaunch($0) }
                        )
                    )
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .accessibilityLabel("启动时默认激活")
                }
            }
        }
        .padding(18)
        .frame(width: 340)
        .background(GlassPanelBackground())
        .environment(\.colorScheme, .light)
    }
}

struct SettingsCloseButton: View {
    @State private var hovering = false

    var body: some View {
        Button {
            if let key = NSApp.keyWindow, key.title == "MacKeeper 设置" {
                key.close()
            } else {
                NSApp.windows.first(where: { $0.title == "MacKeeper 设置" })?.close()
            }
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(PanelPalette.secondaryText.opacity(hovering ? 1.25 : 0.9))
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color.black.opacity(hovering ? 0.06 : 0)))
                .overlay(Circle().stroke(Color.black.opacity(hovering ? 0.08 : 0), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .help("关闭设置")
        .accessibilityLabel("关闭设置")
    }
}
