import SwiftUI
import AppKit

/// 系统设置窗口（⌘,）— 日常偏好
struct PreferencesView: View {
    @ObservedObject var controller: FanController
    @State private var confirmReset = false

    var body: some View {
        TabView {
            generalTab
                .tabItem { Label("通用", systemImage: "gearshape") }

            menuBarTab
                .tabItem { Label("菜单栏", systemImage: "menubar.rectangle") }
        }
        .frame(width: 480, height: 420)
        .alert("重置为默认参数？", isPresented: $confirmReset) {
            Button("取消", role: .cancel) {}
            Button("重置", role: .destructive) {
                controller.resetToDefaults()
            }
        } message: {
            Text("将恢复刷新间隔、菜单栏显示、控制模式与风扇曲线预设。此操作不可撤销。")
        }
    }

    private var generalTab: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    pollRow(
                        title: String(localized: "菜单栏收起"),
                        subtitle: String(localized: "仅状态栏图标时 · 默认 8 秒"),
                        value: $controller.backgroundPollInterval,
                        range: 1...15,
                        defaultValue: 8
                    )
                    Divider()
                    pollRow(
                        title: String(localized: "菜单栏展开"),
                        subtitle: String(localized: "弹出面板打开时 · 默认 2 秒"),
                        value: $controller.menuBarPollInterval,
                        range: 1...10,
                        defaultValue: 2
                    )
                    Divider()
                    pollRow(
                        title: String(localized: "主窗口"),
                        subtitle: String(localized: "主界面打开时 · 默认 1 秒"),
                        value: $controller.mainWindowPollInterval,
                        range: 1...5,
                        defaultValue: 1
                    )
                }
                Text(String(format: String(localized: "当前生效：%@ · %.0f 秒"),
                            activityLabel, controller.activePollInterval))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("刷新间隔")
            } footer: {
                Text("主窗口优先于菜单栏面板；均未打开时使用「菜单栏收起」间隔，以降低后台占用。")
            }

            Section("风扇控制") {
                Button("恢复系统风扇控制") {
                    controller.restoreSystemControl()
                }
                Text("过高的持续转速会增加噪音与功耗；过低可能导致过热降频。请根据机型合理设置曲线。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("重置") {
                Button("重置为默认参数…", role: .destructive) {
                    confirmReset = true
                }
                Text("包括刷新间隔、菜单栏显示、控制模式与全部风扇曲线。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private var activityLabel: String {
        switch controller.uiActivity {
        case .background: return String(localized: "菜单栏收起")
        case .menuBarPopover: return String(localized: "菜单栏展开")
        case .mainWindow: return String(localized: "主窗口")
        }
    }

    private func pollRow(
        title: String,
        subtitle: String,
        value: Binding<TimeInterval>,
        range: ClosedRange<TimeInterval>,
        defaultValue: TimeInterval
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(String(format: String(localized: "%lld 秒"), Int(value.wrappedValue)))
                    .font(.body.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 40, alignment: .trailing)

                Button {
                    value.wrappedValue = defaultValue
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderless)
                .help(Text(String(format: String(localized: "恢复默认 %lld 秒"), Int(defaultValue))))
                .disabled(value.wrappedValue == defaultValue)
                .opacity(value.wrappedValue == defaultValue ? 0.35 : 1)
            }
            Slider(value: value, in: range, step: 1)
        }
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
        case .iconOnly:
            return String(format: String(localized: "预览：[风扇图标]%@"), colorNote)
        case .iconTemp:
            return String(format: String(localized: "预览：[图标] %@%@"), temp, colorNote)
        case .iconRPM:
            return String(format: String(localized: "预览：[图标] %@"), rpm)
        case .iconTempRPM:
            return String(format: String(localized: "预览：[图标] %@ %@%@"), temp, rpm, colorNote)
        case .tempRPM:
            return String(format: String(localized: "预览：%@ %@%@"), temp, rpm, colorNote)
        }
    }

    private func colorLegendRow(_ band: TemperatureColorBand) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(Color(nsColor: band.nsColor))
                .frame(width: 8, height: 8)
            Text(String(format: String(localized: "%@：%@"), band.title, band.rangeDescription))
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

