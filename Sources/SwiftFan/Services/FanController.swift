import Foundation
import Combine
import AppKit

@MainActor
final class FanController: ObservableObject {
    static let shared = FanController()

    @Published private(set) var fans: [FanInfo] = []
    @Published private(set) var sensors: [TemperatureSensor] = []
    @Published private(set) var primaryTemperature: Double?
    @Published private(set) var smcAvailable = false
    @Published private(set) var lastError: String?
    @Published private(set) var isDemoMode = false
    @Published private(set) var platform: HardwarePlatform = .unknown
    @Published private(set) var appliedPercent: Double = 0
    @Published private(set) var dataSource: String = "—"
    @Published private(set) var diagnosticsText: String = ""
    @Published private(set) var helperRunning = false
    @Published private(set) var writeStatus: String = ""

    @Published var mode: ControlMode = .auto {
        didSet {
            guard !isLoadingSettings else { return }
            persistSettings()
            applyControl()
        }
    }

    @Published var manualPercent: Double = 40 {
        didSet {
            guard !isLoadingSettings else { return }
            if mode == .manual {
                persistSettings()
                applyControl()
            }
        }
    }

    @Published var selectedCurveID: UUID? {
        didSet {
            guard !isLoadingSettings else { return }
            persistSettings()
        }
    }

    @Published var curves: [FanCurve] = FanCurve.presets {
        didSet {
            guard !isLoadingSettings else { return }
            persistSettings()
        }
    }

    /// 菜单栏未展开时的后台刷新（默认 8s，1–15s）
    @Published var backgroundPollInterval: TimeInterval = 8.0 {
        didSet {
            guard !isLoadingSettings else { return }
            let clamped = Self.clamp(backgroundPollInterval, in: 1...15)
            if clamped != backgroundPollInterval {
                backgroundPollInterval = clamped
                return
            }
            persistSettings()
            restartTimer()
        }
    }

    /// 菜单栏弹出面板打开时（默认 2s，1–10s）
    @Published var menuBarPollInterval: TimeInterval = 2.0 {
        didSet {
            guard !isLoadingSettings else { return }
            let clamped = Self.clamp(menuBarPollInterval, in: 1...10)
            if clamped != menuBarPollInterval {
                menuBarPollInterval = clamped
                return
            }
            persistSettings()
            restartTimer()
        }
    }

    /// 主窗口打开时（默认 1s，1–5s）
    @Published var mainWindowPollInterval: TimeInterval = 1.0 {
        didSet {
            guard !isLoadingSettings else { return }
            let clamped = Self.clamp(mainWindowPollInterval, in: 1...5)
            if clamped != mainWindowPollInterval {
                mainWindowPollInterval = clamped
                return
            }
            persistSettings()
            restartTimer()
        }
    }

    /// 当前 UI 场景，决定使用哪一档刷新间隔
    @Published private(set) var uiActivity: UIActivity = .background {
        didSet {
            guard oldValue != uiActivity else { return }
            restartTimer()
        }
    }

    @Published var launchAtLogin = false {
        didSet {
            guard !isLoadingSettings else { return }
            persistSettings()
        }
    }

    enum UIActivity: String {
        case background      // 仅菜单栏图标
        case menuBarPopover  // 菜单栏面板打开
        case mainWindow      // 主窗口打开
    }

    @Published var menuBarDisplayMode: MenuBarDisplayMode = .iconTemp {
        didSet {
            guard !isLoadingSettings else { return }
            persistSettings()
            // 立刻通知菜单栏刷新（AppDelegate 也会 Combine 订阅）
            NotificationCenter.default.post(name: .swiftFanPreferencesDidChange, object: nil)
        }
    }

    /// 菜单栏温度彩色显示（按色阶着色）
    @Published var menuBarColorTemperature = false {
        didSet {
            guard !isLoadingSettings else { return }
            persistSettings()
            NotificationCenter.default.post(name: .swiftFanPreferencesDidChange, object: nil)
        }
    }

    private let smc = SMCService.shared
    private var timer: Timer?
    private let defaults = UserDefaults.standard
    private var writeDenied = false
    /// 加载 UserDefaults 时禁止 didSet 回写，避免用预设覆盖已保存曲线。
    /// 默认为 true：属性默认值赋值时的 didSet 也不会写盘，loadSettings 结束后再打开。
    private var isLoadingSettings = true

