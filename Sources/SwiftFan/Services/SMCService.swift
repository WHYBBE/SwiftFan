import Foundation
import IOKit
import CSMC

/// 通过 C bridge 访问 AppleSMC（保证结构体布局与 selector 正确）。
@MainActor
final class SMCService {
    static let shared = SMCService()

    private var connection: io_connect_t = 0
    private(set) var isOpen = false
    private(set) var platform: HardwarePlatform = .unknown
    private(set) var lastStatus: String = ""
    private(set) var structSize: Int = 0

    private init() {
        platform = Self.detectPlatform()
        structSize = Int(SMCBridgeStructSize())
    }

    @discardableResult
    func open() -> Bool {
        if isOpen { return true }
        var conn: io_connect_t = 0
        let kr = SMCBridgeOpen(&conn)
        if kr == KERN_SUCCESS {
            connection = conn
            isOpen = true
            lastStatus = String(format: String(localized: "SMC 已连接 (struct %dB)"), structSize)
            return true
        }
        lastStatus = String(format: String(localized: "IOServiceOpen 失败: %d"), kr)
        isOpen = false
        return false
    }

    func close() {
        if isOpen {
            SMCBridgeClose(connection)
            connection = 0
            isOpen = false
        }
    }

    // MARK: - Fans

    func fanCount() -> Int {
        if let v = readUInt8("FNum") {
            return Int(v)
        }
        var count = 0
        for i in 0..<8 {
            if keyExists(fanKey(i, "Ac")) || keyExists(fanKey(i, "Tg")) || keyExists(fanKey(i, "Mn")) {
                count = i + 1
            } else if count > 0 {
                break
            }
        }
        return count
    }

    func readFans() -> [FanInfo] {
        let count = fanCount()
        guard count > 0 else { return [] }

        var fans: [FanInfo] = []
        for index in 0..<count {
            let name = readFanName(index) ?? "Fan \(index + 1)"
            let current = readNumeric(fanKey(index, "Ac")) ?? 0
            let minRPM = readNumeric(fanKey(index, "Mn")) ?? 1000
            let maxRPM = readNumeric(fanKey(index, "Mx")) ?? 6000
            let target = readNumeric(fanKey(index, "Tg")) ?? current
            let mode = readUInt8(fanKey(index, "Md")) ?? 0

            fans.append(
                FanInfo(
                    id: index,
                    name: name,
                    currentRPM: current,
                    minRPM: minRPM,
                    maxRPM: max(maxRPM, minRPM + 1),
                    targetRPM: target,
                    isForced: mode != 0
                )
            )
        }
        return fans
    }

    /// 最近一次写入诊断
    private(set) var lastWriteStatus: String = ""

    var canWriteViaHelper: Bool { HelperClient.isRunning }

    func setFanForced(_ index: Int, forced: Bool) -> Bool {
        if !forced {
            return releaseFanControl(index)
        }
        // 强制模式通常与 SET 目标转速一起完成；单独 force 直接写 Md
        if HelperClient.isRunning {
            // helper 无独立 FORCE 命令时，用当前目标转速触发 SET
            let rpm = readNumeric(fanKey(index, "Tg")) ?? readNumeric(fanKey(index, "Ac")) ?? 2000
            return setFanTargetRPM(index, rpm: rpm)
        }
        let ok = writeBytes(fanKey(index, "Md"), bytes: [1])
        lastWriteStatus = ok ? "direct Md=1" : "direct Md failed: \(lastWriteStatus)"
        return ok
    }

    func setFanTargetRPM(_ index: Int, rpm: Double) -> Bool {
        // 1) root helper（与 iStat Menus daemon 同思路）
        if HelperClient.isRunning {
            let ok = HelperClient.setFan(index: index, rpm: rpm)
            lastWriteStatus = ok ? "helper SET \(index)=\(Int(rpm))" : "helper SET failed"
            if ok { return true }
        }

        // 2) 直接写（通常需 root；普通用户会得到 kIOReturnNotPrivileged）
        _ = writeBytes(fanKey(index, "Md"), bytes: [1])
        let key = fanKey(index, "Tg")
        let ok: Bool
        if let type = keyType(key) {
            let t = type.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("flt") {
                ok = writeFloat(key, value: Float(rpm))
            } else if t == "fpe2" {
                ok = writeFPE2(key, value: Float(rpm))
            } else {
                ok = writeFloat(key, value: Float(rpm)) || writeFPE2(key, value: Float(rpm))
            }
        } else {
            ok = writeFloat(key, value: Float(rpm)) || writeFPE2(key, value: Float(rpm))
        }
        if !ok && !HelperClient.isRunning {
            lastWriteStatus = String(format: String(localized: "需要安装 Helper（root）：%@"), lastWriteStatus)
        }
        return ok
    }

