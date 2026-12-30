import SwiftUI
import AppKit
import Combine
import Darwin
import MacKeeperCore

enum PanelPalette {
    static let primaryText = Color.black.opacity(0.86)
    static let secondaryText = Color.black.opacity(0.46)
    static let hairline = Color.black.opacity(0.08)
    static let activeGreen = Color(red: 0.16, green: 0.72, blue: 0.36)
    static let orange = Color(red: 0.94, green: 0.56, blue: 0.10)
    static let lowBatteryRed = Color(red: 0.95, green: 0.40, blue: 0.38).opacity(0.68)
}

/// Runs a main-runloop timer only while the popover is visible. Active sessions
/// reuse the controller's battery monitor instead of reading IOPS twice.
final class PanelRefreshModel: ObservableObject {
    @Published private(set) var power: PowerInfo
    @Published private(set) var now: Date = Date()
    private let controller: KeepAwakeController
    private var timer: Timer?

    init(controller: KeepAwakeController) {
        self.controller = controller
        self.power = controller.power
    }

    func start() {
        refreshNow()
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.refreshNow()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    deinit {
        timer?.invalidate()
    }

    func refreshNow() {
        let updatedPower = controller.isActive ? controller.power : SystemProbe.powerInfo()
        if updatedPower != power {
            power = updatedPower
        }
        now = Date()
    }
}

final class GitHubStatsModel: ObservableObject {
    @Published private(set) var stars: Int?
    private static var cachedStars: Int?
    private var started = false

    func fetchIfNeeded() {
        if stars != nil { return }
        if let cached = Self.cachedStars {
            stars = cached
            return
        }
        guard !started else { return }
        started = true
        guard let url = URL(string: "https://api.github.com/repos/yx900210/mackeeper") else { return }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("MacKeeper", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: request) { [weak self] data, _, _ in
            guard let data,
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let count = object["stargazers_count"] as? Int else { return }
            DispatchQueue.main.async {
                Self.cachedStars = count
                self?.stars = count
            }
        }.resume()
    }
}

struct MenuBarView: View {
    @ObservedObject var controller: KeepAwakeController
    @ObservedObject private var settingsModel = MacKeeperRuntime.shared.settingsModel
    @StateObject private var refreshModel: PanelRefreshModel
    @StateObject private var githubStats = GitHubStatsModel()
    @State private var showSettings = false
    private let popoverWidth: CGFloat = 300

    init(controller: KeepAwakeController) {
        self.controller = controller
        _refreshModel = StateObject(wrappedValue: PanelRefreshModel(controller: controller))
    }

    private var isPanelPreview: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.environment["MACKEEPER_PANEL_PREVIEW"] == "1"
        #else
        return false
        #endif
    }

    private var displayedPower: PowerInfo {
        controller.isActive ? controller.power : refreshModel.power
    }

    private var batteryBelowThreshold: Bool {
        guard let percent = controller.power.percent else { return false }
        return percent < controller.thresholdPercent
    }

    private var statusColor: Color {
        switch controller.status {
        case .active:
            if batteryBelowThreshold { return PanelPalette.lowBatteryRed }
            return settingsModel.lidCloseAwake ? PanelPalette.orange : PanelPalette.activeGreen
        case .inactive:
            return Color.black.opacity(0.34)
        case .refusedLowBattery, .autoStoppedLowBattery:
            return PanelPalette.lowBatteryRed
        }
    }

    private var statusSummary: String {
        if controller.isActive, let startedAt = controller.startedAt {
            let duration = refreshModel.now.timeIntervalSince(startedAt)
            let label = settingsModel.lidCloseAwake ? "合盖模式" : "普通模式"
            return "\(label) · \(formatDuration(duration))"
        }
        return controller.statusTitle
    }

    private var statusPillTitle: String {
        if controller.isActive {
            return settingsModel.lidCloseAwake ? "合盖模式" : "普通模式"
        }
        switch controller.status {
        case .refusedLowBattery, .autoStoppedLowBattery:
            return "电量不足"
        default:
            return controller.statusTitle
        }
    }