/// 关于面板（使用系统标准面板，带图标/版本/MIT/GitHub）
enum AppAbout {
    static let githubURL = "https://github.com/whynbnb/SwiftFan"

    @MainActor
    static func show() {
        // 图标：优先系统已加载的应用图标（.icns / 资源目录），否则用风扇符号占位
        let icon: NSImage = {
            if let appIcon = NSApplication.shared.applicationIconImage,
               appIcon.size.width > 1 {
                return appIcon
            }
            if let named = NSImage(named: "AppIcon") { return named }
            if let symbol = NSImage(systemSymbolName: "fan.fill", accessibilityDescription: "SwiftFan") {
                symbol.size = NSSize(width: 128, height: 128)
                return symbol
            }
            return NSImage(size: NSSize(width: 128, height: 128))
        }()

        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.1"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"

        let credits = NSMutableAttributedString()
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: para
        ]
        credits.append(NSAttributedString(string: String(localized: "基于 Swift / SwiftUI 的 macOS 风扇控制工具") + "\n\n", attributes: attrs))
        credits.append(NSAttributedString(string: "MIT License\n", attributes: attrs))
        credits.append(NSAttributedString(
            string: githubURL,
            attributes: [
                .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
                .link: URL(string: githubURL)!,
                .paragraphStyle: para
            ]
        ))

        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "SwiftFan",
            .applicationVersion: version,
            .version: build,
            .applicationIcon: icon,
            .credits: credits
        ])
        NSApp.activate(ignoringOtherApps: true)
    }
}

/// 主窗口「诊断」页 — 调试 / 权限 / SMC
struct DiagnosticsView: View {
    @ObservedObject var controller: FanController
    @State private var confirmReset = false

    var body: some View {
        Form {
            Section("快捷") {
                Button {
                    AppSettings.open()
                } label: {
                    Label("打开设置…", systemImage: "gearshape")
                }
                .help("菜单栏显示、采样间隔等日常偏好")

                Button {
                    AppAbout.show()
                } label: {
                    Label("关于 SwiftFan", systemImage: "info.circle")
                }
                .help("版本、许可与项目主页")
            }

            Section("运行状态") {
                LabeledContent("平台", value: platformText)
                LabeledContent("SMC", value: controller.smcAvailable
                               ? String(localized: "已连接")
                               : String(localized: "不可用"))
                LabeledContent("数据源", value: controller.dataSource)
                LabeledContent("Helper", value: controller.helperRunning
                               ? String(localized: "运行中")
                               : String(localized: "未运行"))
                LabeledContent("刷新", value: "\(activityLabel) · \(Int(controller.activePollInterval))s")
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
                Button("重置为默认参数…", role: .destructive) {
                    confirmReset = true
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
                Text(controller.diagnosticsText.isEmpty
                     ? String(localized: "暂无")
                     : controller.diagnosticsText)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
        .padding()
        .alert("重置为默认参数？", isPresented: $confirmReset) {
            Button("取消", role: .cancel) {}
            Button("重置", role: .destructive) {
                controller.resetToDefaults()
            }
        } message: {
            Text("将恢复刷新间隔、菜单栏显示、控制模式与风扇曲线预设。")
        }
    }

    private var platformText: String {
        switch controller.platform {
        case .appleSilicon: return "Apple Silicon"
        case .intel: return "Intel"
        case .unknown: return String(localized: "未知")
        }
    }

    private var activityLabel: String {
        switch controller.uiActivity {
        case .background: return String(localized: "菜单栏收起")
        case .menuBarPopover: return String(localized: "菜单栏展开")
        case .mainWindow: return String(localized: "主窗口")
        }
    }
}
