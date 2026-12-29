#if DEBUG
import SwiftUI
import AppKit
import Combine
import PowerKeeperCore

struct DiagnosticsView: View {
    @ObservedObject var controller: KeepAwakeController
    private let refreshTimer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                toolStateCard
                powerCard
                displayCard
                pmsetCard
                assertionCard
                sleepStatsCard
                logCard
                rawCards
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minWidth: 720, minHeight: 560)
        .onAppear {
            controller.refreshDiagnostics()
        }
        .onReceive(refreshTimer) { _ in
            controller.refreshDiagnostics()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("PowerKeeper 诊断")
                    .font(.title2.bold())
                Spacer()
                Button(controller.isActive ? "停用" : "激活") {
                    controller.toggle()
                }
                .buttonStyle(.borderedProminent)
                Button("刷新") {
                    controller.refreshDiagnostics()
                }
                Button("模拟电量跨阈值（调试）") {
                    controller.simulateThresholdCrossing()
                }
                .disabled(!controller.isActive || controller.power.percent == nil)
                .help("仅在调试构建中可用：把阈值临时降到当前电量并立即触发一次电池检查")
            }
            Text("每 2 秒刷新。pmset/ioreg 输出仅作只读对照与诊断；工具从不写入系统设置。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var toolStateCard: some View {
        DiagnosticCard("工具状态") {
            DebugRow("系统", systemInfoLine())
            DebugRow("状态", controller.statusTitle)
            DebugRow("说明", controller.statusDetail)
            DebugRow("是否激活", controller.isActive ? "是" : "否")
            DebugRow("阈值", "\(controller.thresholdPercent)%")
            DebugRow("上次检查", formatDateTime(controller.lastCheckAt))
            if let startedAt = controller.startedAt {
                DebugRow("激活开始", formatDateTime(startedAt))
            }
            if let duration = controller.activeDuration {
                DebugRow("激活时长", formatDuration(duration))
            }
            DebugRow("上次错误", controller.lastError ?? "无")
            if controller.heldAssertions.isEmpty {
                DebugRow("工具断言", "无")
            } else {
                ForEach(controller.heldAssertions, id: \.id) { assertion in
                    DebugRow("工具断言", "id=\(assertion.id) · \(assertion.kind.rawValue) · \(assertion.name)")
                }
            }
        }
    }

    private var powerCard: some View {
        DiagnosticCard("电源与电池（原生 IOPS）") {
            if let snapshot = controller.diagnosticsSnapshot {
                DebugRow("电源来源", snapshot.power.sourceKind.rawValue)
                DebugRow("电量", snapshot.power.percent.map { "\($0)%" } ?? "未知")
                DebugRow("充电中", boolText(snapshot.power.isCharging))
                DebugRow("电池存在", boolText(snapshot.power.isPresent))
                DebugRow("预计耗尽", snapshot.power.timeToEmptyMinutes.map { "\($0) 分钟" } ?? "未知")
                DebugRow("预计充满", snapshot.power.timeToFullChargeMinutes.map { "\($0) 分钟" } ?? "未知")
                DebugRow("pmset 文本", batterySummary(snapshot.batteryText))
                DebugRow("适配器", snapshot.adapterRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "（无输出）" : snapshot.adapterRaw.trimmingCharacters(in: .whitespacesAndNewlines))
            } else {
                DebugRow("状态", "正在采集…")
            }
        }
    }

    private var displayCard: some View {
        DiagnosticCard("显示器 / 空闲 / 合盖 / 锁屏") {
            if let snapshot = controller.diagnosticsSnapshot {
                DebugRow("显示器", snapshot.displayAsleep ? "已休眠" : "亮着")
                DebugRow("距上次输入", String(format: "%.1f 秒", snapshot.idleSeconds))
                DebugRow("屏幕锁定", boolText(snapshot.screen.locked))
                DebugRow("合盖状态", boolText(snapshot.lid.closed))
                DebugRow("合盖导致休眠", boolText(snapshot.lid.causesSleep))
                DebugRow("锁屏策略", "由“系统设置 > 锁屏”管理；本工具不读取也不修改")
            } else {
                DebugRow("状态", "正在采集…")
            }
        }
    }

    private var pmsetCard: some View {
        DiagnosticCard("系统定时器（只读对照）") {
            if let snapshot = controller.diagnosticsSnapshot {
                Text("当前生效（pmset -g）")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                settingsRows(snapshot.liveSettings)
                Divider()
                Text("电池供电（pmset -g custom / Battery Power）")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                settingsRows(snapshot.customSettings.battery)
                Divider()
                Text("插电（pmset -g custom / AC Power）")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                settingsRows(snapshot.customSettings.ac)
            } else {
                DebugRow("状态", "正在采集…")
            }
        }
    }

    private var assertionCard: some View {
        DiagnosticCard("系统断言全景") {
            if let snapshot = controller.diagnosticsSnapshot {
                Text("计数")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                ForEach(snapshot.assertions.counts.keys.sorted(), id: \.self) { key in
                    DebugRow(key, "\(snapshot.assertions.counts[key] ?? 0)")
                }
                Divider()
                Text("持有者")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                if snapshot.assertions.owners.isEmpty {
                    DebugRow("持有者", "无")
                } else {
                    ForEach(snapshot.assertions.owners, id: \.self) { owner in
                        DebugRow("\(owner.process) (pid \(owner.pid))", "\(owner.type) · \(owner.name)")
                    }
                }
            } else {
                DebugRow("状态", "正在采集…")
            }
        }
    }

    private var sleepStatsCard: some View {
        DiagnosticCard("休眠计数（pmset -g stats）") {
            if let snapshot = controller.diagnosticsSnapshot {
                DebugRow("Sleep Count", snapshot.sleepStats.sleepCount.map(String.init) ?? "未知")
                DebugRow("Dark Wake Count", snapshot.sleepStats.darkWakeCount.map(String.init) ?? "未知")
                DebugRow("User Wake Count", snapshot.sleepStats.userWakeCount.map(String.init) ?? "未知")
            } else {
                DebugRow("状态", "正在采集…")
            }
        }
    }

    private var logCard: some View {
        DiagnosticCard("诊断日志（最近 30 条）") {
            let entries = Array(controller.logEntries.reversed().prefix(30))
            if entries.isEmpty {
                DebugRow("日志", "暂无操作记录")
            } else {
                ForEach(entries) { entry in
                    DebugRow(formatClock(entry.date), entry.message)
                }
            }
        }
    }

    private var rawCards: some View {
        Group {
            if let snapshot = controller.diagnosticsSnapshot {
                if !snapshot.probeErrors.isEmpty {
                    DiagnosticCard("采集错误") {
                        ForEach(snapshot.probeErrors, id: \.self) { error in
                            Text(error)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                        }
                    }
                }
                RawTextCard(title: "原始输出：pmset -g", text: snapshot.rawLive)
                RawTextCard(title: "原始输出：pmset -g custom", text: snapshot.customSettings.raw)
                RawTextCard(title: "原始输出：pmset -g assertions", text: snapshot.assertions.raw)
                RawTextCard(title: "原始输出：pmset -g stats", text: snapshot.sleepStats.raw)
                RawTextCard(title: "原始输出：pmset -g batt", text: snapshot.batteryText.raw)
                RawTextCard(title: "原始输出：pmset -g adapter", text: snapshot.adapterRaw)
                RawTextCard(title: "原始输出：ioreg 合盖状态（筛选相关行）", text: lidKeyText(snapshot.lid.raw))
                RawTextCard(title: "原始输出：ioreg 会话锁屏键", text: lockKeyText(snapshot.screen.raw))
            }
        }
    }

    private func settingsRows(_ settings: [String: String]) -> some View {
        ForEach(settings.keys.sorted(), id: \.self) { key in
            DebugRow(key, settings[key] ?? "")
        }
    }

    private func boolText(_ value: Bool?) -> String {
        guard let value else { return "未知" }
        return value ? "是" : "否"
    }

    private func batterySummary(_ info: BatteryTextInfo) -> String {
        let source = info.source ?? "未知来源"
        let percent = info.percent.map { "\($0)%" } ?? "电量未知"
        let state = info.state ?? "状态未知"
        let remaining = info.remaining.map { "剩余 \($0)" } ?? "剩余时间未知"
        return "\(source) · \(percent) · \(state) · \(remaining)"
    }

    private func lockKeyText(_ raw: String) -> String {
        if let line = raw.split(whereSeparator: \.isNewline).first(where: { $0.contains("CGSSessionScreenIsLocked") }) {
            return String(line).trimmingCharacters(in: .whitespaces)
        }
        return "CGSSessionScreenIsLocked 键不存在（观测为未锁定）"
    }

    private func lidKeyText(_ raw: String) -> String {
        let lines = raw.split(whereSeparator: \.isNewline).filter {
            $0.contains("AppleClamshellState") || $0.contains("AppleClamshellCausesSleep")
        }
        if lines.isEmpty { return "未找到 AppleClamshellState / AppleClamshellCausesSleep" }
        return lines.map { String($0).trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
    }
}

struct DiagnosticCard<Content: View>: View {
    let title: String
    let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
            content
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

struct RawTextCard: View {
    let title: String
    let text: String

    var body: some View {
        DiagnosticCard(title) {
            Text(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "（无输出）" : text.trimmingCharacters(in: .whitespacesAndNewlines))
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
#endif
