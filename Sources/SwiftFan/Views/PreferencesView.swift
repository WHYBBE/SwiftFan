import SwiftUI
import AppKit

/// 系统设置窗口（⌘,）— 日常偏好
struct PreferencesView: View {
    @ObservedObject var controller: FanController

    var body: some View {
        TabView {
            generalTab
                .tabItem { Label("通用", systemImage: "gearshape") }

            menuBarTab
                .tabItem { Label("菜单栏", systemImage: "menubar.rectangle") }

            aboutTab
                .tabItem { Label("关于", systemImage: "info.circle") }
        }
        .frame(width: 460, height: 360)
    }

    private var generalTab: some View {
        Form {
            Section("采样") {
                Stepper(
                    value: $controller.pollInterval,
                    in: 1...10,
                    step: 0.5
                ) {
                    Text("刷新间隔：\(String(format: "%.1f", controller.pollInterval)) 秒")
                }
                Text("温度与风扇读数的轮询周期。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("风扇控制") {
                Button("恢复系统风扇控制") {
                    controller.restoreSystemControl()
                }
                Text("过高的持续转速会增加噪音与功耗；过低可能导致过热降频。请根据机型合理设置曲线。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private var menuBarTab: some View {
        Form {
            Section("显示模式") {
                Picker("显示模式", selection: $controller.menuBarDisplayMode) {
                    ForEach(MenuBarDisplayMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                Text(menuBarPreview)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Section("彩色温度") {
                Toggle("启用彩色温度显示", isOn: $controller.menuBarColorTemperature)
                if controller.menuBarColorTemperature {
                    VStack(alignment: .leading, spacing: 6) {
                        colorLegendRow(.cold)
                        colorLegendRow(.normal)
                        colorLegendRow(.warm)
                        colorLegendRow(.hot)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private var aboutTab: some View {
        Form {
            Section {
                LabeledContent("应用", value: "SwiftFan")
                LabeledContent("版本", value: "1.1.0")
                LabeledContent("标识符", value: Bundle.main.bundleIdentifier ?? "me.whynbnb.SwiftFan")
            }
            Section("说明") {
                Text("读数通过用户态 AppleSMC；写入风扇转速需安装 root Helper。技术诊断请在主窗口「诊断」页查看。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private var menuBarPreview: String {
        let temp = controller.primaryTemperature.map { String(format: "%.0f°", $0) } ?? "—°"
        let rpm = controller.primaryFanRPM.map { String(format: "%.0f", $0) }
            ?? String(format: "%.0f%%", controller.appliedPercent)
        let colorNote: String = {
            guard controller.menuBarColorTemperature,
                  let t = controller.primaryTemperature else { return "" }
            return " · \(TemperatureColorBand.band(for: t).title)"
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
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// 打开设置窗口（经 AppDelegate 自建，避免 accessory + Settings 场景失效）
enum AppSettings {
    static func open() {
        Task { @MainActor in
            if let delegate = AppDelegate.shared {
                delegate.showSettingsWindow()
                return
            }
            // 兜底：尝试系统 Settings / Preferences
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
            if #available(macOS 14.0, *) {
                NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
            } else {
                NSApp.sendAction(Selector(("showPreferencesWindow:")), to: nil, from: nil)
            }
        }
    }
}

/// 主窗口「诊断」页 — 调试 / 权限 / SMC
struct DiagnosticsView: View {
    @ObservedObject var controller: FanController

    var body: some View {
        Form {
            Section("快捷") {
                Button {
                    AppSettings.open()
                } label: {
                    Label("打开设置…", systemImage: "gearshape")
                }
                .help("菜单栏显示、采样间隔等日常偏好")
            }

            Section("运行状态") {
                LabeledContent("平台", value: platformText)
                LabeledContent("SMC", value: controller.smcAvailable ? "已连接" : "不可用")
                LabeledContent("数据源", value: controller.dataSource)
                LabeledContent("Helper", value: controller.helperRunning ? "运行中" : "未运行")
                if let err = controller.lastError {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            Section("控制") {
                Button("立即刷新传感器") {
                    controller.refresh()
                }
                Button("恢复系统风扇控制") {
                    controller.restoreSystemControl()
                }
            }

            Section("写入权限 (Helper)") {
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