    private enum Keys {
        static let mode = "controlMode"
        static let manual = "manualPercent"
        static let curveID = "selectedCurveID"
        static let curves = "fanCurves"
        static let intervalBackground = "pollIntervalBackground"
        static let intervalMenuBar = "pollIntervalMenuBar"
        static let intervalMainWindow = "pollIntervalMainWindow"
        static let launch = "launchAtLogin"
        static let menuBarDisplay = "menuBarDisplayMode"
        static let menuBarColorTemp = "menuBarColorTemperature"
    }

    /// 当前生效的刷新间隔
    var activePollInterval: TimeInterval {
        switch uiActivity {
        case .mainWindow:
            return mainWindowPollInterval
        case .menuBarPopover:
            return menuBarPollInterval
        case .background:
            return backgroundPollInterval
        }
    }

    func setUIActivity(_ activity: UIActivity) {
        // 主窗口优先于菜单栏弹层
        if activity == .menuBarPopover, uiActivity == .mainWindow {
            return
        }
        uiActivity = activity
    }

    private static func clamp(_ value: TimeInterval, in range: ClosedRange<TimeInterval>) -> TimeInterval {
        min(range.upperBound, max(range.lowerBound, value))
    }

    /// 当前平均/主风扇转速（菜单栏显示用）
    var primaryFanRPM: Double? {
        guard !fans.isEmpty else { return nil }
        return fans.map(\.currentRPM).max()
    }

    var activeCurve: FanCurve {
        if let id = selectedCurveID, let curve = curves.first(where: { $0.id == id }) {
            return curve
        }
        return curves.first ?? .quiet
    }

    private init() {
        loadSettings()
        isLoadingSettings = false
        platform = smc.platform
        smcAvailable = smc.open()
        helperRunning = HelperClient.isRunning
        diagnosticsText = smc.diagnostics()
        refresh()
        restartTimer()
    }

    func refresh() {
        smcAvailable = smc.open()
        helperRunning = HelperClient.isRunning
        diagnosticsText = smc.diagnostics()

        var nextFans: [FanInfo] = []
        var nextSensors: [TemperatureSensor] = []
        var source = String(localized: "无数据")
        var hasSMCData = false

        if smcAvailable {
            nextFans = smc.readFans()
            nextSensors = smc.readTemperatures()
            if !nextFans.isEmpty || !nextSensors.isEmpty {
                source = "AppleSMC"
                hasSMCData = true
                isDemoMode = false
                lastError = nil
            }
        }

        // 热状态兜底（无精确温度时仍可驱动曲线）
        if nextSensors.isEmpty {
            if let approx = Self.approximateTemperatureFromThermalState() {
                nextSensors = [
                    TemperatureSensor(
                        id: "thermal",
                        key: "THER",
                        name: String(localized: "系统热状态估算"),
                        celsius: approx
                    )
                ]
                source = hasSMCData
                    ? String(format: String(localized: "%@+热状态"), source)
                    : String(localized: "热状态估算")
                lastError = smcAvailable
                    ? String(localized: "SMC 已连接但未读到温度 key，已用热状态估算")
                    : String(localized: "SMC 不可用，已用热状态估算")
            }
        }

        // 仍无风扇时不强制 demo，展示真实空状态 + 诊断
        if nextFans.isEmpty && nextSensors.isEmpty {
            isDemoMode = false
            dataSource = String(localized: "无数据")
            fans = []
            sensors = []
            primaryTemperature = nil
            lastError = smcAvailable
                ? String(localized: "SMC 已连接但无风扇/温度数据（见设置中的诊断）")
                : String(localized: "无法连接 AppleSMC")
            applyControl()
            return
        }

        fans = nextFans
        sensors = nextSensors
        primaryTemperature = smc.primaryTemperature() ?? nextSensors.map(\.celsius).max()
        dataSource = source
        isDemoMode = false
        applyControl()
    }

    func runDiagnostics() -> String {
        let text = smc.diagnostics()
        diagnosticsText = text
        return text
    }

    func selectCurve(_ curve: FanCurve) {
        selectedCurveID = curve.id
        if mode == .auto { applyControl() }
    }

