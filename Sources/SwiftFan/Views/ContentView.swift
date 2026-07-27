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
                            ManualSpeedSlider(
                                percent: $controller.manualPercent,
                                minRPM: controller.fans.map(\.minRPM).min() ?? 1000,
                                maxRPM: controller.fans.map(\.maxRPM).max() ?? 6000,
                                title: "手动转速",
                                compact: false
                            )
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
    @State private var expandedCategories: Set<SensorCategory> = []
    @State private var sortByTemp = true

    private var groupedSensors: [(category: SensorCategory, sensors: [TemperatureSensor])] {
        let groups = Dictionary(grouping: controller.sensors, by: \.category)
        return groups.keys.sorted().compactMap { category in
            guard var list = groups[category], !list.isEmpty else { return nil }
            if sortByTemp {
                list.sort { $0.celsius > $1.celsius }
            } else {
                list.sort { $0.key < $1.key }
            }
            return (category, list)
        }
    }

    private var hottest: TemperatureSensor? {
        controller.sensors.max(by: { $0.celsius < $1.celsius })
    }

    private var coolest: TemperatureSensor? {
        controller.sensors.min(by: { $0.celsius < $1.celsius })
    }

    private var averageTemp: Double? {
        guard !controller.sensors.isEmpty else { return nil }
        return controller.sensors.map(\.celsius).reduce(0, +) / Double(controller.sensors.count)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                summaryHeader
                toolbar

                if controller.sensors.isEmpty && controller.fans.isEmpty {
                    emptyState
                } else {
                    if !controller.fans.isEmpty {
                        fansSection
                    }
                    VStack(spacing: 6) {
                        ForEach(groupedSensors, id: \.category) { group in
                            categorySection(group.category, sensors: group.sensors)
                        }
                    }
                }
            }
            .padding()
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: Summary

    private var summaryHeader: some View {
        HStack(spacing: 12) {
            SensorSummaryCard(
                title: "主温度",
                value: controller.primaryTemperature.map { String(format: "%.1f°", $0) } ?? "--",
                subtitle: "用于曲线控制",
                icon: "scope",
                tint: color(for: controller.primaryTemperature ?? 0)
            )
            SensorSummaryCard(
                title: "最高",
                value: hottest.map { String(format: "%.1f°", $0.celsius) } ?? "--",
                subtitle: hottest?.name ?? "—",
                icon: "flame.fill",
                tint: color(for: hottest?.celsius ?? 0)
            )
            SensorSummaryCard(
                title: "平均",
                value: averageTemp.map { String(format: "%.1f°", $0) } ?? "--",
                subtitle: "\(controller.sensors.count) 个传感器",
                icon: "chart.bar.fill",
                tint: .accentColor
            )
            SensorSummaryCard(
                title: "风扇",
                value: controller.fans.isEmpty ? "--" : "\(controller.fans.count)",
                subtitle: controller.fans.first.map { "\(Int($0.currentRPM)) RPM" } ?? "未检测到",
                icon: "fan.fill",
                tint: .cyan
            )
        }
    }

    private var toolbar: some View {
        HStack {
            Text("传感器")
                .font(.headline)
            Spacer()
            Picker("排序", selection: $sortByTemp) {
                Text("按温度").tag(true)
                Text("按名称").tag(false)
            }
            .pickerStyle(.segmented)
            .frame(width: 180)

            Button(expandedCategories.count == SensorCategory.allCases.count ? "全部折叠" : "全部展开") {
                if expandedCategories.count == SensorCategory.allCases.count {
                    expandedCategories.removeAll()
                } else {
                    expandedCategories = Set(SensorCategory.allCases)
                }
            }
            .buttonStyle(.bordered)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "thermometer.medium")
                .font(.system(size: 36))
                .foregroundStyle(.secondary)
            Text("暂无传感器数据")
                .font(.headline)
            Text("请确认 SMC 已连接，或到设置查看诊断信息")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 200)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    // MARK: Fans

    private var fansSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader(title: "风扇", icon: "fan.fill", count: controller.fans.count, trailing: nil)
            VStack(spacing: 8) {
                ForEach(controller.fans) { fan in
                    SensorFanCard(fan: fan)
                }
            }
        }
    }

    // MARK: Categories

    private func categorySection(_ category: SensorCategory, sensors: [TemperatureSensor]) -> some View {
        let expanded = expandedCategories.contains(category)
        let temps = sensors.map(\.celsius)
        let maxTemp = temps.max() ?? 0
        let minTemp = temps.min() ?? 0
        let avgTemp = temps.isEmpty ? 0 : temps.reduce(0, +) / Double(temps.count)
        let hottestName = sensors.max(by: { $0.celsius < $1.celsius })?.name ?? ""
        let tint = color(for: maxTemp)

        return VStack(spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    if expanded {
                        expandedCategories.remove(category)
                    } else {
                        expandedCategories.insert(category)
                    }
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: category.icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(tint)
                        .frame(width: 28, height: 28)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(category.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text("\(sensors.count)")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Color.primary.opacity(0.05))
                                .clipShape(Capsule())

                            if !expanded {
                                Text(hottestName)
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(1)
                            }
                        }

                        if expanded {
                            Text(String(format: "均温 %.1f° · %.0f–%.0f°", avgTemp, minTemp, maxTemp))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        } else {
                            HStack(spacing: 8) {
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule()
                                            .fill(Color.primary.opacity(0.06))
                                        Capsule()
                                            .fill(tint.opacity(0.7))
                                            .frame(width: max(6, geo.size.width * CGFloat(min(1, max(0, maxTemp / 100)))))
                                    }
                                }
                                .frame(height: 3)
                                Text(String(format: "%.0f–%.0f°", minTemp, maxTemp))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .fixedSize()
                            }
                        }
                    }

                    Spacer(minLength: 6)

                    Text(String(format: "%.1f°", maxTemp))
                        .font(.callout.monospacedDigit().weight(.semibold))
                        .foregroundStyle(tint)

                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .frame(width: 10)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded {
                Divider()
                    .padding(.leading, 48)

                VStack(spacing: 0) {
                    ForEach(Array(sensors.enumerated()), id: \.element.id) { index, sensor in
                        SensorRow(sensor: sensor, maxInGroup: maxTemp)
                        if index < sensors.count - 1 {
                            Divider().padding(.leading, 48)
                        }
                    }
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }

    private func sectionHeader(title: String, icon: String, count: Int, trailing: String?) -> some View {
        HStack {
            Label(title, systemImage: icon)
                .font(.headline)
            Text("\(count)")
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.secondary.opacity(0.15))
                .clipShape(Capsule())
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func color(for temp: Double) -> Color {
        if temp >= 85 { return .red }
        if temp >= 75 { return .orange }
        if temp >= 60 { return .yellow }
        if temp >= 45 { return .primary }
        return .green
    }
}

private struct SensorSummaryCard: View {
    let title: String
    let value: String
    let subtitle: String
    let icon: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 24, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

private struct SensorRow: View {
    let sensor: TemperatureSensor
    let maxInGroup: Double

    private var barValue: Double {
        min(1, max(0, sensor.celsius / max(maxInGroup, 1)))
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(String(format: "%.0f", sensor.celsius))
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(tempColor)
                .frame(width: 28, alignment: .trailing)

            VStack(alignment: .leading, spacing: 2) {
                Text(sensor.name)
                    .font(.subheadline.weight(.medium))
                HStack(spacing: 6) {
                    Text(sensor.key)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.primary.opacity(0.06))
                            Capsule()
                                .fill(tempColor.opacity(0.65))
                                .frame(width: max(4, geo.size.width * barValue))
                        }
                    }
                    .frame(height: 3)
                }
            }

            Spacer(minLength: 6)

            Text(String(format: "%.1f°", sensor.celsius))
                .font(.subheadline.monospacedDigit().weight(.semibold))
                .foregroundStyle(tempColor)
                .frame(width: 56, alignment: .trailing)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
    }

    private var tempColor: Color {
        if sensor.celsius >= 85 { return .red }
        if sensor.celsius >= 75 { return .orange }
        if sensor.celsius >= 60 { return .yellow }
        if sensor.celsius >= 45 { return .primary }
        return .green
    }
}

