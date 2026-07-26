import SwiftUI

struct ContentView: View {
    @ObservedObject var controller: FanController
    @State private var selectedTab: Tab = .dashboard

    enum Tab: String, CaseIterable, Identifiable {
        case dashboard
        case curve
        case sensors
        case settings

        var id: String { rawValue }

        var title: String {
            switch self {
            case .dashboard: return "概览"
            case .curve: return "曲线"
            case .sensors: return "传感器"
            case .settings: return "设置"
            }
        }

        var icon: String {
            switch self {
            case .dashboard: return "gauge.with.dots.needle.67percent"
            case .curve: return "chart.xyaxis.line"
            case .sensors: return "thermometer.medium"
            case .settings: return "gearshape"
            }
        }
    }

    var body: some View {
        NavigationSplitView {
            List(Tab.allCases, selection: $selectedTab) { tab in
                Label(tab.title, systemImage: tab.icon)
                    .tag(tab)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 180)
            .listStyle(.sidebar)
            .safeAreaInset(edge: .bottom) {
                sidebarFooter
                    .padding()
            }
        } detail: {
            Group {
                switch selectedTab {
                case .dashboard:
                    DashboardView(controller: controller)
                case .curve:
                    ScrollView {
                        CurveEditorView(controller: controller)
                            .padding()
                    }
                case .sensors:
                    SensorsView(controller: controller)
                case .settings:
                    SettingsView(controller: controller)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
            .navigationTitle(selectedTab.title)
        }
        .frame(minWidth: 780, minHeight: 520)
    }

    private var sidebarFooter: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(
                controller.platform == .appleSilicon ? "Apple Silicon" : "Intel",
                systemImage: "cpu"
            )
            .font(.caption)
            .foregroundStyle(.secondary)

            Text("数据源: \(controller.dataSource)")
                .font(.caption2)
                .foregroundStyle(.secondary)

            Label(
                controller.helperRunning ? "Helper 已就绪" : "Helper 未安装",
                systemImage: controller.helperRunning ? "checkmark.shield.fill" : "lock.shield"
            )
            .font(.caption2)
            .foregroundStyle(controller.helperRunning ? .green : .orange)

            if let err = controller.lastError {
                Text(err)
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .lineLimit(4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Dashboard

struct DashboardView: View {
    @ObservedObject var controller: FanController

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 16) {
                    MetricCard(
                        title: "温度",
                        value: controller.primaryTemperature.map { String(format: "%.1f°C", $0) } ?? "--",
                        icon: "thermometer.medium",
                        tint: tempColor
                    )
                    MetricCard(
                        title: "目标转速",
                        value: "\(Int(controller.appliedPercent))%",
                        icon: "fan.fill",
                        tint: .accentColor
                    )
                    MetricCard(
                        title: "模式",
                        value: controller.mode.title,
                        icon: "switch.2",
                        tint: .purple
                    )
                }

                GroupBox("控制") {
                    VStack(alignment: .leading, spacing: 14) {
                        Picker("模式", selection: $controller.mode) {
                            ForEach(ControlMode.allCases) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)

                        if controller.mode == .manual {
                            let minRPM = controller.fans.map(\.minRPM).min() ?? 1000
                            let maxRPM = controller.fans.map(\.maxRPM).max() ?? 6000
                            let manualRPM = FanInfo.rpm(fromPercent: controller.manualPercent, min: minRPM, max: maxRPM)
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("手动转速")
                                    Slider(value: $controller.manualPercent, in: 0...100, step: 1)
                                    Text("\(Int(controller.manualPercent))%")
                                        .monospacedDigit()
                                        .frame(width: 44, alignment: .trailing)
                                }
                                Text("≈ \(Int(manualRPM)) RPM")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(manualRPM > FanInfo.highRPMWarningThreshold ? .orange : .secondary)
                                if manualRPM > FanInfo.highRPMWarningThreshold {
                                    Label(
                                        "超过 \(Int(FanInfo.highRPMWarningThreshold)) RPM，长时间高转速可能加速风扇磨损",
                                        systemImage: "exclamationmark.triangle.fill"
                                    )
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                                }
                            }
                        }

                        if controller.mode == .auto {
                            Picker("风扇曲线", selection: Binding(
                                get: { controller.selectedCurveID ?? controller.curves.first?.id },
                                set: { id in
                                    if let id, let curve = controller.curves.first(where: { $0.id == id }) {
                                        controller.selectCurve(curve)
                                    }
                                }
                            )) {
                                ForEach(controller.curves) { curve in
                                    Text(curve.name).tag(Optional(curve.id))
                                }
                            }
                        }

                        if controller.mode == .system {
                            Text("已交还系统控制风扇。切换到「自动曲线」或「手动」后重新接管。")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(8)
                }

                GroupBox("风扇") {
                    if controller.fans.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "fan")
                                .font(.largeTitle)
                                .foregroundStyle(.secondary)
                            Text("未检测到风扇")
                                .font(.headline)
                            Text("请确认本机支持 SMC 风扇读数")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 120)
                    } else {
                        VStack(spacing: 12) {
                            ForEach(controller.fans) { fan in
                                FanRow(fan: fan)
                            }
                        }
                        .padding(8)
                    }
                }

                if let temp = controller.primaryTemperature {
                    GroupBox("当前曲线预览") {
                        let curve = controller.activeCurve
                        HStack {
                            Text(curve.name)
                            Spacer()
                            Text("\(String(format: "%.1f", temp))°C → \(Int(curve.rpmPercent(for: temp)))%")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .padding(8)
                    }
                }
            }
            .padding()
        }
    }

    private var tempColor: Color {
        guard let t = controller.primaryTemperature else { return .secondary }
        if t >= 85 { return .red }
        if t >= 70 { return .orange }
        if t >= 55 { return .yellow }
        return .green
    }
}