    private func closeSettings() {
        guard showSettings else { return }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
            showSettings = false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                StatusToggleButton(
                    title: statusPillTitle,
                    isActive: controller.isActive,
                    color: statusColor
                ) {
                    closeSettings()
                    controller.toggle()
                }
                Color.clear
                    .frame(minWidth: 4, maxWidth: .infinity, minHeight: 26, maxHeight: 26)
                    .layoutPriority(-1)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        closeSettings()
                    }
                BatteryTopBadge(power: displayedPower)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        closeSettings()
                    }
                HStack(spacing: 3) {
                    SettingsIconButton(isOpen: showSettings) {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
                            showSettings.toggle()
                        }
                    }
                    CopyPowerInfoButton(controller: controller, onWillCopy: closeSettings)
                    ExitIconButton()
                }
            }

            if showSettings {
                Rectangle()
                    .fill(PanelPalette.hairline)
                    .frame(height: 1)
                    .padding(.vertical, 6)

                SettingsDrawer(model: settingsModel)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            Rectangle()
                .fill(PanelPalette.hairline)
                .frame(height: 1)
                .padding(.vertical, 8)

            VStack(alignment: .leading, spacing: 5) {
                PanelInfoRow(label: "设备", value: deviceInfoLine())
                PanelInfoRow(label: "系统", value: systemInfoLine())
                PanelInfoRow(
                    label: "电源",
                    value: "\(powerSourceText(displayedPower)) · 电量阈值\(controller.thresholdPercent)%"
                )
                StatusInfoRow(
                    value: statusSummary,
                    stars: githubStats.stars,
                    onOpenProject: closeSettings
                )
            }
            .contentShape(Rectangle())
            .onTapGesture {
                closeSettings()
            }

            #if DEBUG
            if !isPanelPreview {
                Rectangle()
                    .fill(PanelPalette.hairline)
                    .frame(height: 1)
                    .padding(.vertical, 12)
                DebugPopoverDetails(controller: controller)
                HStack {
                    Button("打开诊断窗口") {
                        (NSApplication.shared.delegate as? AppDelegate)?.showDiagnosticsWindow()
                    }
                    Spacer()
                    Button("刷新") {
                        controller.refreshDiagnostics()
                    }
                }
                .controlSize(.small)
            }
            #endif
        }
        .padding(14)
        .frame(width: popoverWidth)
        .background(GlassPanelBackground())
        .environment(\.colorScheme, .light)
        .onAppear {
            refreshModel.start()
            githubStats.fetchIfNeeded()
            #if DEBUG
            if !isPanelPreview {
                controller.refreshDiagnostics()
            }
            #endif
        }
        .onDisappear {
            refreshModel.stop()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            closeSettings()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            closeSettings()
        }
    }
}

struct GlassPanelBackground: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(.ultraThinMaterial)
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color.white.opacity(0.42))
        }
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.white.opacity(0.72), lineWidth: 1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.black.opacity(0.04), lineWidth: 0.5)
        )
        .shadow(color: Color.black.opacity(0.12), radius: 14, x: 0, y: 6)
    }
}

struct StatusToggleButton: View {
    let title: String
    let isActive: Bool
    let color: Color
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                StatusIndicator(color: color, glowing: isActive)
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(PanelPalette.primaryText)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(
                Capsule(style: .continuous)
                    .fill(isActive ? color.opacity(hovering ? 0.22 : 0.14) : Color.black.opacity(hovering ? 0.08 : 0.05))
            )
            .overlay(
                Capsule(style: .continuous)
                    .stroke(
                        isActive ? color.opacity(hovering ? 0.42 : 0.28) : Color.black.opacity(hovering ? 0.14 : 0.08),
                        lineWidth: 1
                    )
            )
            .shadow(color: isActive ? color.opacity(hovering ? 0.22 : 0.10) : Color.clear, radius: hovering ? 6 : 3, x: 0, y: 2)
            .animation(.easeOut(duration: 0.16), value: hovering)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(isActive ? "点击停用" : "点击激活")
        .accessibilityLabel(isActive ? "\(title)，点击停用" : "未激活，点击激活")
    }
}

struct StatusIndicator: View {
    let color: Color
    let glowing: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(color.opacity(glowing ? 0.18 : 0.12))
                .frame(width: 12, height: 12)
            Circle()
                .fill(color)
                .frame(width: 5, height: 5)
        }
        .shadow(color: color.opacity(glowing ? 0.30 : 0), radius: 2, x: 0, y: 0)
    }
}

struct BatteryTopBadge: View {
    let power: PowerInfo

    var body: some View {
        HStack(spacing: 5) {
            LinearBatteryIcon(
                percent: power.percent,
                tint: batteryTint,
                charging: power.isCharging == true
            )
            Text(percentText)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(PanelPalette.primaryText)
                .monospacedDigit()
        }
    }

