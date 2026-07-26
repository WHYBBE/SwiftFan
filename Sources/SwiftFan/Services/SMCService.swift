import Foundation
import IOKit

/// 通过 IOKit 访问 AppleSMC，读取温度 / 风扇，并在支持时写入风扇目标转速。
/// 注意：Apple Silicon 上写入风扇通常受限，需要 root 或第三方驱动；Intel 机型相对可用。
final class SMCService {
    static let shared = SMCService()

    private var connection: io_connect_t = 0
    private(set) var isOpen = false
    private(set) var platform: HardwarePlatform = .unknown

    private init() {
        platform = Self.detectPlatform()
    }

    deinit {
        close()
    }

    // MARK: - Open / Close

    @discardableResult
    func open() -> Bool {
        if isOpen { return true }

        let service = IOServiceGetMatchingService(
            kIOMainPortDefault,
            IOServiceMatching("AppleSMC")
        )
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }

        let result = IOServiceOpen(service, mach_task_self_, 0, &connection)
        isOpen = result == KERN_SUCCESS
        return isOpen
    }

    func close() {
        if isOpen {
            IOServiceClose(connection)
            connection = 0
            isOpen = false
        }
    }

    // MARK: - Public API

    func fanCount() -> Int {
        guard let data = readData("FNum"), !data.isEmpty else { return 0 }
        return Int(data[0])
    }

    func readFans() -> [FanInfo] {
        let count = fanCount()
        guard count > 0 else { return [] }

        var fans: [FanInfo] = []
        for index in 0..<count {
            let name = readString("F\(index)ID") ?? "Fan \(index)"
            let current = Double(readFloat("F\(index)Ac") ?? 0)
            let minRPM = Double(readFloat("F\(index)Mn") ?? 1000)
            let maxRPM = Double(readFloat("F\(index)Mx") ?? 6000)
            let target = Double(readFloat("F\(index)Tg") ?? Float(current))
            let mode = readUInt8("F\(index)Md") ?? 0

            fans.append(
                FanInfo(
                    id: index,
                    name: cleanFanName(name),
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

    func setFanForced(_ index: Int, forced: Bool) -> Bool {
        writeUInt8("F\(index)Md", value: forced ? 1 : 0)
    }

    func setFanTargetRPM(_ index: Int, rpm: Double) -> Bool {
        // 先切入手动模式，再写目标转速
        _ = setFanForced(index, forced: true)
        return writeFloat("F\(index)Tg", value: Float(rpm))
    }

    func releaseFanControl(_ index: Int) -> Bool {
        setFanForced(index, forced: false)
    }

    func releaseAllFans() {
        let count = fanCount()
        for index in 0..<count {
            _ = releaseFanControl(index)
        }
    }

    func readTemperatures() -> [TemperatureSensor] {
        let candidates: [(key: String, name: String)] = [
            ("TC0P", "CPU 附近"),
            ("TC0D", "CPU 二极管"),
            ("TC0E", "CPU 有效"),
            ("TC0F", "CPU 峰值"),
            ("TCXC", "CPU 核心"),
            ("TCGC", "GPU"),
            ("TG0P", "GPU 附近"),
            ("TH0P", "SSD"),
            ("Ts0P", "皮肤"),
            ("Ts0S", "皮肤 2"),
            ("TA0P", "环境"),
            ("TB0T", "电池"),
            ("TW0P", "无线"),
            ("Tp0P", "电源"),
            // Apple Silicon 常见
            ("Tp01", "性能核"),
            ("Tp05", "能效核"),
            ("Tg05", "GPU"),
            ("Tm05", "内存"),
            ("Ts05", "皮肤")
        ]

        var sensors: [TemperatureSensor] = []
        for item in candidates {
            if let value = readTemperature(item.key), value > -20, value < 150 {
                sensors.append(
                    TemperatureSensor(
                        id: item.key,
                        key: item.key,
                        name: item.name,
                        celsius: value
                    )
                )
            }
        }
        return sensors
    }

    /// 主温度：优先 CPU 相关传感器的最高值
    func primaryTemperature() -> Double? {
        let sensors = readTemperatures()
        guard !sensors.isEmpty else { return nil }

        let preferredPrefixes = ["TC", "Tp", "TG", "Tg"]
        let preferred = sensors.filter { sensor in
            preferredPrefixes.contains { sensor.key.hasPrefix($0) }
        }
        let pool = preferred.isEmpty ? sensors : preferred
        return pool.map(\.celsius).max()
    }

    // MARK: - Low-level SMC

    private struct SMCKeyData {
        var key: UInt32 = 0
        var version: SMCVersion = SMCVersion()
        var pLimitData: SMCPLimitData = SMCPLimitData()
        var keyInfo: SMCKeyInfoData = SMCKeyInfoData()
        var result: UInt8 = 0
        var status: UInt8 = 0
        var data8: UInt8 = 0
        var data32: UInt32 = 0
        var bytes: (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8) =
            (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
             0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
    }

    private struct SMCVersion {
        var major: UInt8 = 0
        var minor: UInt8 = 0
        var build: UInt8 = 0
        var reserved: UInt8 = 0
        var release: UInt16 = 0
    }

    private struct SMCPLimitData {
        var version: UInt16 = 0
        var length: UInt16 = 0
        var cpuPLimit: UInt32 = 0
        var gpuPLimit: UInt32 = 0
        var memPLimit: UInt32 = 0
    }

    private struct SMCKeyInfoData {
        var dataSize: UInt32 = 0
        var dataType: UInt32 = 0
        var dataAttributes: UInt8 = 0
    }

    private enum SMCCommand: UInt8 {
        case readBytes = 5
        case writeBytes = 6
        case readKeyInfo = 9
    }

    private func fourCC(_ string: String) -> UInt32 {
        var result: UInt32 = 0
        for scalar in string.unicodeScalars.prefix(4) {
            result = (result << 8) + UInt32(scalar.value)
        }
        return result
    }

    private func fourCCString(_ value: UInt32) -> String {
        let bytes: [UInt8] = [
            UInt8((value >> 24) & 0xFF),
            UInt8((value >> 16) & 0xFF),
            UInt8((value >> 8) & 0xFF),
            UInt8(value & 0xFF)
        ]
        return String(bytes: bytes, encoding: .macOSRoman)?
            .trimmingCharacters(in: .controlCharacters) ?? ""
    }

    private func callSMC(_ input: inout SMCKeyData, selector: SMCCommand) -> SMCKeyData? {
        guard isOpen || open() else { return nil }

        var output = SMCKeyData()
        let inputSize = MemoryLayout<SMCKeyData>.stride
        var outputSize = MemoryLayout<SMCKeyData>.stride

        let kr = IOConnectCallStructMethod(
            connection,
            UInt32(selector.rawValue),
            &input,
            inputSize,
            &output,
            &outputSize
        )
        guard kr == KERN_SUCCESS else { return nil }
        return output
    }

    private func keyInfo(_ key: String) -> (size: Int, type: String)? {
        var input = SMCKeyData()
        input.key = fourCC(key)
        input.data8 = SMCCommand.readKeyInfo.rawValue
        guard let output = callSMC(&input, selector: .readKeyInfo) else { return nil }
        return (Int(output.keyInfo.dataSize), fourCCString(output.keyInfo.dataType))
    }

    private func readData(_ key: String) -> [UInt8]? {
        guard let info = keyInfo(key), info.size > 0 else { return nil }

        var input = SMCKeyData()
        input.key = fourCC(key)
        input.keyInfo.dataSize = UInt32(info.size)
        input.data8 = SMCCommand.readBytes.rawValue

        guard let output = callSMC(&input, selector: .readBytes) else { return nil }
        let tuple = output.bytes
        let all: [UInt8] = [
            tuple.0, tuple.1, tuple.2, tuple.3, tuple.4, tuple.5, tuple.6, tuple.7,
            tuple.8, tuple.9, tuple.10, tuple.11, tuple.12, tuple.13, tuple.14, tuple.15,
            tuple.16, tuple.17, tuple.18, tuple.19, tuple.20, tuple.21, tuple.22, tuple.23,
            tuple.24, tuple.25, tuple.26, tuple.27, tuple.28, tuple.29, tuple.30, tuple.31
        ]
        return Array(all.prefix(info.size))
    }

    private func writeData(_ key: String, bytes: [UInt8]) -> Bool {
        guard let info = keyInfo(key), info.size > 0 else { return false }
        var input = SMCKeyData()
        input.key = fourCC(key)
        input.keyInfo.dataSize = UInt32(info.size)
        input.data8 = SMCCommand.writeBytes.rawValue

        var buffer = bytes
        while buffer.count < 32 { buffer.append(0) }
        input.bytes = (
            buffer[0], buffer[1], buffer[2], buffer[3], buffer[4], buffer[5], buffer[6], buffer[7],
            buffer[8], buffer[9], buffer[10], buffer[11], buffer[12], buffer[13], buffer[14], buffer[15],
            buffer[16], buffer[17], buffer[18], buffer[19], buffer[20], buffer[21], buffer[22], buffer[23],
            buffer[24], buffer[25], buffer[26], buffer[27], buffer[28], buffer[29], buffer[30], buffer[31]
        )

        return callSMC(&input, selector: .writeBytes) != nil
    }

    private func readFloat(_ key: String) -> Float? {
        guard let data = readData(key), let info = keyInfo(key) else { return nil }
        switch info.type {
        case "flt ", "flt":
            guard data.count >= 4 else { return nil }
            return data.withUnsafeBytes { $0.load(as: Float.self) }
        case "fpe2":
            guard data.count >= 2 else { return nil }
            let raw = (UInt16(data[0]) << 8) | UInt16(data[1])
            return Float(raw) / 4.0
        case "sp78":
            return readSP78(data)
        default:
            if data.count >= 2 {
                let raw = (UInt16(data[0]) << 8) | UInt16(data[1])
                return Float(raw) / 4.0
            }
            return nil
        }
    }

    private func writeFloat(_ key: String, value: Float) -> Bool {
        guard let info = keyInfo(key) else { return false }
        switch info.type {
        case "flt ", "flt":
            var v = value
            let bytes = withUnsafeBytes(of: &v) { Array($0) }
            return writeData(key, bytes: bytes)
        case "fpe2":
            let raw = UInt16(max(0, value * 4))
            return writeData(key, bytes: [UInt8((raw >> 8) & 0xFF), UInt8(raw & 0xFF)])
        default:
            let raw = UInt16(max(0, value * 4))
            return writeData(key, bytes: [UInt8((raw >> 8) & 0xFF), UInt8(raw & 0xFF)])
        }
    }

    private func readUInt8(_ key: String) -> UInt8? {
        guard let data = readData(key), !data.isEmpty else { return nil }
        return data[0]
    }

    private func writeUInt8(_ key: String, value: UInt8) -> Bool {
        writeData(key, bytes: [value])
    }

    private func readString(_ key: String) -> String? {
        guard let data = readData(key) else { return nil }
        // F0ID 格式: [length][chars...]
        if data.count > 1 {
            let length = Int(data[0])
            let chars = data.dropFirst().prefix(max(0, min(length, data.count - 1)))
            if let s = String(bytes: chars, encoding: .macOSRoman), !s.isEmpty {
                return s
            }
        }
        return String(bytes: data.filter { $0 >= 32 && $0 < 127 }, encoding: .ascii)
    }

    private func readTemperature(_ key: String) -> Double? {
        guard let data = readData(key), let info = keyInfo(key) else { return nil }
        switch info.type {
        case "sp78":
            return Double(readSP78(data) ?? 0)
        case "flt ", "flt":
            guard data.count >= 4 else { return nil }
            return Double(data.withUnsafeBytes { $0.load(as: Float.self) })
        case "fpe2":
            guard data.count >= 2 else { return nil }
            let raw = (UInt16(data[0]) << 8) | UInt16(data[1])
            return Double(raw) / 4.0
        default:
            if data.count >= 2 {
                let raw = Int16(bitPattern: (UInt16(data[0]) << 8) | UInt16(data[1]))
                return Double(raw) / 256.0
            }
            return nil
        }
    }

    private func readSP78(_ data: [UInt8]) -> Float? {
        guard data.count >= 2 else { return nil }
        let raw = Int16(bitPattern: (UInt16(data[0]) << 8) | UInt16(data[1]))
        return Float(raw) / 256.0
    }

    private func cleanFanName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\0", with: "")
    }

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