struct MetricCard: View {
    let title: String
    let value: String
    let icon: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: icon)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 28, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

struct FanRow: View {
    let fan: FanInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(fan.name)
                    .font(.headline)
                if fan.isForced {
                    Text("手动")
                        .font(.caption2.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.15))
                        .foregroundStyle(Color.accentColor)
                        .clipShape(Capsule())
                }
                Spacer()
                Text("\(Int(fan.currentRPM)) / \(Int(fan.maxRPM)) RPM")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: fan.percent, total: 100)
                .tint(.accentColor)
            HStack {
                Text("Min \(Int(fan.minRPM))")
                Spacer()
                Text("目标 \(Int(fan.targetRPM)) RPM (\(Int(fan.percent))%)")
                Spacer()
                Text("Max \(Int(fan.maxRPM))")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Sensors

struct SensorsView: View {
    @ObservedObject var controller: FanController

    var body: some View {
        List {
            Section("温度传感器") {
                if controller.sensors.isEmpty {
                    Text("无可用传感器")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(controller.sensors.sorted(by: { $0.celsius > $1.celsius })) { sensor in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(sensor.name)
                                Text(sensor.key)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(String(format: "%.1f °C", sensor.celsius))
                                .font(.body.monospacedDigit())
                                .foregroundStyle(color(for: sensor.celsius))
                        }
                    }
                }
            }

            Section("风扇") {
                ForEach(controller.fans) { fan in
                    HStack {
                        Text(fan.name)
                        Spacer()
                        Text("\(Int(fan.currentRPM)) RPM")
                            .monospacedDigit()
                    }
                }
            }
        }
    }

    private func color(for temp: Double) -> Color {
        if temp >= 85 { return .red }
        if temp >= 70 { return .orange }
        if temp >= 55 { return .primary }
        return .green
    }
}

// MARK: - Settings

struct SettingsView: View {
    @ObservedObject var controller: FanController

    var body: some View {
        Form {
            Section("采样") {
                Stepper(
                    value: $controller.pollInterval,
                    in: 1...10,
                    step: 0.5
                ) {
                    Text("刷新间隔：\(String(format: "%.1f", controller.pollInterval)) 秒")
                }
            }

            Section("控制") {
                Button("立即刷新") {
                    controller.refresh()
                }
                Button("恢复系统风扇控制") {
                    controller.restoreSystemControl()
                }
            }

            Section("写入权限 (Helper)") {
                LabeledContent("Helper 状态") {
                    Text(controller.helperRunning ? "运行中" : "未运行")
                        .foregroundStyle(controller.helperRunning ? .green : .orange)
                }
                Text("Apple Silicon 上写入 F0Md/F0Tg 需要 root，与 iStat Menus 的 privileged daemon 相同。安装后即可用曲线/手动控速。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                HStack {
                    Button("安装 Helper…") {
                        _ = controller.installHelper()
                    }
                    .disabled(controller.helperRunning)
                    Button("卸载 Helper") {
                        _ = controller.uninstallHelper()
                    }
                    Button("检测") {
                        controller.refreshHelperStatus()
                    }
                }
                if !controller.writeStatus.isEmpty {
                    Text(controller.writeStatus)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }
            }

            Section("关于") {
                LabeledContent("版本", value: "1.1.0")
                LabeledContent("平台", value: platformText)
                LabeledContent("SMC", value: controller.smcAvailable ? "已连接" : "不可用")
                LabeledContent("数据源", value: controller.dataSource)
                Text("读数走用户态 AppleSMC；写转速走 root Helper（安装后生效）。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section("SMC 诊断") {
                Button("重新探测") {
                    _ = controller.runDiagnostics()
                    controller.refresh()
                }
                Text(controller.diagnosticsText.isEmpty ? "暂无" : controller.diagnosticsText)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section("安全提示") {
                Text("过高的持续转速会增加噪音与功耗；过低可能导致过热降频。请根据机型合理设置曲线。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private var platformText: String {
        switch controller.platform {
        case .appleSilicon: return "Apple Silicon"
        case .intel: return "Intel"
        case .unknown: return "未知"
        }
    }
}