    private var percentText: String {
        power.percent.map { "\($0)%" } ?? "电量未知"
    }

    private var batteryTint: Color {
        if power.isCharging == true {
            return PanelPalette.activeGreen
        }
        if power.onBattery, let percent = power.percent, percent <= 15 {
            return PanelPalette.orange
        }
        return Color.black.opacity(0.72)
    }
}

struct LinearBatteryIcon: View {
    let percent: Int?
    let tint: Color
    let charging: Bool

    var body: some View {
        let clamped = max(0, min(100, percent ?? 0))
        let fillWidth = CGFloat(clamped) / 100 * 14

        HStack(spacing: 1.5) {
            Group {
                if charging {
                    ZStack {
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .stroke(tint.opacity(0.92), lineWidth: 1.4)
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 7, weight: .bold))
                            .foregroundStyle(tint)
                    }
                } else {
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .stroke(tint.opacity(0.92), lineWidth: 1.4)
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                            .fill(tint.opacity(0.78))
                            .frame(width: fillWidth, height: 6)
                            .padding(.leading, 3)
                    }
                }
            }
            .frame(width: 22, height: 11)

            RoundedRectangle(cornerRadius: 1.2, style: .continuous)
                .fill(tint.opacity(0.92))
                .frame(width: 2, height: 4.5)
        }
        .frame(width: 26, alignment: .leading)
    }
}

struct ExitIconButton: View {
    @State private var hovering = false

    var body: some View {
        Button {
            NSApplication.shared.terminate(nil)
        } label: {
            Image(systemName: "power")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(PanelPalette.secondaryText.opacity(hovering ? 1.25 : 0.9))
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color.black.opacity(hovering ? 0.06 : 0)))
                .overlay(Circle().stroke(Color.black.opacity(hovering ? 0.08 : 0), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .help("退出 MacKeeper")
        .accessibilityLabel("退出 MacKeeper")
    }
}

struct SettingsIconButton: View {
    let isOpen: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: isOpen ? "gearshape.fill" : "gearshape")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(
                    isOpen
                        ? Color.accentColor.opacity(hovering ? 1.0 : 0.92)
                        : PanelPalette.secondaryText.opacity(hovering ? 1.25 : 0.9)
                )
                .frame(width: 26, height: 26)
                .background(
                    Circle().fill(
                        isOpen
                            ? Color.accentColor.opacity(hovering ? 0.16 : 0.10)
                            : Color.black.opacity(hovering ? 0.06 : 0)
                    )
                )
                .overlay(
                    Circle().stroke(
                        isOpen
                            ? Color.accentColor.opacity(hovering ? 0.32 : 0.22)
                            : Color.black.opacity(hovering ? 0.08 : 0),
                        lineWidth: 1
                    )
                )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .animation(.easeOut(duration: 0.15), value: isOpen)
        .help(isOpen ? "收起设置" : "打开设置")
        .accessibilityLabel(isOpen ? "收起 MacKeeper 设置" : "打开 MacKeeper 设置")
    }
}

struct StatusInfoRow: View {
    let value: String
    let stars: Int?
    let onOpenProject: () -> Void
    @State private var hovering = false
    private let projectURL = URL(string: "https://github.com/yx900210/mackeeper")!

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Text("状态")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(PanelPalette.secondaryText)
                .frame(width: 42, alignment: .leading)
            Text(value)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(PanelPalette.primaryText)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button {
                onOpenProject()
                NSWorkspace.shared.open(projectURL)
            } label: {
                Image(nsImage: githubMarkImage())
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 14, height: 14)
                    .opacity(hovering ? 0.82 : 0.58)
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.15), value: hovering)
            .help("打开 GitHub 项目")
            .accessibilityLabel("打开 GitHub 项目 yx900210/mackeeper")

            HStack(spacing: 3) {
                Image(systemName: "star.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(red: 0.93, green: 0.70, blue: 0.16))
                Text(stars.map(String.init) ?? "—")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(PanelPalette.secondaryText)
                    .monospacedDigit()
            }
        }
    }
}

func githubMarkImage() -> NSImage {
    if let url = Bundle.main.url(forResource: "GitHubMark", withExtension: "png"),
       let image = NSImage(contentsOf: url) {
        return image
    }
    return NSImage(systemSymbolName: "link", accessibilityDescription: nil) ?? NSImage()
}