    func releaseFanControl(_ index: Int) -> Bool {
        if HelperClient.isRunning {
            let ok = HelperClient.releaseFan(index: index)
            lastWriteStatus = ok ? "helper RELEASE \(index)" : "helper RELEASE failed"
            if ok { return true }
        }
        return writeBytes(fanKey(index, "Md"), bytes: [0])
    }

    func releaseAllFans() {
        if HelperClient.isRunning {
            if HelperClient.releaseAll() {
                lastWriteStatus = "helper RELEASEALL"
                return
            }
        }
        for index in 0..<max(fanCount(), 2) {
            _ = writeBytes(fanKey(index, "Md"), bytes: [0])
        }
    }

    // MARK: - Temperatures

    func readTemperatures() -> [TemperatureSensor] {
        guard isOpen || open() else { return [] }

        var sensors: [TemperatureSensor] = []
        var seen = Set<String>()

        for item in Self.temperatureKeys {
            if seen.contains(item.key) { continue }
            if let value = readTemperature(item.key), value.isFinite, value > -5, value < 125 {
                seen.insert(item.key)
                sensors.append(
                    TemperatureSensor(id: item.key, key: item.key, name: item.name, celsius: value)
                )
            }
        }
        return sensors.sorted { $0.celsius > $1.celsius }
    }

    func primaryTemperature() -> Double? {
        let sensors = readTemperatures()
        guard !sensors.isEmpty else { return nil }

        let preferred = [
            "Tp01", "Tp05", "Tp09", "Tp0T", "Tp0A", "Tp0b", "Te05", "Te0L",
            "TC0P", "TC0E", "TC0F", "TC0D", "TCXC", "Tg05", "TG0P"
        ]
        for key in preferred {
            if let s = sensors.first(where: { $0.key == key }) {
                return s.celsius
            }
        }
        let cpu = sensors.filter {
            let k = $0.key
            return k.hasPrefix("Tp") || k.hasPrefix("TC") || k.hasPrefix("Te") || k.hasPrefix("Tg") || k.hasPrefix("TG")
        }
        return (cpu.isEmpty ? sensors : cpu).map(\.celsius).max()
    }

    func diagnostics() -> String {
        _ = open()
        var lines: [String] = [
            lastStatus,
            "platform=\(platform.rawValue)",
            "structSize=\(structSize)"
        ]
        let keys = [
            "FNum", "F0Ac", "F0Mn", "F0Mx", "F0Tg", "F0Md", "F0ID",
            "Tp01", "Tp05", "Tp09", "Te05", "Tg05", "Ts05", "TC0P", "TC0E"
        ]
        for key in keys {
            var size: UInt32 = 0
            var type: UInt32 = 0
            if isOpen, SMCBridgeGetKeyInfo(connection, key, &size, &type) == 0 {
                var typeStr = [CChar](repeating: 0, count: 5)
                typeStr.withUnsafeMutableBufferPointer { buf in
                    SMCBridgeFourCCString(type, buf.baseAddress!)
                }
                let typeName = fourCCString(typeStr)
                let val: String
                if key == "FNum" {
                    val = readUInt8(key).map(String.init) ?? "?"
                } else if key.hasPrefix("F") {
                    val = readNumeric(key).map { String(format: "%.1f", $0) } ?? "?"
                } else {
                    val = readTemperature(key).map { String(format: "%.2f°C", $0) } ?? "?"
                }
                lines.append("\(key): type=\(typeName) size=\(size) value=\(val)")
            } else {
                lines.append("\(key): missing")
            }
        }
        lines.append("fanCount=\(fanCount()) tempCount=\(readTemperatures().count)")
        return lines.joined(separator: "\n")
    }

    // MARK: - Internals

    private func fanKey(_ index: Int, _ suffix: String) -> String {
        "F\(index)\(suffix)"
    }

