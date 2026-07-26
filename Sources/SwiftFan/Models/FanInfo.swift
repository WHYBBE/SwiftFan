import Foundation

struct FanInfo: Identifiable, Equatable {
    let id: Int
    var name: String
    var currentRPM: Double
    var minRPM: Double
    var maxRPM: Double
    var targetRPM: Double
    var isForced: Bool

    var percent: Double {
        let span = maxRPM - minRPM
        guard span > 0 else { return 0 }
        return min(100, max(0, (currentRPM - minRPM) / span * 100))
    }

    static func rpm(fromPercent percent: Double, min minRPM: Double, max maxRPM: Double) -> Double {
        let p = Swift.min(100, Swift.max(0, percent)) / 100
        return minRPM + (maxRPM - minRPM) * p
    }

    /// 持续高转速提示阈值（避免误拖到过高转速）
    static let highRPMWarningThreshold: Double = 3000
}

struct TemperatureSensor: Identifiable, Equatable {
    let id: String
    let key: String
    let name: String
    var celsius: Double
}

enum ControlMode: String, Codable, CaseIterable, Identifiable {
    case auto
    case manual
    case system

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "自动曲线"
        case .manual: return "手动"
        case .system: return "系统默认"
        }
    }
}

enum HardwarePlatform: String {
    case appleSilicon
    case intel
    case unknown
}
