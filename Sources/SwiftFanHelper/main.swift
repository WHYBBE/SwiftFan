import Foundation
import CSMC
import Darwin

/// 以 root 运行的风扇写入守护进程（类 iStat Menus daemon）。
/// 协议（Unix socket 行文本）：
///   PING
///   SET <fanIndex> <rpm>
///   RELEASE <fanIndex>
///   RELEASEALL
/// 响应：
///   OK
///   ERR <message>

private let socketPath = "/var/run/swiftfan.sock"
private let label = "me.whynbnb.SwiftFan.helper"

private final class SMCWriter {
    private var connection: io_connect_t = 0
    private var isOpen = false

    func open() -> Bool {
        if isOpen { return true }
        var conn: io_connect_t = 0
        let kr = SMCBridgeOpen(&conn)
        guard kr == KERN_SUCCESS else { return false }
        connection = conn
        isOpen = true
        return true
    }

    func close() {
        if isOpen {
            SMCBridgeClose(connection)
            connection = 0
            isOpen = false
        }
    }

    func writeKey(_ key: String, bytes: [UInt8]) -> (Bool, String) {
        guard open() else { return (false, "SMC open failed") }
        var ioRet: kern_return_t = 0
        var smcRes: UInt8 = 0
        let rc = bytes.withUnsafeBufferPointer { buf in
            SMCBridgeWrite(connection, key, buf.baseAddress, UInt32(bytes.count), &ioRet, &smcRes)
        }
        if rc == 0 {
            return (true, "ok")
        }
        return (false, "write \(key) failed rc=\(rc) io=0x\(String(UInt32(bitPattern: Int32(ioRet)), radix: 16)) smc=\(smcRes)")
    }

    func setFan(index: Int, rpm: Float) -> (Bool, String) {
        // 先强制模式 F{n}Md = 1
        let modeKey = "F\(index)Md"
        let tgKey = "F\(index)Tg"
        let (okMode, msgMode) = writeKey(modeKey, bytes: [1])
        if !okMode { return (false, msgMode) }

        var value = rpm
        let floatBytes = withUnsafeBytes(of: &value) { Array($0) }
        let (okTg, msgTg) = writeKey(tgKey, bytes: floatBytes)
        if !okTg { return (false, msgTg) }
        return (true, "set fan\(index)=\(rpm)")
    }

    func release(index: Int) -> (Bool, String) {
        writeKey("F\(index)Md", bytes: [0])
    }

    func releaseAll() -> (Bool, String) {
        var last = (true, "ok")
        for i in 0..<4 {
            let r = release(index: i)
            if !r.0 { last = r }
        }
        return last
    }
}

private func handle(line: String, writer: SMCWriter) -> String {
    let parts = line.trimmingCharacters(in: .whitespacesAndNewlines)
        .split(separator: " ", omittingEmptySubsequences: true)
        .map(String.init)
    guard let cmd = parts.first?.uppercased() else { return "ERR empty" }

    switch cmd {
    case "PING":
        return "OK pong uid=\(getuid()) euid=\(geteuid())"
    case "SET":
        guard parts.count >= 3,
              let index = Int(parts[1]),
              let rpm = Float(parts[2]) else {
            return "ERR usage: SET <index> <rpm>"
        }
        let clamped = max(0, min(rpm, 20000))
        let result = writer.setFan(index: index, rpm: clamped)
        return result.0 ? "OK \(result.1)" : "ERR \(result.1)"
    case "RELEASE":
        guard parts.count >= 2, let index = Int(parts[1]) else {
            return "ERR usage: RELEASE <index>"
        }
        let result = writer.release(index: index)
        return result.0 ? "OK \(result.1)" : "ERR \(result.1)"
    case "RELEASEALL":
        let result = writer.releaseAll()
        return result.0 ? "OK \(result.1)" : "ERR \(result.1)"
    default:
        return "ERR unknown command"
    }
}

private func runServer() {
    unlink(socketPath)

    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else {
        fputs("socket failed\n", stderr)
        exit(1)
    }

    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    _ = socketPath.withCString { src in
        withUnsafeMutablePointer(to: &addr.sun_path) { dst in
            dst.withMemoryRebound(to: CChar.self, capacity: 104) { ptr in
                strncpy(ptr, src, 103)
            }
        }
    }

    let bindOK = withUnsafePointer(to: &addr) { ptr in
        ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
            bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
        }
    }
    guard bindOK == 0 else {
        fputs("bind \(socketPath) failed errno=\(errno)\n", stderr)
        exit(1)
    }

    // root:rwx 其他:rwx 以便 GUI 用户连接（本机 root 守护）
    chmod(socketPath, S_IRWXU | S_IRWXG | S_IRWXO)
    listen(fd, 8)

    let writer = SMCWriter()
    _ = writer.open()

    fputs("SwiftFanHelper listening on \(socketPath) uid=\(getuid())\n", stderr)

    while true {
        let client = accept(fd, nil, nil)
        if client < 0 { continue }

        var buffer = [UInt8](repeating: 0, count: 1024)
        let n = read(client, &buffer, buffer.count)
        if n > 0 {
            let data = Data(buffer.prefix(n))
            let text = String(data: data, encoding: .utf8) ?? ""
            for line in text.split(whereSeparator: \.isNewline) {
                let response = handle(line: String(line), writer: writer) + "\n"
                response.withCString { cstr in
                    _ = write(client, cstr, strlen(cstr))
                }
            }
        }
        close(client)
    }
}

// 支持一次性 CLI：SwiftFanHelper set 0 2000
if CommandLine.arguments.count >= 2 {
    let writer = SMCWriter()
    let args = Array(CommandLine.arguments.dropFirst())
    let cmd = args.joined(separator: " ")
    // 若第一个参数是 "daemon" 则进服务模式
    if args.first == "daemon" {
        runServer()
    } else {
        let response = handle(line: cmd, writer: writer)
        print(response)
        writer.close()
        exit(response.hasPrefix("OK") ? 0 : 1)
    }
} else {
    runServer()
}
