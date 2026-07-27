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

    var category: SensorCategory {
        SensorCategory.classify(key: key, name: name)
    }
}

enum SensorCategory: String, CaseIterable, Identifiable, Comparable {
    case cpu
    case gpu
    case memory
    case storage
    case skin
    case ambient
    case power
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cpu: return "CPU / SoC"
        case .gpu: return "GPU"
        case .memory: return "内存"
        case .storage: return "存储"
        case .skin: return "机身 / 皮肤"
        case .ambient: return "环境"
        case .power: return "电源 / 电池"
        case .other: return "其他"
        }
    }

    var icon: String {
        switch self {
        case .cpu: return "cpu"
        case .gpu: return "rectangle.3.group"
        case .memory: return "memorychip"
        case .storage: return "internaldrive"
        case .skin: return "laptopcomputer"
        case .ambient: return "thermometer.medium"
        case .power: return "bolt.fill"
        case .other: return "ellipsis.circle"
        }
    }

    private var sortOrder: Int {
        switch self {
        case .cpu: return 0
        case .gpu: return 1
        case .memory: return 2
        case .storage: return 3
        case .skin: return 4
        case .ambient: return 5
        case .power: return 6
        case .other: return 7
        }
    }

    static func < (lhs: SensorCategory, rhs: SensorCategory) -> Bool {
        lhs.sortOrder < rhs.sortOrder
    }

    static func classify(key: String, name: String) -> SensorCategory {
        let k = key
        let n = name.lowercased()
        if k.hasPrefix("Tp") || k.hasPrefix("TC") || k.hasPrefix("Te") || n.contains("cpu") || n.contains("soc") || n.contains("efficiency") {
            return .cpu
        }
        if k.hasPrefix("Tg") || k.hasPrefix("TG") || n.contains("gpu") {
            return .gpu
        }
        if k.hasPrefix("Tm") || n.contains("memory") || n.contains("内存") {
            return .memory
        }
        if k.hasPrefix("TH") || n.contains("nand") || n.contains("ssd") || n.contains("存储") {
            return .storage
        }
        if k.hasPrefix("Ts") || n.contains("skin") || n.contains("皮肤") {
            return .skin
        }
        if k.hasPrefix("Ta") || k.hasPrefix("TA") || n.contains("ambient") || n.contains("环境") {
            return .ambient
        }
        if k.hasPrefix("TB") || k.hasPrefix("TW") || n.contains("battery") || n.contains("power") || n.contains("电池") || n.contains("电源") || n.contains("wifi") {
            return .power
        }
        return .other
    }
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

/// 菜单栏状态项显示模式
enum MenuBarDisplayMode: String, CaseIterable, Identifiable, Codable {
    case iconOnly
    case iconTemp
    case iconRPM
    case iconTempRPM
    case tempRPM

    var id: String { rawValue }

    var title: String {
        switch self {
        case .iconOnly: return "仅图标"
        case .iconTemp: return "图标 + 温度"
        case .iconRPM: return "图标 + 转速"
        case .iconTempRPM: return "图标 + 温度 + 转速"
        case .tempRPM: return "温度 + 转速"
        }
    }

    var showsIcon: Bool {
        switch self {
        case .tempRPM: return false
        default: return true
        }
    }
}