private struct SensorFanCard: View {
    let fan: FanInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(fan.name, systemImage: "fan.fill")
                    .font(.body.weight(.medium))
                if fan.isForced {
                    Text("强制")
                        .font(.caption2.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.15))
                        .foregroundStyle(Color.accentColor)
                        .clipShape(Capsule())
                }
                Spacer()
                Text("\(Int(fan.currentRPM)) RPM")
                    .font(.title3.monospacedDigit().weight(.semibold))
                    .foregroundStyle(fan.currentRPM > FanInfo.highRPMWarningThreshold ? .orange : .primary)
            }
            ProgressView(value: fan.percent, total: 100)
                .tint(fan.currentRPM > FanInfo.highRPMWarningThreshold ? .orange : .accentColor)
            HStack {
                Text("Min \(Int(fan.minRPM))")
                Spacer()
                Text("目标 \(Int(fan.targetRPM)) · \(Int(fan.percent))%")
                Spacer()
                Text("Max \(Int(fan.maxRPM))")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 12))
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

            Section("菜单栏显示") {
                Picker("显示模式", selection: $controller.menuBarDisplayMode) {
                    ForEach(MenuBarDisplayMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                Toggle("彩色温度显示", isOn: $controller.menuBarColorTemperature)
                if controller.menuBarColorTemperature {
                    VStack(alignment: .leading, spacing: 4) {
                        colorLegendRow(.cold)
                        colorLegendRow(.normal)
                        colorLegendRow(.warm)
                        colorLegendRow(.hot)
                    }
                    .font(.caption)
                    .padding(.top, 2)
                }
                Text(menuBarPreview)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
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

    private var menuBarPreview: String {
        let temp = controller.primaryTemperature.map { String(format: "%.0f°", $0) } ?? "—°"
        let rpm = controller.primaryFanRPM.map { String(format: "%.0f", $0) }
            ?? String(format: "%.0f%%", controller.appliedPercent)
        let colorNote: String = {
            guard controller.menuBarColorTemperature,
                  let t = controller.primaryTemperature else { return "" }
            let band = TemperatureColorBand.band(for: t)
            return " · \(band.title)"
        }()
        switch controller.menuBarDisplayMode {
        case .iconOnly: return "预览：[风扇图标]\(colorNote)"
        case .iconTemp: return "预览：[图标] \(temp)\(colorNote)"
        case .iconRPM: return "预览：[图标] \(rpm)"
        case .iconTempRPM: return "预览：[图标] \(temp) \(rpm)\(colorNote)"
        case .tempRPM: return "预览：\(temp) \(rpm)\(colorNote)"
        }
    }

    private func colorLegendRow(_ band: TemperatureColorBand) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(Color(nsColor: band.nsColor))
                .frame(width: 8, height: 8)
            Text("\(band.title)：\(band.rangeDescription)")
                .foregroundStyle(.secondary)
        }
    }
}
