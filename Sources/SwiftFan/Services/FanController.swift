import Foundation
import Combine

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
        if !smcAvailable {
            isDemoMode = true
            lastError = "无法连接 AppleSMC，已进入演示模式"
            seedDemoData()
        }
        refresh()
        restartTimer()
    }

    func refresh() {
        if isDemoMode {
            updateDemoData()
            applyControl()
            return
        }

        guard smc.open() else {
            smcAvailable = false
            isDemoMode = true
            lastError = "SMC 连接失败"
            seedDemoData()
            return
        }

        smcAvailable = true
        fans = smc.readFans()
        sensors = smc.readTemperatures()
        primaryTemperature = smc.primaryTemperature() ?? sensors.map(\.celsius).max()
        applyControl()
    }

    func selectCurve(_ curve: FanCurve) {
        selectedCurveID = curve.id
        if mode == .auto {
            applyControl()
        }
    }

    func updateCurve(_ curve: FanCurve) {
        if let index = curves.firstIndex(where: { $0.id == curve.id }) {
            var updated = curve
            updated.normalize()
            curves[index] = updated
        }
        if mode == .auto {
            applyControl()
        }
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
        if !isDemoMode {
            smc.releaseAllFans()
        }
        refresh()
    }

    // MARK: - Control

    private func applyControl() {
        guard let temp = primaryTemperature else { return }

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
            if !isDemoMode {
                smc.releaseAllFans()
            }
        }
    }

    private func applyPercentToFans(_ percent: Double) {
        if isDemoMode {
            fans = fans.map { fan in
                var copy = fan
                copy.targetRPM = FanInfo.rpm(fromPercent: percent, min: copy.minRPM, max: copy.maxRPM)
                // 模拟转速缓慢接近目标
                copy.currentRPM = copy.currentRPM * 0.7 + copy.targetRPM * 0.3
                copy.isForced = mode != .system
                return copy
            }
            return
        }

        for fan in fans {
            let rpm = FanInfo.rpm(fromPercent: percent, min: fan.minRPM, max: fan.maxRPM)
            let ok = smc.setFanTargetRPM(fan.id, rpm: rpm)
            if !ok {
                lastError = "写入风扇 \(fan.name) 失败（可能需要 root 或 Apple Silicon 受限）"
            }
        }
        fans = smc.readFans()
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

    // MARK: - Demo

    private func seedDemoData() {
        fans = [
            FanInfo(id: 0, name: "Left Fan", currentRPM: 2200, minRPM: 1200, maxRPM: 5900, targetRPM: 2200, isForced: false),
            FanInfo(id: 1, name: "Right Fan", currentRPM: 2100, minRPM: 1200, maxRPM: 5900, targetRPM: 2100, isForced: false)
        ]
        primaryTemperature = 58
        sensors = [
            TemperatureSensor(id: "TC0P", key: "TC0P", name: "CPU 附近", celsius: 58),
            TemperatureSensor(id: "TG0P", key: "TG0P", name: "GPU 附近", celsius: 52),
            TemperatureSensor(id: "Ts0P", key: "Ts0P", name: "皮肤", celsius: 38)
        ]
    }

    private func updateDemoData() {
        let base = primaryTemperature ?? 55
        // 轻微波动
        let delta = Double.random(in: -0.8...0.8)
        let next = min(95, max(35, base + delta))
        primaryTemperature = next
        sensors = sensors.map { sensor in
            var s = sensor
            if sensor.key.hasPrefix("TC") {
                s.celsius = next
            } else if sensor.key.hasPrefix("TG") {
                s.celsius = next - 5 + Double.random(in: -0.5...0.5)
            } else {
                s.celsius = max(30, next - 18 + Double.random(in: -0.3...0.3))
            }
            return s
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
