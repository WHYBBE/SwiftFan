import SwiftUI

struct MenuBarView: View {
    @ObservedObject var controller: FanController
    var openMainWindow: () -> Void
    var restart: () -> Void
    var quit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            Divider()

            modePicker

            if controller.mode == .manual {
                ManualSpeedSlider(
                    percent: $controller.manualPercent,
                    minRPM: controller.fans.map(\.minRPM).min() ?? 1000,
                    maxRPM: controller.fans.map(\.maxRPM).max() ?? 6000,
                    title: String(localized: "转速"),
                    compact: true
                )
            }

            if controller.mode == .auto {
                Picker("曲线", selection: Binding(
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
                .labelsHidden()
            }

            Divider()

            fanRows

            if let err = controller.lastError, !controller.helperRunning {
                Text(err)
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .lineLimit(2)
            }

            Divider()

            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Button {
                        openMainWindow()
                    } label: {
                        Label("主窗口", systemImage: "macwindow")
                            .frame(maxWidth: .infinity)
                    }
                    .keyboardShortcut("o")
                    .help("打开主窗口")

                    Button {
                        AppSettings.open()
                    } label: {
                        Label("设置", systemImage: "gearshape")
                            .frame(maxWidth: .infinity)
                    }
                    .help("菜单栏显示、采样等偏好")
                }

                HStack(spacing: 6) {
                    Button {
                        restart()
                    } label: {
                        Label("重启", systemImage: "arrow.clockwise")
                            .frame(maxWidth: .infinity)
                    }
                    .help("重新启动 SwiftFan")

                    Button(role: .destructive) {
                        quit()
                    } label: {
                        Label("退出", systemImage: "power")
                            .frame(maxWidth: .infinity)
                    }
                    .keyboardShortcut("q")
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            HStack(spacing: 6) {
                Circle()
                    .fill(controller.helperRunning ? Color.green : Color.orange.opacity(0.7))
                    .frame(width: 6, height: 6)
                Text(controller.helperRunning
                     ? String(localized: "Helper 已连接")
                     : String(localized: "Helper 未运行（写入需安装）"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(controller.dataSource)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(12)
        .frame(width: 340)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: statusIcon)
                .font(.title2)
                .foregroundStyle(statusColor)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text("SwiftFan")
                    .font(.headline)
                HStack(spacing: 8) {
                    if let temp = controller.primaryTemperature {
                        Label(String(format: "%.1f°C", temp), systemImage: "thermometer.medium")
                    } else {
                        Text("—°C")
                            .foregroundStyle(.secondary)
                    }
                    Text("\(Int(controller.appliedPercent))%")
                        .foregroundStyle(.secondary)
                    Text(controller.mode.title)
                        .foregroundStyle(.tertiary)
                }
                .font(.caption.monospacedDigit())
            }

            Spacer(minLength: 0)
        }
    }

    private var modePicker: some View {
        Picker("模式", selection: $controller.mode) {
            ForEach(ControlMode.allCases) { mode in
                Text(mode.title).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    private var fanRows: some View {
        VStack(alignment: .leading, spacing: 6) {
            if controller.fans.isEmpty {
                Text("未检测到风扇")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(controller.fans) { fan in
                    HStack {
                        Text(fan.name)
                            .lineLimit(1)
                        Spacer()
                        Text("\(Int(fan.currentRPM)) RPM")
                            .monospacedDigit()
                            .foregroundStyle(fan.currentRPM > FanInfo.highRPMWarningThreshold ? .orange : .secondary)
                        Text("\(Int(fan.percent))%")
                            .frame(width: 36, alignment: .trailing)
                            .monospacedDigit()
                    }
                    .font(.caption)
                }
            }
        }
    }

    private var statusIcon: String {
        switch controller.mode {
        case .auto: return "fan.fill"
        case .manual: return "slider.horizontal.3"
        case .system: return "leaf.fill"
        }
    }

    private var statusColor: Color {
        guard let temp = controller.primaryTemperature else { return .secondary }
        if temp >= 85 { return .red }
        if temp >= 70 { return .orange }
        return .accentColor
    }
}

/// 手动转速滑条：两端显示 0% / 100% 与对应 RPM 刻度
struct ManualSpeedSlider: View {
    @Binding var percent: Double
    var minRPM: Double
    var maxRPM: Double
    var title: String
    var compact: Bool

    private var currentRPM: Double {
        FanInfo.rpm(fromPercent: percent, min: minRPM, max: maxRPM)
    }

    private var isHigh: Bool {
        currentRPM > FanInfo.highRPMWarningThreshold
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 4 : 6) {
            HStack {
                Text(title)
                    .font(compact ? .body : .body)
                Spacer()
                Text("\(Int(percent))% · ≈\(Int(currentRPM)) RPM")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(isHigh ? .orange : .secondary)
            }

            Slider(value: $percent, in: 0...100, step: 1)

            HStack {
                Text("0% · \(Int(minRPM))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                Text("100% · \(Int(maxRPM)) RPM")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            if !compact, isHigh {
                Label(
                    String(format: String(localized: "超过 %lld RPM，长时间高转速可能加速风扇磨损"),
                           Int(FanInfo.highRPMWarningThreshold)),
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.caption)
                .foregroundStyle(.orange)
            }
        }
    }
}