struct CopyPowerInfoButton: View {
    let controller: KeepAwakeController
    let onWillCopy: () -> Void
    @State private var hovering = false
    @State private var copied = false

    var body: some View {
        Button {
            onWillCopy()
            let json = powerDiagnosticsJSON(controller: controller)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(json, forType: .string)
            copied = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                copied = false
            }
        } label: {
            Image(systemName: copied ? "checkmark" : "doc.on.clipboard")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(copied ? PanelPalette.activeGreen : PanelPalette.secondaryText.opacity(hovering ? 1.25 : 0.9))
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color.black.opacity(hovering ? 0.06 : 0)))
                .overlay(Circle().stroke(Color.black.opacity(hovering ? 0.08 : 0), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .animation(.easeOut(duration: 0.15), value: copied)
        .help(copied ? "已复制电源诊断 JSON" : "复制电源诊断信息（JSON）")
        .accessibilityLabel(copied ? "已复制电源诊断 JSON" : "复制电源诊断信息 JSON")
    }
}

func powerDiagnosticsJSON(controller: KeepAwakeController) -> String {
    let power = SystemProbe.powerInfo()
    let customResult = CommandRunner.run("/usr/bin/pmset", ["-g", "custom"])
    let custom = PmsetParser.parseCustom(customResult.output)
    let liveResult = CommandRunner.run("/usr/bin/pmset", ["-g"])
    let sleepDisabled: Any = liveResult.status == 0
        ? SudoersSupport.sleepDisabled(inPmsetOutput: liveResult.output)
        : NSNull()
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]

    let heldAssertions: [[String: Any]] = controller.heldAssertions.map { assertion in
        [
            "type": assertion.kind.rawValue,
            "name": assertion.name
        ]
    }

    var payload: [String: Any] = [
        "schema_version": 3,
        "app": "MacKeeper",
        "app_version": version,
        "generated_at": formatter.string(from: Date()),
        "device": deviceInfoLine(),
        "system": [
            "macOS": systemInfoLine(),
            "build": sysctlString("kern.osversion") ?? "",
            "chip": sysctlString("machdep.cpu.brand_string") ?? ""
        ],
        "tool": [
            "status": controller.statusTitle,
            "is_active": controller.isActive,
            "threshold_percent": controller.thresholdPercent,
            "held_assertions": heldAssertions
        ],
        "power": [
            "source": power.sourceKind.rawValue,
            "percent": jsonInt(power.percent),
            "is_charging": jsonBool(power.isCharging),
            "on_ac": power.onAC,
            "on_battery": power.onBattery,
            "time_to_empty_minutes": jsonInt(power.timeToEmptyMinutes),
            "time_to_full_charge_minutes": jsonInt(power.timeToFullChargeMinutes),
            "battery_present": jsonBool(power.isPresent)
        ],
        "pmset": [
            "battery": compactPmsetSettings(custom.battery),
            "ac": compactPmsetSettings(custom.ac),
            "sleep_disabled": sleepDisabled
        ],
        "display": [
            "asleep": SystemProbe.displayIsAsleep(),
            "idle_seconds": (SystemProbe.idleSeconds() * 10).rounded() / 10
        ]
    ]

    if customResult.status != 0 {
        payload["pmset_error"] = customResult.output
    }

    guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
          let string = String(data: data, encoding: .utf8) else {
        return "{}"
    }
    return string
}

private func compactPmsetSettings(_ settings: [String: String]) -> [String: String] {
    let keys = [
        "sleep",
        "displaysleep",
        "disksleep",
        "powernap",
        "standby",
        "hibernatemode",
        "lowpowermode",
        "womp",
        "ttyskeepawake"
    ]
    var compact: [String: String] = [:]
    for key in keys {
        if let value = settings[key] {
            compact[key] = value
        }
    }
    return compact
}

private func jsonInt(_ value: Int?) -> Any {
    if let value { return value }
    return NSNull()
}

private func jsonBool(_ value: Bool?) -> Any {
    if let value { return value }
    return NSNull()
}

struct PanelInfoRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(PanelPalette.secondaryText)
                .frame(width: 42, alignment: .leading)
            Text(value)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(PanelPalette.primaryText)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}

func powerSourceText(_ power: PowerInfo) -> String {
    if power.onAC {
        return "外接电源"
    }
    if power.onBattery {
        return "电池供电"
    }
    return "电源状态未知"
}