    func updateCurve(_ curve: FanCurve) {
        guard let index = curves.firstIndex(where: { $0.id == curve.id }) else { return }
        var updated = curve
        updated.normalize()
        // 内容未变则跳过，避免无效写盘与刷新
        if curves[index] == updated { return }
        curves[index] = updated
        if mode == .auto { applyControl() }
    }

    func addCurve() {
        let curve = FanCurve(name: String(format: String(localized: "自定义 %lld"), curves.count + 1))
        curves.append(curve)
        selectedCurveID = curve.id
    }

    func deleteCurve(_ curve: FanCurve) {
        guard curves.count > 1 else { return }
        curves.removeAll { $0.id == curve.id }
        if selectedCurveID == curve.id {
            selectedCurveID = curves.first?.id
        }
    }

    /// 显式落盘（编辑结束 / 离开页面时调用）
    func flushSettings() {
        persistSettings()
        defaults.synchronize()
    }

    func restoreSystemControl() {
        mode = .system
        smc.releaseAllFans()
        writeDenied = false
        refresh()
    }

    // MARK: - Control

    private func applyControl() {
        guard let temp = primaryTemperature else {
            appliedPercent = fans.first?.percent ?? 0
            return
        }

        switch mode {
        case .auto:
            let percent = activeCurve.rpmPercent(for: temp)
            appliedPercent = percent
            applyPercentToFans(percent)
        case .manual:
            appliedPercent = manualPercent
            applyPercentToFans(manualPercent)
        case .system:
            appliedPercent = fans.first?.percent ?? 0
            smc.releaseAllFans()
            writeDenied = false
        }
    }

    private func applyPercentToFans(_ percent: Double) {
        guard !fans.isEmpty else { return }
        guard mode != .system else { return }

        helperRunning = HelperClient.isRunning

        // 无 helper 且曾被拒绝时，避免每 2 秒刷失败
        if writeDenied && !helperRunning {
            return
        }

        var anySuccess = false
        var anyAttempt = false
        for fan in fans {
            let rpm = FanInfo.rpm(fromPercent: percent, min: fan.minRPM, max: fan.maxRPM)
            anyAttempt = true
            if smc.setFanTargetRPM(fan.id, rpm: rpm) {
                anySuccess = true
            }
            writeStatus = smc.lastWriteStatus
        }

        if anyAttempt && !anySuccess {
            writeDenied = true
            if helperRunning {
                lastError = String(format: String(localized: "Helper 写入失败：%@"), smc.lastWriteStatus)
            } else {
                lastError = String(localized: "风扇写入需要 root Helper（与 iStat 相同）。请到「设置」安装 Helper。")
            }
        } else if anySuccess {
            writeDenied = false
            lastError = nil
        }

        let refreshed = smc.readFans()
        if !refreshed.isEmpty {
            fans = refreshed
        }
    }

    func installHelper() -> String {
        guard let url = HelperClient.resolveHelperBinary() else {
            let msg = String(localized: "未找到 SwiftFanHelper，请先执行：swift build -c release")
            lastError = msg
            return msg
        }
        let result = HelperClient.installHelper(from: url)
        helperRunning = HelperClient.isRunning
        writeDenied = false
        lastError = result.0 ? nil : result.1
        writeStatus = result.1
        if result.0 {
            refresh()
            applyControl()
        }
        return result.1
    }

    func uninstallHelper() -> String {
        let result = HelperClient.uninstallHelper()
        helperRunning = false
        writeDenied = false
        writeStatus = result.1
        return result.1
    }

    func refreshHelperStatus() {
        helperRunning = HelperClient.isRunning
    }

    /// 恢复全部用户可配置参数为默认值（含曲线预设）
    func resetToDefaults() {
        isLoadingSettings = true
        mode = .auto
        manualPercent = 40
        curves = FanCurve.presets
        selectedCurveID = FanCurve.presets.first?.id
        backgroundPollInterval = 8
        menuBarPollInterval = 2
        mainWindowPollInterval = 1
        launchAtLogin = false
        menuBarDisplayMode = .iconTemp
        menuBarColorTemperature = false
        writeDenied = false
        lastError = nil
        writeStatus = ""
        isLoadingSettings = false

        persistSettings()
        defaults.synchronize()
        restartTimer()
        applyControl()
        NotificationCenter.default.post(name: .swiftFanPreferencesDidChange, object: nil)
    }

