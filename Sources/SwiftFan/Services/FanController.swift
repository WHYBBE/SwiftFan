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

    @Published var mode: ControlMode = .auto {
        didSet { persistSettings(); applyControl() }
    }

    @Published var manualPercent: Double = 40 {
        didSet {
            if mode == .manual {
                persistSettings()
                applyControl()
            }
        }
    }

    @Published var selectedCurveID: UUID? {
        didSet { persistSettings() }
    }

    @Published var curves: [FanCurve] = FanCurve.presets {
        didSet { persistSettings() }
    }

    @Published var pollInterval: TimeInterval = 2.0 {
        didSet {
            persistSettings()
            restartTimer()
        }
    }

    @Published var launchAtLogin = false {
        didSet { persistSettings() }
    }

    private let smc = SMCService.shared
    private var timer: Timer?
    private let defaults = UserDefaults.standard
    private var writeDenied = false

    private enum Keys {
        static let mode = "controlMode"
        static let manual = "manualPercent"
        static let curveID = "selectedCurveID"
        static let curves = "fanCurves"
        static let interval = "pollInterval"
        static let launch = "launchAtLogin"
    }

    var activeCurve: FanCurve {
        if let id = selectedCurveID, let curve = curves.first(where: { $0.id == id }) {
            return curve
        }
        return curves.first ?? .quiet
    }

    private init() {
        loadSettings()
        platform = smc.platform
        smcAvailable = smc.open()
        diagnosticsText = smc.diagnostics()
        refresh()
        restartTimer()
    }

    func refresh() {
        smcAvailable = smc.open()
        diagnosticsText = smc.diagnostics()

        var nextFans: [FanInfo] = []
        var nextSensors: [TemperatureSensor] = []
        var source = "无数据"

        if smcAvailable {
            nextFans = smc.readFans()
            nextSensors = smc.readTemperatures()
            if !nextFans.isEmpty || !nextSensors.isEmpty {
                source = "AppleSMC"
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
                        name: "系统热状态估算",
                        celsius: approx
                    )
                ]
                source = source == "无数据" ? "热状态估算" : source + "+热状态"
                lastError = smcAvailable
                    ? "SMC 已连接但未读到温度 key，已用热状态估算"
                    : "SMC 不可用，已用热状态估算"
            }
        }

        // 仍无风扇时不强制 demo，展示真实空状态 + 诊断
        if nextFans.isEmpty && nextSensors.isEmpty {
            isDemoMode = false
            dataSource = "无数据"
            fans = []
            sensors = []
            primaryTemperature = nil
            lastError = smcAvailable
                ? "SMC 已连接但无风扇/温度数据（见设置中的诊断）"
                : "无法连接 AppleSMC"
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
        if let index = curves.firstIndex(where: { $0.id == curve.id }) {
            var updated = curve
            updated.normalize()
            curves[index] = updated
        }
        if mode == .auto { applyControl() }
    }

    func addCurve() {
        let curve = FanCurve(name: "自定义 \(curves.count + 1)")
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

        if writeDenied {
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
        }

        if anyAttempt && !anySuccess {
            writeDenied = true
            lastError = "风扇写入被拒绝（Apple Silicon 常见限制）。读数仍可用；控制需第三方驱动或仅 Intel 有效。"
        }

        // 写后重读
        let refreshed = smc.readFans()
        if !refreshed.isEmpty {
            fans = refreshed
        }
    }

    // MARK: - Timer

    private func restartTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: pollInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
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
        if let raw = defaults.string(forKey: Keys.mode), let m = ControlMode(rawValue: raw) {
            mode = m
        }
        manualPercent = defaults.object(forKey: Keys.manual) as? Double ?? 40
        pollInterval = defaults.object(forKey: Keys.interval) as? Double ?? 2.0
        launchAtLogin = defaults.bool(forKey: Keys.launch)

        if let data = defaults.data(forKey: Keys.curves),
           let decoded = try? JSONDecoder().decode([FanCurve].self, from: data),
           !decoded.isEmpty {
            curves = decoded
        }

        if let idString = defaults.string(forKey: Keys.curveID),
           let id = UUID(uuidString: idString) {
            selectedCurveID = id
        } else {
            selectedCurveID = curves.first?.id
        }
    }

    private func persistSettings() {
        defaults.set(mode.rawValue, forKey: Keys.mode)
        defaults.set(manualPercent, forKey: Keys.manual)
        defaults.set(pollInterval, forKey: Keys.interval)
        defaults.set(launchAtLogin, forKey: Keys.launch)
        defaults.set(selectedCurveID?.uuidString, forKey: Keys.curveID)
        if let data = try? JSONEncoder().encode(curves) {
            defaults.set(data, forKey: Keys.curves)
        }
    }
}
