import SwiftUI

struct MenuBarView: View {
    @ObservedObject var controller: FanController
    var openMainWindow: () -> Void
    var quit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            Divider()

            modePicker

            if controller.mode == .manual {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("转速")
                        Spacer()
                        Text("\(Int(controller.manualPercent))%")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $controller.manualPercent, in: 0...100, step: 1)
                }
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

            Divider()

            HStack {
                Button("打开主窗口") { openMainWindow() }
                    .keyboardShortcut("o")
                Spacer()
                Button("恢复系统") { controller.restoreSystemControl() }
                Button("退出") { quit() }
                    .keyboardShortcut("q")
            }
        }
        .padding(12)
        .frame(width: 280)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: statusIcon)
                .font(.title2)
                .foregroundStyle(statusColor)

            VStack(alignment: .leading, spacing: 2) {
                Text("SwiftFan")
                    .font(.headline)
                HStack(spacing: 8) {
                    if let temp = controller.primaryTemperature {
                        Label(String(format: "%.1f°C", temp), systemImage: "thermometer.medium")
                    }
                    Text("\(Int(controller.appliedPercent))%")
                        .foregroundStyle(.secondary)
                }
                .font(.caption.monospacedDigit())
            }

            Spacer()

            if controller.isDemoMode {
                Text("演示")
                    .font(.caption2.bold())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.orange.opacity(0.2))
                    .foregroundStyle(.orange)
                    .clipShape(Capsule())
            }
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
                            .foregroundStyle(.secondary)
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

/// 菜单栏按钮标题（温度 + 百分比）
struct MenuBarLabel: View {
    @ObservedObject var controller: FanController

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "fan.fill")
            if let temp = controller.primaryTemperature {
                Text(String(format: "%.0f°", temp))
                    .monospacedDigit()
            }
        }
    }
}