    // MARK: - Timer

    private func restartTimer() {
        timer?.invalidate()
        let interval = activePollInterval
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
        // 切到更快档位时立刻采一次，避免等满一个周期
        if uiActivity != .background {
            refresh()
        }
    }

    // MARK: - Thermal fallback

    /// 将 ProcessInfo.thermalState 映射为大致温度，保证曲线模式在无 SMC 温度时也能工作
    private static func approximateTemperatureFromThermalState() -> Double? {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return 45
        case .fair: return 62
        case .serious: return 78
        case .critical: return 92
        @unknown default: return 55
        }
    }

    // MARK: - Persistence

    private func loadSettings() {
        isLoadingSettings = true
        defer { isLoadingSettings = false }

        // 先加载曲线，再加载其它项，避免 didSet 用预设覆盖磁盘数据
        if let data = defaults.data(forKey: Keys.curves),
           let decoded = try? JSONDecoder().decode([FanCurve].self, from: data),
           !decoded.isEmpty {
            // 预设名称随界面语言本地化（中英文之间可来回迁移）
            curves = decoded.map { curve in
                var migrated = curve
                migrated.name = Self.localizedCurveName(curve.name)
                return migrated
            }
        }

        if let idString = defaults.string(forKey: Keys.curveID),
           let id = UUID(uuidString: idString),
           curves.contains(where: { $0.id == id }) {
            selectedCurveID = id
        } else {
            selectedCurveID = curves.first?.id
        }

        if let raw = defaults.string(forKey: Keys.mode), let m = ControlMode(rawValue: raw) {
            mode = m
        }
        manualPercent = defaults.object(forKey: Keys.manual) as? Double ?? 40

        // 三档刷新间隔
        backgroundPollInterval = Self.clamp(
            defaults.object(forKey: Keys.intervalBackground) as? Double ?? 8.0,
            in: 1...15
        )
        menuBarPollInterval = Self.clamp(
            defaults.object(forKey: Keys.intervalMenuBar) as? Double ?? 2.0,
            in: 1...10
        )
        mainWindowPollInterval = Self.clamp(
            defaults.object(forKey: Keys.intervalMainWindow) as? Double ?? 1.0,
            in: 1...5
        )

        launchAtLogin = defaults.bool(forKey: Keys.launch)
        if let raw = defaults.string(forKey: Keys.menuBarDisplay),
           let display = MenuBarDisplayMode(rawValue: raw) {
            menuBarDisplayMode = display
        }
        menuBarColorTemperature = defaults.bool(forKey: Keys.menuBarColorTemp)
    }

    /// 预设曲线名称的中英双向迁移
    private static func localizedCurveName(_ name: String) -> String {
        let presets: [(zh: String, en: String)] = [
            ("静音", "Quiet"),
            ("均衡", "Balanced"),
            ("性能", "Performance")
        ]
        for preset in presets where name == preset.zh || name == preset.en {
            return NSLocalizedString(preset.zh, comment: "")
        }
        return name
    }

    private func persistSettings() {
        guard !isLoadingSettings else { return }
        defaults.set(mode.rawValue, forKey: Keys.mode)
        defaults.set(manualPercent, forKey: Keys.manual)
        defaults.set(backgroundPollInterval, forKey: Keys.intervalBackground)
        defaults.set(menuBarPollInterval, forKey: Keys.intervalMenuBar)
        defaults.set(mainWindowPollInterval, forKey: Keys.intervalMainWindow)
        defaults.set(launchAtLogin, forKey: Keys.launch)
        defaults.set(selectedCurveID?.uuidString, forKey: Keys.curveID)
        defaults.set(menuBarDisplayMode.rawValue, forKey: Keys.menuBarDisplay)
        defaults.set(menuBarColorTemperature, forKey: Keys.menuBarColorTemp)
        if let data = try? JSONEncoder().encode(curves) {
            defaults.set(data, forKey: Keys.curves)
        }
    }
}

extension Notification.Name {
    static let swiftFanPreferencesDidChange = Notification.Name("me.whynbnb.SwiftFan.preferencesDidChange")
}