func formatDuration(_ seconds: TimeInterval) -> String {
    let total = max(0, Int(seconds))
    let hours = total / 3600
    let minutes = (total % 3600) / 60
    let secs = total % 60
    if hours > 0 {
        return String(format: "%d:%02d:%02d", hours, minutes, secs)
    }
    return String(format: "%d:%02d", minutes, secs)
}

func deviceInfoLine() -> String {
    let chip = sysctlString("machdep.cpu.brand_string") ?? ""
    let chipName = chip.replacingOccurrences(of: "Apple ", with: "")
    let modelIdentifier = sysctlString("hw.model") ?? ""
    let family = macModelFamily(modelIdentifier) ?? "Mac"
    if chipName.isEmpty {
        return family
    }
    return "\(family) \(chipName)"
}

private func macModelFamily(_ identifier: String) -> String? {
    switch identifier {
    case "MacBookAir10,1", "Mac14,2", "Mac14,15", "Mac15,12", "Mac15,13", "Mac16,12", "Mac16,13":
        return "MacBook Air"
    default:
        return nil
    }
}

func systemInfoLine() -> String {
    let version = ProcessInfo.processInfo.operatingSystemVersion
    let versionText = "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
    switch version.majorVersion {
    case 27:
        return "Golden Gate \(versionText)"
    case 26:
        return "Tahoe \(versionText)"
    default:
        return "macOS \(versionText)"
    }
}

private func sysctlString(_ name: String) -> String? {
    var size = 0
    guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
    var buffer = [CChar](repeating: 0, count: size)
    guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
    return String(cString: buffer)
}

#if DEBUG
struct DebugPopoverDetails: View {
    @ObservedObject var controller: KeepAwakeController

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("调试摘要")
                .font(.caption.bold())
                .foregroundStyle(.secondary)

            if controller.heldAssertions.isEmpty {
                DebugRow("工具断言", "无")
            } else {
                ForEach(controller.heldAssertions, id: \.id) { assertion in
                    DebugRow(assertion.kind.rawValue, "id=\(assertion.id) · \(assertion.name)")
                }
            }

            DebugRow("阈值 / 上次检查", "\(controller.thresholdPercent)% · \(formatClock(controller.lastCheckAt))")
            if let duration = controller.activeDuration {
                DebugRow("激活时长", formatDuration(duration))
            }
            if let error = controller.lastError {
                DebugRow("错误", error)
            }

            if let snapshot = controller.diagnosticsSnapshot {
                DebugRow("显示器", snapshot.displayAsleep ? "已休眠" : "亮着")
                DebugRow("空闲 / 锁屏", "\(String(format: "%.0f", snapshot.idleSeconds))s · \(snapshot.screen.locked == true ? "已锁定" : (snapshot.screen.locked == false ? "未锁定" : "未知"))")
                DebugRow("合盖", snapshot.lid.closed == true ? "已合盖" : (snapshot.lid.closed == false ? "打开" : "未知"))
                DebugRow("断言计数", "显示器 \(snapshot.assertions.count("PreventUserIdleDisplaySleep")) · 系统 \(snapshot.assertions.count("PreventUserIdleSystemSleep"))")
                if let batteryDisplay = snapshot.customSettings.intValue("displaysleep", in: .battery),
                   let acDisplay = snapshot.customSettings.intValue("displaysleep", in: .ac) {
                    DebugRow("pmset 熄屏", "电池 \(batteryDisplay) 分 · 插电 \(acDisplay) 分")
                }
                DebugRow("休眠计数", "Sleep \(snapshot.sleepStats.sleepCount.map(String.init) ?? "?") · Dark Wake \(snapshot.sleepStats.darkWakeCount.map(String.init) ?? "?")")
            } else {
                DebugRow("系统快照", "尚未刷新")
            }
        }
    }
}

struct DebugRow: View {
    let key: String
    let value: String

    init(_ key: String, _ value: String) {
        self.key = key
        self.value = value
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(key)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 110, alignment: .leading)
            Text(value)
                .font(.caption)
                .monospacedDigit()
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}

private let debugClockFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.dateFormat = "HH:mm:ss"
    return formatter
}()

private let debugDateTimeFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
    return formatter
}()

func formatClock(_ date: Date) -> String {
    debugClockFormatter.string(from: date)
}

func formatDateTime(_ date: Date) -> String {
    debugDateTimeFormatter.string(from: date)
}
#endif