    private func keyExists(_ key: String) -> Bool {
        guard isOpen || open() else { return false }
        var size: UInt32 = 0
        var type: UInt32 = 0
        return SMCBridgeGetKeyInfo(connection, key, &size, &type) == 0
    }

    private func keyType(_ key: String) -> String? {
        guard isOpen || open() else { return nil }
        var size: UInt32 = 0
        var type: UInt32 = 0
        guard SMCBridgeGetKeyInfo(connection, key, &size, &type) == 0 else { return nil }
        var typeStr = [CChar](repeating: 0, count: 5)
        typeStr.withUnsafeMutableBufferPointer { buf in
            SMCBridgeFourCCString(type, buf.baseAddress!)
        }
        return fourCCString(typeStr)
    }

    private func fourCCString(_ chars: [CChar]) -> String {
        let bytes = chars.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }

    private func readRaw(_ key: String) -> (data: [UInt8], type: String)? {
        guard isOpen || open() else { return nil }
        var buffer = [UInt8](repeating: 0, count: 32)
        var len: UInt32 = 32
        var type: UInt32 = 0
        let rc = buffer.withUnsafeMutableBufferPointer { buf in
            SMCBridgeRead(connection, key, buf.baseAddress, &len, &type)
        }
        guard rc == 0, len > 0 else { return nil }
        var typeStr = [CChar](repeating: 0, count: 5)
        typeStr.withUnsafeMutableBufferPointer { buf in
            SMCBridgeFourCCString(type, buf.baseAddress!)
        }
        return (Array(buffer.prefix(Int(len))), fourCCString(typeStr))
    }

    private func writeBytes(_ key: String, bytes: [UInt8]) -> Bool {
        guard isOpen || open() else {
            lastWriteStatus = "SMC not open"
            return false
        }
        var ioRet: kern_return_t = 0
        var smcRes: UInt8 = 0
        let rc = bytes.withUnsafeBufferPointer { buf in
            SMCBridgeWrite(connection, key, buf.baseAddress, UInt32(bytes.count), &ioRet, &smcRes)
        }
        if rc == 0 {
            lastWriteStatus = "write \(key) ok"
            return true
        }
        let ioHex = String(UInt32(bitPattern: Int32(ioRet)), radix: 16)
        lastWriteStatus = "write \(key) rc=\(rc) io=0x\(ioHex) smc=\(smcRes)"
        return false
    }

    private func readUInt8(_ key: String) -> UInt8? {
        readRaw(key)?.data.first
    }

    private func readNumeric(_ key: String) -> Double? {
        guard let raw = readRaw(key) else { return nil }
        return decodeNumeric(data: raw.data, type: raw.type)
    }

    private func readTemperature(_ key: String) -> Double? {
        readNumeric(key)
    }

