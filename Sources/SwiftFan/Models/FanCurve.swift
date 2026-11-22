import Foundation

struct CurvePoint: Identifiable, Codable, Equatable, Hashable {
    var id: UUID
    var temperature: Double
    var rpmPercent: Double

    init(id: UUID = UUID(), temperature: Double, rpmPercent: Double) {
        self.id = id
        self.temperature = temperature
        self.rpmPercent = min(100, max(0, rpmPercent))
    }
}

struct FanCurve: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String
    var points: [CurvePoint]
    var isDefault: Bool

    init(
        id: UUID = UUID(),
        name: String,
        points: [CurvePoint] = FanCurve.defaultPoints,
        isDefault: Bool = false
    ) {
        self.id = id
        self.name = name
        self.points = points.sorted { $0.temperature < $1.temperature }
        self.isDefault = isDefault
    }

    static let defaultPoints: [CurvePoint] = [
        CurvePoint(temperature: 40, rpmPercent: 20),
        CurvePoint(temperature: 50, rpmPercent: 30),
        CurvePoint(temperature: 60, rpmPercent: 45),
        CurvePoint(temperature: 70, rpmPercent: 65),
        CurvePoint(temperature: 80, rpmPercent: 85),
        CurvePoint(temperature: 90, rpmPercent: 100)
    ]

    static let quiet = FanCurve(
        name: String(localized: "静音"),
        points: [
            CurvePoint(temperature: 45, rpmPercent: 15),
            CurvePoint(temperature: 55, rpmPercent: 25),
            CurvePoint(temperature: 65, rpmPercent: 40),
            CurvePoint(temperature: 75, rpmPercent: 60),
            CurvePoint(temperature: 85, rpmPercent: 80),
            CurvePoint(temperature: 95, rpmPercent: 100)
        ],
        isDefault: true
    )

    static let balanced = FanCurve(
        name: String(localized: "均衡"),
        points: defaultPoints
    )

    static let performance = FanCurve(
        name: String(localized: "性能"),
        points: [
            CurvePoint(temperature: 35, rpmPercent: 35),
            CurvePoint(temperature: 45, rpmPercent: 50),
            CurvePoint(temperature: 55, rpmPercent: 65),
            CurvePoint(temperature: 65, rpmPercent: 80),
            CurvePoint(temperature: 75, rpmPercent: 95),
            CurvePoint(temperature: 85, rpmPercent: 100)
        ]
    )

    static let presets: [FanCurve] = [.quiet, .balanced, .performance]

    /// 根据温度线性插值得到目标转速百分比 (0–100)
    func rpmPercent(for temperature: Double) -> Double {
        let sorted = points.sorted { $0.temperature < $1.temperature }
        guard !sorted.isEmpty else { return 50 }

        if temperature <= sorted.first!.temperature {
            return sorted.first!.rpmPercent
        }
        if temperature >= sorted.last!.temperature {
            return sorted.last!.rpmPercent
        }

        for index in 0..<(sorted.count - 1) {
            let lower = sorted[index]
            let upper = sorted[index + 1]
            if temperature >= lower.temperature && temperature <= upper.temperature {
                let span = upper.temperature - lower.temperature
                guard span > 0 else { return lower.rpmPercent }
                let t = (temperature - lower.temperature) / span
                return lower.rpmPercent + t * (upper.rpmPercent - lower.rpmPercent)
            }
        }
        return sorted.last!.rpmPercent
    }

    mutating func normalize() {
        points = points
            .sorted { $0.temperature < $1.temperature }
            .map { CurvePoint(id: $0.id, temperature: $0.temperature, rpmPercent: min(100, max(0, $0.rpmPercent))) }
    }
}
