import Foundation
import CSMC

var conn: io_connect_t = 0
let kr = SMCBridgeOpen(&conn)
print("open kr=\(kr) struct=\(SMCBridgeStructSize())")
guard kr == 0 else {
    fatalError("open failed")
}
defer { SMCBridgeClose(conn) }

let keys = [
    "FNum", "F0Ac", "F0Mn", "F0Mx", "F0Tg", "F0Md", "F0ID",
    "F1Ac", "F1Mn", "F1Mx",
    "Tp01", "Tp05", "Tp09", "Tp0T", "Tp0A", "Tp0b",
    "Te05", "Te0L", "Tg05", "Tg0G", "Tm05", "Ts05", "Ts0P",
    "TC0P", "TC0E", "TC0F", "TC0D", "TCXC", "TG0P",
    "#KEY"
]

for key in keys {
    var size: UInt32 = 0
    var type: UInt32 = 0
    if SMCBridgeGetKeyInfo(conn, key, &size, &type) != 0 {
        print("\(key): missing")
        continue
    }
    var typeBuf = [CChar](repeating: 0, count: 5)
    typeBuf.withUnsafeMutableBufferPointer { SMCBridgeFourCCString(type, $0.baseAddress!) }
    let typeName = String(decoding: typeBuf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)

    var bytes = [UInt8](repeating: 0, count: 32)
    var len: UInt32 = 32
    var outType: UInt32 = 0
    let rc = bytes.withUnsafeMutableBufferPointer {
        SMCBridgeRead(conn, key, $0.baseAddress, &len, &outType)
    }
    let hex = bytes.prefix(Int(len)).map { String(format: "%02x", $0) }.joined(separator: " ")
    var decoded = ""
    if len >= 4 && (typeName.contains("flt") || typeName.trimmingCharacters(in: .whitespaces) == "flt") {
        let f = bytes.withUnsafeBytes { $0.load(as: Float.self) }
        decoded = String(format: "flt=%.3f", f)
    } else if len >= 2 {
        let be = (UInt16(bytes[0]) << 8) | UInt16(bytes[1])
        let sp78 = Double(Int16(bitPattern: be)) / 256.0
        let fpe2 = Double(be) / 4.0
        decoded = String(format: "sp78=%.2f fpe2=%.1f", sp78, fpe2)
    } else if len >= 1 {
        decoded = "u8=\(bytes[0])"
    }
    print("\(key): type=\(typeName) size=\(size) rc=\(rc) bytes=[\(hex)] \(decoded)")
}