    private func readFanName(_ index: Int) -> String? {
        guard let data = readRaw(fanKey(index, "ID"))?.data, data.count > 1 else { return nil }
        let length = Int(data[0])
        let chars = data.dropFirst().prefix(max(0, min(length, data.count - 1)))
        let filtered = chars.filter { $0 >= 32 && $0 < 127 }
        guard let s = String(bytes: filtered, encoding: .ascii), !s.isEmpty else { return nil }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func writeFloat(_ key: String, value: Float) -> Bool {
        var v = value
        let bytes = withUnsafeBytes(of: &v) { Array($0) }
        return writeBytes(key, bytes: bytes)
    }

    private func writeFPE2(_ key: String, value: Float) -> Bool {
        let clamped = max(0, min(value, Float(UInt16.max) / 4))
        let raw = UInt16(clamped * 4)
        return writeBytes(key, bytes: [UInt8((raw >> 8) & 0xFF), UInt8(raw & 0xFF)])
    }

    private func decodeNumeric(data: [UInt8], type: String) -> Double? {
        let t = type.trimmingCharacters(in: .whitespaces)
        switch t {
        case "flt", "FLT":
            guard data.count >= 4 else { return nil }
            return Double(data.withUnsafeBytes { $0.load(as: Float.self) })
        case "fpe2":
            guard data.count >= 2 else { return nil }
            let raw = (UInt16(data[0]) << 8) | UInt16(data[1])
            return Double(raw) / 4.0
        case "sp78":
            guard data.count >= 2 else { return nil }
            let raw = Int16(bitPattern: (UInt16(data[0]) << 8) | UInt16(data[1]))
            return Double(raw) / 256.0
        case "sp87":
            guard data.count >= 2 else { return nil }
            let raw = Int16(bitPattern: (UInt16(data[0]) << 8) | UInt16(data[1]))
            return Double(raw) / 128.0
        case "fp88":
            guard data.count >= 2 else { return nil }
            let raw = (UInt16(data[0]) << 8) | UInt16(data[1])
            return Double(raw) / 256.0
        case "ui8", "hex_":
            return data.first.map(Double.init)
        case "ui16":
            guard data.count >= 2 else { return nil }
            return Double((UInt16(data[0]) << 8) | UInt16(data[1]))
        case "ui32":
            guard data.count >= 4 else { return nil }
            let v = (UInt32(data[0]) << 24) | (UInt32(data[1]) << 16) | (UInt32(data[2]) << 8) | UInt32(data[3])
            return Double(v)
        default:
            if data.count >= 4 {
                let f = Double(data.withUnsafeBytes { $0.load(as: Float.self) })
                if f.isFinite, abs(f) < 20000 { return f }
            }
            if data.count >= 2 {
                let sp = Double(Int16(bitPattern: (UInt16(data[0]) << 8) | UInt16(data[1]))) / 256.0
                if sp > -20, sp < 150 { return sp }
                let fpe = Double((UInt16(data[0]) << 8) | UInt16(data[1])) / 4.0
                if fpe >= 0, fpe < 20000 { return fpe }
            }
            return data.first.map(Double.init)
        }
    }

    private static let temperatureKeys: [(key: String, name: String)] = [
        ("Tp01", "CPU Performance"),
        ("Tp05", "CPU Efficiency"),
        ("Tp09", "CPU"),
        ("Tp0T", "CPU Package"),
        ("Tp0A", "CPU A"),
        ("Tp0b", "CPU B"),
        ("Tp0C", "CPU C"),
        ("Tp0D", "CPU D"),
        ("Tp0E", "CPU E"),
        ("Tp0F", "CPU F"),
        ("Tp0G", "CPU G"),
        ("Tp0H", "CPU H"),
        ("Tp0L", "SoC"),
        ("Tp0X", "CPU X"),
        ("Tp0Y", "CPU Y"),
        ("Tp0z", "CPU Z"),
        ("Tp1H", "CPU 1H"),
        ("Tp05", "CPU E-core"),
        ("Te05", "Efficiency"),
        ("Te0L", "Efficiency L"),
        ("Te0F", "Efficiency F"),
        ("Te0P", "Efficiency P"),
        ("Tg05", "GPU"),
        ("Tg0G", "GPU G"),
        ("Tg0H", "GPU H"),
        ("Tg0L", "GPU L"),
        ("Tg1H", "GPU 1H"),
        ("Tm05", "Memory"),
        ("Tm0P", "Memory P"),
        ("Tm0p", "Memory p"),
        ("Ts05", "Skin"),
        ("Ts0P", "Skin P"),
        ("Ts0S", "Skin S"),
        ("Ts0p", "Skin p"),
        ("TaLP", "Ambient"),
        ("TaRF", "Ambient RF"),
        ("TH0x", "NAND"),
        ("TW0P", "Wifi"),
        ("TC0P", "CPU Proximity"),
        ("TC0D", "CPU Diode"),
        ("TC0E", "CPU PECI"),
        ("TC0F", "CPU Peak"),
        ("TC0H", "CPU Heat"),
        ("TCXC", "CPU Core"),
        ("TCGC", "GPU Core"),
        ("TG0P", "GPU Proximity"),
        ("TGDD", "GPU Diode"),
        ("TH0P", "SSD"),
        ("TB0T", "Battery"),
        ("TA0P", "Ambient"),
        ("Tp0P", "Power")
    ]

    private static func detectPlatform() -> HardwarePlatform {
        var size = 0
        sysctlbyname("hw.optional.arm64", nil, &size, nil, 0)
        var arm64: Int32 = 0
        if size == MemoryLayout<Int32>.size {
            sysctlbyname("hw.optional.arm64", &arm64, &size, nil, 0)
            if arm64 == 1 { return .appleSilicon }
        }
        return .intel
    }
}
