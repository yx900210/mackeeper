import SwiftUI
import Combine
import ServiceManagement
import MacKeeperCore

final class SettingsModel: ObservableObject {
    @Published var thresholdPercent: Int
    @Published var activateOnLaunch: Bool
    @Published var launchAtLogin: Bool
    @Published var launchAtLoginMessage: String?
    @Published var lidCloseAwake: Bool
    @Published var lidCloseAwakeMessage: String?

    private let controller: KeepAwakeController

    init(controller: KeepAwakeController) {
        self.controller = controller
        self.thresholdPercent = controller.thresholdPercent
        self.activateOnLaunch = UserDefaults.standard.bool(forKey: MacKeeperPreferenceKeys.activateOnLaunch)
        self.lidCloseAwake = UserDefaults.standard.bool(forKey: MacKeeperPreferenceKeys.keepAwakeWhenLidClosed)

        let status = SMAppService.mainApp.status
        self.launchAtLogin = status == .enabled
        if status == .requiresApproval {
            self.launchAtLoginMessage = "需要在“系统设置 > 登录项”中允许"
        }
    }

    func setLidCloseAwake(_ value: Bool) {
        lidCloseAwakeMessage = nil
        lidCloseAwake = value
        UserDefaults.standard.set(value, forKey: MacKeeperPreferenceKeys.keepAwakeWhenLidClosed)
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

struct SettingsDrawer: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("电池下限阈值")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(PanelPalette.secondaryText)
                    Spacer()
                    Text("\(model.thresholdPercent)%")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PanelPalette.primaryText)
                        .monospacedDigit()
                }

                CompactThresholdSlider(
                    threshold: Binding(
                        get: { model.thresholdPercent },
                        set: { model.setThresholdPercent($0) }
                    )
                )
            }

            Rectangle()
                .fill(PanelPalette.hairline)
                .frame(height: 1)
                .padding(.vertical, 5)

            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("开机自启动")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(PanelPalette.secondaryText)
                    Spacer()
                    CompactSwitch(
                        isOn: model.launchAtLogin,
                        label: "开机自启动"
                    ) { model.setLaunchAtLogin($0) }
                }

                if let message = model.launchAtLoginMessage {
                    Text(message)
                        .font(.system(size: 12))
                        .foregroundStyle(PanelPalette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack {
                    Text("启动时激活")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(PanelPalette.secondaryText)
                    Spacer()
                    CompactSwitch(
                        isOn: model.activateOnLaunch,
                        label: "启动时激活"
                    ) { model.setActivateOnLaunch($0) }
                }

                HStack(spacing: 5) {
                    Text("合盖不休眠")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(PanelPalette.secondaryText)
                    Image(systemName: "questionmark.circle")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(PanelPalette.secondaryText)
                        .help("激活时阻止合盖休眠，让后台任务与网络继续运行；使用系统级 pmset disablesleep，首次需管理员授权，停用或退出自动恢复")
                        .accessibilityLabel("合盖不休眠说明")
                    Spacer()
                    CompactSwitch(
                        isOn: model.lidCloseAwake,
                        label: "合盖不休眠"
                    ) { model.setLidCloseAwake($0) }
                }

                if let message = model.lidCloseAwakeMessage {
                    Text(message)
                        .font(.system(size: 12))
                        .foregroundStyle(PanelPalette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

struct CompactThresholdSlider: View {
    @Binding var threshold: Int
    private let range = 1...99

    var body: some View {
        GeometryReader { geometry in
            let width = max(1, geometry.size.width)
            let span = Double(range.upperBound - range.lowerBound)
            let fraction = max(0, min(1, Double(threshold - range.lowerBound) / span))
            let knobX = width * fraction

            let applyLocation: (CGFloat) -> Void = { rawX in
                let x = max(0, min(width, rawX))
                let value = Double(range.lowerBound) + (x / width) * span
                threshold = max(range.lowerBound, min(range.upperBound, Int(value.rounded())))
            }

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.black.opacity(0.10))
                    .frame(height: 4)
                Capsule()
                    .fill(Color.accentColor.opacity(0.88))
                    .frame(width: knobX, height: 4)
                Circle()
                    .fill(Color.white)
                    .frame(width: 14, height: 14)
                    .overlay(Circle().stroke(Color.black.opacity(0.08), lineWidth: 1))
                    .shadow(color: Color.black.opacity(0.14), radius: 2, x: 0, y: 1)
                    .offset(x: knobX - 7)
            }
            .frame(height: 14)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        applyLocation(drag.location.x)
                    }
            )
            .simultaneousGesture(
                SpatialTapGesture()
                    .onEnded { tap in
                        applyLocation(tap.location.x)
                    }
            )
        }
        .frame(height: 14)
        .padding(.horizontal, 7)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("电池下限阈值")
        .accessibilityValue("\(threshold)%")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                threshold = min(range.upperBound, threshold + 1)
            case .decrement:
                threshold = max(range.lowerBound, threshold - 1)
            @unknown default:
                break
            }
        }
    }
}

struct CompactSwitch: View {
    let isOn: Bool
    let label: String
    let onChange: (Bool) -> Void
    @State private var hovering = false

    var body: some View {
        Button {
            onChange(!isOn)
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(isOn ? Color.accentColor.opacity(hovering ? 0.98 : 0.88) : Color.black.opacity(hovering ? 0.16 : 0.11))
                    .frame(width: 34, height: 18)
                Circle()
                    .fill(Color.white)
                    .frame(width: 14, height: 14)
                    .overlay(Circle().stroke(Color.black.opacity(0.06), lineWidth: 1))
                    .shadow(color: Color.black.opacity(0.16), radius: 1.5, x: 0, y: 1)
                    .padding(2)
            }
            .frame(width: 34, height: 18)
            .animation(.easeOut(duration: 0.16), value: isOn)
            .animation(.easeOut(duration: 0.12), value: hovering)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
        .accessibilityValue(isOn ? "开启" : "关闭")
    }
}
